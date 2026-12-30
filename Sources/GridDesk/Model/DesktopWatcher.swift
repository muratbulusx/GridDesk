import AppKit
import CoreServices
import Darwin

/// Lists the desktop folder and keeps the list up to date with an FSEventStream.
@MainActor
final class DesktopWatcher {
    let directory: URL
    private(set) var items: [DesktopItem] = []

    /// Called on the main thread after each change. renames: old name -> new name
    /// (same inode, old name gone, new name appeared).
    var onChange: ((_ items: [DesktopItem], _ renames: [String: String]) -> Void)?

    /// Accessed from `deinit` (nonisolated), otherwise only on the main thread.
    nonisolated(unsafe) private var stream: FSEventStreamRef?
    private var pendingReload: DispatchWorkItem?
    /// Resolved path of `directory` without trailing slash, used to filter events.
    private let resolvedPath: String

    private static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .contentModificationDateKey, .creationDateKey,
        .fileSizeKey, .contentTypeKey, .localizedTypeDescriptionKey, .labelNumberKey, .fileIdentifierKey,
    ]
    private static let skippedNames: Set<String> = [".DS_Store", ".localized", "Icon\r"]

    init(directory: URL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]) {
        self.directory = directory
        var path = directory.resolvingSymlinksInPath().path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        resolvedPath = path
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    // MARK: Watching

    func start() {
        reload()
        guard stream == nil else { return }

        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            // The stream is scheduled on the main queue.
            let cPaths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            var eventPaths: [String] = []
            var eventFlags: [FSEventStreamEventFlags] = []
            for i in 0..<count {
                eventPaths.append(String(cString: cPaths[i]))
                eventFlags.append(flags[i])
            }
            MainActor.assumeIsolated {
                let watcher = Unmanaged<DesktopWatcher>.fromOpaque(info).takeUnretainedValue()
                watcher.handle(paths: eventPaths, flags: eventFlags)
            }
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        guard let newStream = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, [directory.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15, flags)
        else { return }
        FSEventStreamSetDispatchQueue(newStream, DispatchQueue.main)
        FSEventStreamStart(newStream)
        stream = newStream
    }

    func stop() {
        pendingReload?.cancel()
        pendingReload = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Reload when an event touches the desktop itself, a desktop item, or a direct child of a desktop folder
    /// (that changes the folder's modification date and item count). Deeper changes are ignored.
    private func handle(paths: [String], flags: [FSEventStreamEventFlags]) {
        let forceFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped)
        var relevant = false
        for (path, flag) in zip(paths, flags) {
            if flag & forceFlags != 0 { relevant = true; break }
            guard path.hasPrefix(resolvedPath) else { relevant = true; break }  // unexpected path form: be safe
            let rest = path.dropFirst(resolvedPath.count).split(separator: "/")
            if rest.count <= 2 { relevant = true; break }
        }
        if relevant { scheduleReload() }
    }

    /// Coalesce bursts (e.g. copying many files) into one reload.
    private func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingReload = nil
                self?.reload()
            }
        }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    // MARK: Listing

    func reload() {
        // A folder that can't be read for a moment is not an empty folder: keep what we have, or every icon
        // would lose its place.
        guard let newItems = Self.scan(directory), newItems != items else { return }

        let oldItems = items
        let newNames = Set(newItems.map(\.name))
        let oldNames = Set(oldItems.map(\.name))
        var newByInode: [UInt64: String] = [:]
        for item in newItems where item.inode != 0 && !oldNames.contains(item.name) {
            newByInode[item.inode] = item.name
        }
        var renames: [String: String] = [:]
        for item in oldItems where item.inode != 0 && !newNames.contains(item.name) {
            if let newName = newByInode[item.inode] { renames[item.name] = newName }
        }

        items = newItems
        onChange?(newItems, renames)
    }

    private static func scan(_ directory: URL) -> [DesktopItem]? {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: resourceKeys, options: [])
        else { return nil }

        var result: [DesktopItem] = []
        result.reserveCapacity(urls.count)
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || skippedNames.contains(name) { continue }
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else { continue }
            if values.isHidden == true { continue }

            let isDirectory = values.isDirectory ?? false
            var inode = values.fileIdentifier ?? 0
            if inode == 0 {
                var st = stat()
                if lstat(url.path, &st) == 0 { inode = UInt64(st.st_ino) }
            }
            result.append(DesktopItem(
                url: url,
                displayName: fm.displayName(atPath: url.path),
                isDirectory: isDirectory,
                isPackage: values.isPackage ?? false,
                inode: inode,
                modificationDate: values.contentModificationDate ?? .distantPast,
                creationDate: values.creationDate ?? values.contentModificationDate ?? .distantPast,
                size: isDirectory ? 0 : Int64(values.fileSize ?? 0),
                typeIdentifier: values.contentType?.identifier ?? "",
                kind: values.localizedTypeDescription ?? "",
                labelNumber: values.labelNumber ?? 0))
        }
        // Stable order so that unchanged directories compare equal.
        result.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return result
    }
}
