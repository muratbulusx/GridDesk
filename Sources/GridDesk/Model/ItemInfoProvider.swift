import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Finder-style "Show item info" line under an icon: item count, pixel size, duration or file size.
@MainActor
final class ItemInfoProvider {
    static let shared = ItemInfoProvider()

    private struct Entry {
        let modificationDate: Date
        /// A file that is still being copied can grow without its date changing.
        let size: Int64
        let value: String?
    }

    private var cache: [String: Entry] = [:]
    /// Computations in flight, keyed by path; callbacks of callers waiting for that version.
    private var pending: [String: (modificationDate: Date, size: Int64, callbacks: [(String?) -> Void])] = [:]
    private var generation: [String: Int] = [:]

    /// Folder counts, image headers and media durations run here, a few at a time.
    nonisolated private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "GridDesk.ItemInfo"
        queue.maxConcurrentOperationCount = 3
        queue.qualityOfService = .utility
        return queue
    }()

    private init() {}

    /// Returns the cached value or nil; computes in the background and calls `update` on the main thread when
    /// ready (only if the result is non-nil and differs from what was returned).
    func info(for item: DesktopItem, update: @escaping (String?) -> Void) -> String? {
        let path = Self.cacheKey(item.url)
        if let entry = cache[path], entry.modificationDate == item.modificationDate, entry.size == item.size {
            return entry.value
        }
        let stale = cache[path]?.value
        let kind = Self.infoKind(for: item)

        switch kind {
        case .none:
            cache[path] = Entry(modificationDate: item.modificationDate, size: item.size, value: nil)
            return nil
        case .size:
            let value = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
            cache[path] = Entry(modificationDate: item.modificationDate, size: item.size, value: value)
            return value
        case .folder, .image, .media:
            break
        }

        // Wrap the callback so it only fires for a new, non-nil value.
        let callback: (String?) -> Void = { value in
            if let value, value != stale { update(value) }
        }
        if var waiting = pending[path], waiting.modificationDate == item.modificationDate, waiting.size == item.size {
            waiting.callbacks.append(callback)
            pending[path] = waiting
            return stale
        }
        pending[path] = (item.modificationDate, item.size, [callback])
        let gen = generation[path, default: 0]
        let url = item.url
        let date = item.modificationDate, size = item.size

        let deliver: @Sendable (String?) -> Void = { value in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    ItemInfoProvider.shared.finish(path: path, modificationDate: date, size: size, generation: gen, value: value)
                }
            }
        }
        switch kind {
        case .folder:
            Self.queue.addOperation { deliver(Self.folderInfo(url)) }
        case .image:
            Self.queue.addOperation { deliver(Self.imageInfo(url)) }
        case .media:
            Task.detached(priority: .utility) { deliver(await Self.mediaInfo(url)) }
        case .none, .size:
            break
        }
        // Keep showing the previous value (if any) until the new one arrives.
        return stale
    }

    func invalidate(url: URL) {
        let path = Self.cacheKey(url)
        cache.removeValue(forKey: path)
        pending.removeValue(forKey: path)
        generation[path, default: 0] += 1
    }

    // MARK: Private

    private func finish(path: String, modificationDate: Date, size: Int64, generation gen: Int, value: String?) {
        guard generation[path, default: 0] == gen,
              let waiting = pending[path], waiting.modificationDate == modificationDate, waiting.size == size else { return }
        pending.removeValue(forKey: path)
        cache[path] = Entry(modificationDate: modificationDate, size: size, value: value)
        for callback in waiting.callbacks { callback(value) }
    }

    private enum InfoKind { case none, size, folder, image, media }

    private static func infoKind(for item: DesktopItem) -> InfoKind {
        if item.isDirectory { return item.isPackage ? .none : .folder }
        if let type = UTType(item.typeIdentifier) {
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .audiovisualContent) { return .media }
        }
        return .size
    }

    nonisolated private static func folderInfo(_ url: URL) -> String? {
        guard let names = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        else { return nil }
        let count = names.count
        if count == 1 { return L("info.item", "1 item") }
        return String(format: L("info.items", "%d items"), count)
    }

    nonisolated private static func imageInfo(_ url: URL) -> String? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0
        else { return nil }
        // EXIF orientations 5...8 are rotated by 90 degrees.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let rotated = (5...8).contains(orientation)
        return "\(rotated ? height : width)×\(rotated ? width : height)"
    }

    nonisolated private static func mediaInfo(_ url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.isNumeric else { return nil }
        let seconds = Int(CMTimeGetSeconds(duration).rounded())
        guard seconds > 0 else { return nil }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private static func cacheKey(_ url: URL) -> String { url.standardizedFileURL.path }
}
