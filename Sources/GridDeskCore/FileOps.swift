import Foundation

/// One change GridDesk made on disk, recorded so it can be undone.
public enum FileChange: Equatable, Sendable {
    /// A new file or folder (copy, duplicate, alias, archive, new folder).
    case created(URL)
    case moved(from: URL, to: URL)
}

public enum FileOpError: Error, Equatable {
    /// A folder was copied or moved into itself (or into one of its subfolders).
    case intoItself
    /// The name is already used in the destination.
    case nameTaken
    /// The file is no longer where it was.
    case missing
    /// A helper tool (zip) failed; the text is what it printed.
    case toolFailed(String)
}

/// What a batch of file operations did: the changes that worked and the files that failed.
public struct FileJobResult: Sendable {
    public struct Failure: Sendable {
        public let name: String
        public let error: Error
    }

    public var changes: [FileChange] = []
    public var failures: [Failure] = []

    public init() {}

    /// Runs one step and records its outcome, so one bad file never stops the rest of the batch.
    public mutating func attempt(_ url: URL, _ body: () throws -> FileChange?) {
        do {
            if let change = try body() { changes.append(change) }
        } catch {
            failures.append(Failure(name: url.lastPathComponent, error: error))
        }
    }
}

/// File-system helpers used by the desktop (all synchronous; callers run them off the main thread when large).
public enum FileOps {
    // MARK: - Queries

    /// Whether anything (including a broken symlink) exists at `url`.
    public static func exists(_ url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0
    }

