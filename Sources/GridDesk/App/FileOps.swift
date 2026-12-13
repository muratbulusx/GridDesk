import AppKit

/// File-system helpers used by the desktop (all synchronous; callers run them off the main thread when large).
enum FileOps {
    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let ka = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let kb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let ka, let kb else { return false }
        return ka.isEqual(kb)
    }

    /// `name` in `directory`, or "name 2", "name 3"… when taken (extension kept).
    static func uniqueURL(for name: String, in directory: URL) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ext.isEmpty ? name : ns.deletingPathExtension
        var i = 2
        repeat {
            let newName = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            i += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    /// Copies or moves `url` into `directory`, returning the final URL.
    @discardableResult
    static func transfer(_ url: URL, into directory: URL, copy: Bool) throws -> URL {
        let fm = FileManager.default
        if !copy, url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL {
            return url
        }
        let dest = uniqueURL(for: url.lastPathComponent, in: directory)
        if copy {
            try fm.copyItem(at: url, to: dest)
        } else {
            try fm.moveItem(at: url, to: dest)
        }
        return dest
    }

    static func isValidFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains(":") && name != "." && name != ".." && !name.hasPrefix(".")
    }
}
