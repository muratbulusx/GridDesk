import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Icons and QuickLook thumbnails for desktop items, cached in memory.
@MainActor
final class IconProvider {
    static let shared = IconProvider()

    private struct Key: Hashable {
        let modificationDate: Date
        let size: Int64
        let pointSize: CGFloat
    }

    private struct Entry {
        var image: NSImage
        /// True for a thumbnail, or for an icon when no thumbnail will come (not previewable / generation failed).
        var isFinal: Bool
    }

    /// path -> (version key -> entry). Nested so `invalidate(url:)` is cheap.
    private var cache: [String: [Key: Entry]] = [:]
    /// Thumbnail requests in flight: callbacks waiting for the result.
    private var pending: [String: [Key: [(NSImage) -> Void]]] = [:]
    /// Bumped on invalidate so results of older requests are dropped.
    private var generation: [String: Int] = [:]

    private init() {}

    /// Returns an image immediately: cached thumbnail, else the workspace icon. When a QuickLook thumbnail makes
    /// sense, it is generated in the background and `update` is called once on the main thread with it.
    func image(for item: DesktopItem, pointSize: CGFloat, update: @escaping (NSImage) -> Void) -> NSImage {
        let path = Self.cacheKey(item.url)
        let key = Key(modificationDate: item.modificationDate, size: item.size, pointSize: pointSize)

        if let entry = cache[path]?[key] {
            if !entry.isFinal {
                requestThumbnail(path: path, fileURL: item.url, key: key, pointSize: pointSize, update: update)
            }
            return entry.image
        }

        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.size = NSSize(width: pointSize, height: pointSize)

        // Forget images of older versions of this file (other point sizes of the same version stay).
        if let existing = cache[path],
           existing.keys.contains(where: { $0.modificationDate != key.modificationDate || $0.size != key.size }) {
            cache[path] = existing.filter { $0.key.modificationDate == key.modificationDate && $0.key.size == key.size }
        }
        let wants = Self.wantsThumbnail(item)
        cache[path, default: [:]][key] = Entry(image: icon, isFinal: !wants)
        if wants {
            requestThumbnail(path: path, fileURL: item.url, key: key, pointSize: pointSize, update: update)
        }
        return icon
    }

    func invalidate(url: URL) {
        let path = Self.cacheKey(url)
        cache.removeValue(forKey: path)
        pending.removeValue(forKey: path)
        generation[path, default: 0] += 1
    }

    func removeAll() {
        cache.removeAll()
        pending.removeAll()
        for path in generation.keys { generation[path]! += 1 }
    }

    // MARK: Private

    private func requestThumbnail(path: String, fileURL: URL, key: Key, pointSize: CGFloat,
                                  update: @escaping (NSImage) -> Void) {
        if pending[path]?[key] != nil {
            pending[path]![key]!.append(update)
            return
        }
        pending[path, default: [:]][key] = [update]
        let gen = generation[path, default: 0]
        let scale = NSScreen.main?.backingScaleFactor ?? 2

        let request = QLThumbnailGenerator.Request(
            fileAt: fileURL, size: CGSize(width: pointSize, height: pointSize), scale: scale,
            representationTypes: .thumbnail)
        request.iconMode = true  // Finder-like decoration (page border, film strip...)

        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            let cgImage = representation?.cgImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    IconProvider.shared.finish(path: path, key: key, generation: gen, cgImage: cgImage, scale: scale)
                }
            }
        }
    }

    private func finish(path: String, key: Key, generation gen: Int, cgImage: CGImage?, scale: CGFloat) {
        guard generation[path, default: 0] == gen,
              let callbacks = pending[path]?.removeValue(forKey: key) else { return }
        guard let cgImage else {
            // Keep the workspace icon; do not retry this version.
            cache[path]?[key]?.isFinal = true
            return
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / scale,
                                                           height: CGFloat(cgImage.height) / scale))
        if cache[path]?[key] != nil {  // still the current version
            cache[path]![key] = Entry(image: image, isFinal: true)
        }
        for callback in callbacks { callback(image) }
    }

    /// Images, PDFs, movies and documents that usually carry a preview. Not folders, apps or generic files.
    private static func wantsThumbnail(_ item: DesktopItem) -> Bool {
        if item.isDirectory { return false }  // folders and packages (.app, bundle documents)
        guard let type = UTType(item.typeIdentifier) else { return false }
        let excluded: [UTType] = [.application, .executable, .aliasFile, .symbolicLink, .diskImage, .archive]
        if excluded.contains(where: { type.conforms(to: $0) }) { return false }
        let previewable: [UTType] = [
            .image, .pdf, .movie, .presentation, .spreadsheet, .text, .rtf, .threeDContent, .epub,
        ]
        if previewable.contains(where: { type.conforms(to: $0) }) { return true }
        let documentIDs: Set<String> = [
            "org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc",
            "com.apple.iwork.pages.sffpages", "com.apple.iwork.keynote.sffkey", "com.apple.iwork.numbers.sffnumbers",
            "org.oasis-open.opendocument.text",
        ]
        return documentIDs.contains(type.identifier)
    }

    /// Directory URLs may or may not carry a trailing slash; key the caches by the plain path.
    private static func cacheKey(_ url: URL) -> String { url.standardizedFileURL.path }
}
