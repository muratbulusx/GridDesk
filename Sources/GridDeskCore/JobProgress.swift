import Foundation

/// How far a file job is, in bytes. Written by the job, read by the menu bar.
public final class JobProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var sizes: [URL: Int64]?
    private var finished = Set<URL>()
    private var current: Int64 = 0

    public init() {}

    /// Adds up the size of the sources in the background, so that small jobs don't wait for it.
    public func expect(_ sources: [URL]) {
        DispatchQueue.global(qos: .utility).async { self.setSizes(sources) }
    }

    func setSizes(_ sources: [URL]) {
        var result: [URL: Int64] = [:]
        for url in sources { result[url] = Self.size(of: url) }
        lock.withLock { sizes = result }
    }

    /// Bytes processed of the source being worked on.
    func update(_ bytes: Int64) { lock.withLock { current = max(current, bytes) } }

    /// For work that knows how far it is by itself, such as converting a video.
    public func report(_ fraction: Double, of source: URL) {
        lock.withLock { current = max(current, Int64(Double(sizes?[source] ?? 0) * min(1, max(0, fraction)))) }
    }

    public func finish(_ source: URL) {
        lock.withLock {
            finished.insert(source)
            current = 0
        }
    }

    /// 0...1, or nil while the total is unknown.
    public var fraction: Double? {
        lock.withLock {
            guard let sizes else { return nil }
            let total = sizes.values.reduce(0, +)
            guard total > 0 else { return nil }
            let done = finished.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) } + current
            return min(1, Double(done) / Double(total))
        }
    }

    /// Reports how much of `source` has arrived at `destination` while `body` copies it.
    func watching(_ source: URL, arriveAt destination: URL, _ body: () throws -> Void) rethrows {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
        timer.setEventHandler { [weak self] in self?.update(Self.size(of: destination, written: true)) }
        timer.resume()
        defer { timer.cancel() }
        try body()
    }

    /// Size of a file or of everything in a folder. With `written`, only what is really on disk already:
    /// a copy can reserve its full length before the data arrives.
    static func size(of url: URL, written: Bool = false) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey]
        func one(_ url: URL) -> Int64 {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { return 0 }
            let length = v.fileSize ?? 0
            return Int64(written ? min(length, v.totalFileAllocatedSize ?? length) : length)
        }
        let start = URL(fileURLWithPath: url.path) // no cached values
        var total = one(start)
        guard (try? start.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
              let files = FileManager.default.enumerator(at: start, includingPropertiesForKeys: Array(keys)) else { return total }
        for case let file as URL in files { total += one(file) }
        return total
    }
}