    public static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let ka = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let kb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let ka, let kb else { return false }
        return ka.isEqual(kb)
    }

    public static func sameLocation(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    /// A folder the user can open (not a file, a symlink or a package such as .app).
    public static func isPlainFolder(_ url: URL) -> Bool {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return v?.isDirectory == true && v?.isPackage != true
    }

    /// Whether `directory` is `ancestor` or lies somewhere inside it. Compares file identities, so symlinks and
    /// upper/lower case don't matter.
    public static func isInside(_ directory: URL, _ ancestor: URL) -> Bool {
        func identity(_ url: URL) -> [UInt64]? {
            var st = stat()
            guard stat(url.path, &st) == 0 else { return nil }
            return [UInt64(bitPattern: Int64(st.st_dev)), UInt64(st.st_ino)]
        }
        // A symlink to a folder is copied as a link, never recursively.
        var link = stat()
        guard lstat(ancestor.path, &link) == 0, link.st_mode & S_IFMT == S_IFDIR,
              let wanted = identity(ancestor) else { return false }
        var current = directory.resolvingSymlinksInPath().standardizedFileURL
        while true {
            if identity(current) == wanted { return true }
            if current.path == "/" || current.path.isEmpty { return false }
            current = current.deletingLastPathComponent().standardizedFileURL
        }
    }

    // MARK: - Names

    /// Names that differ only in case or Unicode composition are the same file on a default Mac volume.
    public static func nameKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Splits off the extension. Folder names are never split: "proje_v1.2" has no extension.
    public static func splitName(_ name: String, isFolder: Bool) -> (base: String, ext: String) {
        let ns = name as NSString
        if isFolder || ns.pathExtension.isEmpty { return (name, "") }
        return (ns.deletingPathExtension, ns.pathExtension)
    }

    public static func joinName(_ base: String, _ ext: String) -> String {
        ext.isEmpty ? base : base + "." + ext
    }

    /// `name` in `directory`, or "name 2", "name 3"… when it is on disk already or in `taken`
    /// (`nameKey`s promised to operations that are still running).
    public static func uniqueURL(for name: String, in directory: URL, isFolder: Bool = false,
                                 taken: Set<String> = []) -> URL {
        let parts = splitName(name, isFolder: isFolder)
        var candidate = name
        var i = 2
        while taken.contains(nameKey(candidate)) || exists(directory.appendingPathComponent(candidate)) {
            candidate = joinName("\(parts.base) \(i)", parts.ext)
            i += 1
        }
        return directory.appendingPathComponent(candidate)
    }

    public static func isValidFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.hasPrefix(".")
    }

    /// Finder shows a ":" stored on disk as "/" (and doesn't accept a typed ":").
    public static func shownName(_ diskName: String) -> String { diskName.replacingOccurrences(of: ":", with: "/") }

    /// The on-disk name for something the user typed, or nil when it can't be used.
    public static func diskName(typed: String) -> String? {
        guard !typed.contains(":") else { return nil }
        let name = typed.replacingOccurrences(of: "/", with: ":")
        return isValidFileName(name) ? name : nil
    }

    // MARK: - Copy and move

    /// Copies `source` to `destination`, or to the next free name if that got taken meanwhile. A copy that fails
    /// half-way (disk full, unreadable file) is removed again.
    public static func copy(_ source: URL, to destination: URL, progress: JobProgress? = nil) throws -> URL {
        try place(source, at: destination, progress) { dest in
            do {
                try FileManager.default.copyItem(at: source, to: dest)
            } catch {
                if !isNameTaken(error) { try? FileManager.default.removeItem(at: dest) }
                throw error
            }
        }
    }

    /// Moves `source` to `destination`, or to the next free name if that got taken meanwhile.
    public static func move(_ source: URL, to destination: URL, progress: JobProgress? = nil) throws -> URL {
        try place(source, at: destination, progress) { try FileManager.default.moveItem(at: source, to: $0) }
    }

    /// Copies or moves `url` into `directory`. Returns nil when there is nothing to do (moving to where it is).
    public static func transfer(_ url: URL, into directory: URL, copy: Bool, progress: JobProgress? = nil) throws -> FileChange? {
        if !copy, sameLocation(url.deletingLastPathComponent(), directory) { return nil }
        let dest = uniqueURL(for: url.lastPathComponent, in: directory, isFolder: isPlainFolder(url))
        return copy ? .created(try self.copy(url, to: dest, progress: progress))
            : .moved(from: url, to: try move(url, to: dest, progress: progress))
    }

    private static func place(_ source: URL, at destination: URL, _ progress: JobProgress?,
                              _ body: (URL) throws -> Void) throws -> URL {
        defer { progress?.finish(source) }
        guard exists(source) else { throw FileOpError.missing }
        let directory = destination.deletingLastPathComponent()
        // Without this check a copy keeps descending into itself until the path is too long.
        guard !isInside(directory, source) else { throw FileOpError.intoItself }
        let isFolder = isPlainFolder(source)
        var dest = destination
        for _ in 0..<20 {
            if exists(dest) {
                dest = uniqueURL(for: destination.lastPathComponent, in: directory, isFolder: isFolder)
            }
            do {
                if let progress {
                    try progress.watching(source, arriveAt: dest) { try body(dest) }
                } else {
                    try body(dest)
                }
                return dest
            } catch where isNameTaken(error) {
                continue // somebody else created it between the check and the copy
            }
        }
        throw FileOpError.nameTaken
    }

    private static func isNameTaken(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == NSCocoaErrorDomain && e.code == NSFileWriteFileExistsError
    }

    // MARK: - Undo

    /// Reverses `changes` (last one first): moves go back, created files go to the Trash. The returned
    /// changes undo the undo.
    public static func revert(_ changes: [FileChange]) -> FileJobResult {
        var result = FileJobResult()
        for change in changes.reversed() {
            switch change {
            case .created(let url):
                result.attempt(url) {
                    guard exists(url) else { throw FileOpError.missing }
                    var trashed: NSURL?
                    try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                    return (trashed as URL?).map { .moved(from: url, to: $0) }
                }
            case .moved(let from, let to):
                result.attempt(to) {
                    guard exists(to) else { throw FileOpError.missing }
                    guard !exists(from) || sameFile(from, to) else { throw FileOpError.nameTaken }
                    try FileManager.default.moveItem(at: to, to: from)
                    return .moved(from: to, to: from)
                }
            }
        }
        return result
    }

    /// True for "a.txt" and "A.txt" when both name the same file (a case-only rename).
    public static func sameFile(_ a: URL, _ b: URL) -> Bool {
        var sa = stat(), sb = stat()
        return lstat(a.path, &sa) == 0 && lstat(b.path, &sb) == 0 && sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino
            && nameKey(a.lastPathComponent) == nameKey(b.lastPathComponent)
    }

    // MARK: - Archives

    /// Zips `sources` (all in the same folder) and moves the finished archive to `destination`.
    /// The archive is built elsewhere, so no half-written file shows up on the desktop. bsdtar marks names as
    /// UTF-8 (zip and ditto don't, which garbles "ç" and "ş" on Windows) and adds no __MACOSX folder.
    public static func compress(_ sources: [URL], to destination: URL, progress: JobProgress? = nil) throws -> URL {
        guard let first = sources.first else { throw FileOpError.missing }
        let fm = FileManager.default
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination.deletingLastPathComponent(), create: true)
        defer { try? fm.removeItem(at: temp) }
        let archive = temp.appendingPathComponent("archive.zip")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.currentDirectoryURL = first.deletingLastPathComponent()
        process.arguments = ["--format", "zip", "--no-mac-metadata", "-cf", archive.path, "--"] + sources.map(\.lastPathComponent)
        process.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        try process.run()

        // bsdtar answers SIGINFO with "In: 3 files, 1234 bytes; Out: …" on stderr.
        let ask = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        ask.schedule(deadline: .now() + 0.5, repeating: 0.5)
        ask.setEventHandler { if process.isRunning { kill(process.processIdentifier, SIGINFO) } }
        if progress != nil { ask.resume() } else { ask.activate(); ask.cancel() }
        var messages: [String] = []
        var rest = ""
        while case let data = errors.fileHandleForReading.availableData, !data.isEmpty {
            rest += String(decoding: data, as: UTF8.self)
            var lines = rest.components(separatedBy: "\n")
            rest = lines.removeLast()
            for line in lines {
                if let bytes = bytesRead(in: line) { progress?.update(bytes) } else if !line.hasPrefix("Current: ") { messages.append(line) }
            }
        }
        process.waitUntilExit()
        ask.cancel()
        guard process.terminationStatus == 0 else {
            throw FileOpError.toolFailed((messages + [rest]).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return try move(archive, to: destination)
    }

    /// The byte count in bsdtar's "In: 3 files, 1234 bytes; Out: …" line.
    static func bytesRead(in line: String) -> Int64? {
        guard line.hasPrefix("In: "), let comma = line.range(of: ", "), let end = line.range(of: " bytes;") ,
              comma.upperBound < end.lowerBound else { return nil }
        return Int64(line[comma.upperBound..<end.lowerBound])
    }
}
