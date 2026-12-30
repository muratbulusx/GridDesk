import AppKit
import GridDeskCore
import Observation

/// An app in one of the panel's lists.
struct AppLoad: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: NSImage
    /// 0...1 for processor and graphics.
    var share = 0.0
    /// Bytes per second.
    var received = 0.0
    var sent = 0.0

    @MainActor private static var known: [String: (name: String, icon: NSImage)] = [:]

    @MainActor
    init(path: String, share: Double = 0, received: Double = 0, sent: Double = 0) {
        let isApp = path.hasSuffix(".app")
        let info = Self.known[path] ?? {
            let name = isApp ? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "") : (path as NSString).lastPathComponent
            return (name, NSWorkspace.shared.icon(forFile: path))
        }()
        Self.known[path] = info
        (id, name, icon) = (path, info.name, info.icon)
        (self.share, self.received, self.sent) = (share, received, sent)
    }
}

/// Load of the Mac. Measures only while someone is looking.
@MainActor
@Observable
final class SystemMonitor {
    static let shared = SystemMonitor()

    private(set) var cpu = 0.0
    private(set) var gpu: Double?
    private(set) var temperature: Double?
    private(set) var memory = Sampler.Memory()
    private(set) var cpuHistory = History()
    private(set) var gpuHistory = History()
    private(set) var memoryHistory = History()
    private(set) var topCPU: [AppLoad] = []
    private(set) var topGPU: [AppLoad] = []
    let bootDate = Sampler.bootDate

    private let sampler = Sampler()
    private let queue = DispatchQueue(label: "GridDesk.system", qos: .utility)
    private var timer: Timer?

    var isWatched = false {
        didSet {
            guard isWatched != oldValue else { return }
            timer?.invalidate()
            timer = nil
            guard isWatched else { return }
            sample()
            // The first reading has nothing to compare with; the second should not take two seconds.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { if self.isWatched { self.sample() } } }
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func sample() {
        let sampler = self.sampler
        let count = AppController.demoDirectory == nil ? 4 : 50
        nonisolated(unsafe) let unsafeSampler = sampler // only ever used on `queue`
        queue.async {
            let cpu = unsafeSampler.cpuLoad(), gpu = unsafeSampler.gpuLoad(), memory = unsafeSampler.memory(), temperature = unsafeSampler.temperature()
            let topCPU = unsafeSampler.topCPU(count), topGPU = unsafeSampler.topGPU(count)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let cpu {
                    self.cpu = cpu
                    self.cpuHistory.add(cpu)
                }
                self.gpu = gpu
                if let gpu { self.gpuHistory.add(gpu) }
                self.memory = memory
                self.memoryHistory.add(memory.total > 0 ? memory.used / memory.total : 0)
                self.temperature = temperature
                self.topCPU = topCPU.filter { AppController.mayList($0.path) }.prefix(4).map { AppLoad(path: $0.path, share: $0.value) }
                self.topGPU = topGPU.filter { $0.value >= 0.005 && AppController.mayList($0.path) }.prefix(3).map { AppLoad(path: $0.path, share: $0.value) }
            } }
        }
    }
}

/// Speed of the network connections, and which apps use them.
@MainActor
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    enum SpeedTest: Equatable {
        case idle, running, failed
        /// Bits per second.
        case done(download: Double, upload: Double)
    }

    private(set) var download = 0.0
    private(set) var upload = 0.0
    private(set) var downloadHistory = History()
    private(set) var uploadHistory = History()
    private(set) var sessionReceived = 0.0
    private(set) var sessionSent = 0.0
    private(set) var apps: [AppLoad] = []
    private(set) var address: String?
    private(set) var speedTest = SpeedTest.idle

    var showsInMenuBar = UserDefaults.standard.bool(forKey: "networkInMenuBar") {
        didSet {
            UserDefaults.standard.set(showsInMenuBar, forKey: "networkInMenuBar")
            updateTimer()
        }
    }

    var isWatched = false {
        didSet {
            guard isWatched != oldValue else { return }
            updateTimer()
            if isWatched {
                // Not in the pictures for the README.
                address = AppController.demoDirectory == nil ? NetworkSampler.localAddress() : nil
                watchApps()
            }
        }
    }

    /// Text for the menu bar, "↓ 2,4 MB/s", or nil.
    var onMenuBarText: ((String?) -> Void)? { didSet { reportToMenuBar() } }

    private var last: (received: UInt64, sent: UInt64, date: Date)?
    private var timer: Timer?
    private var isListingApps = false

    private init() { updateTimer() }

    private func updateTimer() {
        timer?.invalidate()
        timer = nil
        reportToMenuBar()
        guard isWatched || showsInMenuBar else { return }
        sample()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        let now = NetworkSampler.totals(), date = Date()
        defer { last = (now.received, now.sent, date) }
        guard let last else { return }
        let seconds = date.timeIntervalSince(last.date)
        guard seconds > 0.2 else { return }
        if now.received >= last.received { sessionReceived += Double(now.received - last.received) }
        if now.sent >= last.sent { sessionSent += Double(now.sent - last.sent) }
        // After a pause the average says nothing about the speed right now.
        guard seconds < 5 else { return }
        download = Meters.rate(from: last.received, to: now.received, seconds: seconds)
        upload = Meters.rate(from: last.sent, to: now.sent, seconds: seconds)
        downloadHistory.add(download)
        uploadHistory.add(upload)
        reportToMenuBar()
    }

    private func reportToMenuBar() {
        onMenuBarText?(showsInMenuBar ? "↓ \(Meters.speed(download))  ↑ \(Meters.speed(upload))" : nil)
    }

    private func watchApps() {
        guard isWatched, !isListingApps else { return }
        isListingApps = true
        DispatchQueue.global(qos: .utility).async {
            let list = NetworkSampler.topApps(AppController.demoDirectory == nil ? 5 : 50).filter { AppController.mayList($0.path) }.prefix(5)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.isListingApps = false
                self.apps = list.map { AppLoad(path: $0.path, received: $0.received, sent: $0.sent) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.watchApps() } }
            } }
        }
    }

    /// Uses `networkQuality`, macOS's own test against Apple's servers. Takes about 20 seconds.
    func testSpeed() {
        guard speedTest != .running else { return }
        speedTest = .running
        DispatchQueue.global(qos: .userInitiated).async {
            let output = Sampler.output("/usr/bin/networkQuality", ["-c", "-s"]) ?? ""
            let result = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [String: Any]
            let down = (result?["dl_throughput"] as? NSNumber)?.doubleValue ?? 0, up = (result?["ul_throughput"] as? NSNumber)?.doubleValue ?? 0
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.speedTest = down > 0 ? .done(download: down, upload: up) : .failed
            } }
        }
    }
}
