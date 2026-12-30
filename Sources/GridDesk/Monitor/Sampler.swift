import AppKit
import Darwin
import GridDeskCore
import IOKit

/// Reads the counters of the system. Not thread-safe: use it from one queue.
final class Sampler {
    struct Memory: Equatable {
        enum Pressure: Equatable { case normal, high, critical }
        var used = 0.0, total = 0.0, compressed = 0.0, cached = 0.0, swap = 0.0
        var pressure = Pressure.normal
    }

    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var lastGPUTimes: (times: [String: Double], date: Date)?
    private let temperatures = TemperatureSensors()
    private let host = mach_host_self()
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)

    // MARK: - Processor

    /// 0...1 since the last call; nil on the first one.
    func cpuLoad() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard status == KERN_SUCCESS else { return nil }
        let ticks = (user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
        defer { lastTicks = ticks }
        return lastTicks.map { Meters.cpuLoad(from: $0, to: ticks) }
    }

    /// Apps that use the processor most, as a share of the whole processor.
    func topCPU(_ limit: Int) -> [(path: String, value: Double)] {
        guard let output = Self.output("/bin/ps", ["-Axo", "pcpu=,comm="]) else { return [] }
        let cores = self.cores
        return Meters.ranked(output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let load = Double(parts[0].replacingOccurrences(of: ",", with: ".")) else { return nil }
            return (parts[1].trimmingCharacters(in: .whitespaces), load / 100 / cores)
        }, limit: limit)
    }

    // MARK: - Graphics

    /// 0...1, or nil if the graphics driver doesn't say.
    func gpuLoad() -> Double? {
        var highest: Double?
        Self.eachService("IOAccelerator") { service in
            guard let statistics = Self.property(service, "PerformanceStatistics") as? [String: Any],
                  let percent = (statistics["Device Utilization %"] ?? statistics["GPU Activity(%)"]) as? NSNumber else { return }
            highest = max(highest ?? 0, percent.doubleValue / 100)
        }
        return highest
    }

    /// Apps that used the graphics processor most since the last call.
    func topGPU(_ limit: Int) -> [(path: String, value: Double)] {
        var times: [String: Double] = [:]
        Self.eachService("IOAccelerator") { service in
            var iterator: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else { return }
            defer { IOObjectRelease(iterator) }
            while case let client = IOIteratorNext(iterator), client != 0 {
                defer { IOObjectRelease(client) }
                guard let creator = Self.property(client, "IOUserClientCreator") as? String, creator.hasPrefix("pid "),
                      let pid = Int32(creator.dropFirst(4).prefix { $0.isNumber }), let usage = Self.property(client, "AppUsage") as? [[String: Any]] else { continue }
                let time = usage.reduce(0.0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) }
                if time > 0, let path = Self.path(of: pid) { times["\(pid) \(path)", default: 0] += time }
            }
        }
        let now = Date()
        defer { lastGPUTimes = (times, now) }
        guard let last = lastGPUTimes, now.timeIntervalSince(last.date) > 0.1 else { return [] }
        let elapsed = now.timeIntervalSince(last.date) * 1_000_000_000
        return Meters.ranked(times.compactMap { key, time in
            guard let before = last.times[key], time > before, let space = key.firstIndex(of: " ") else { return nil }
            return (String(key[key.index(after: space)...]), min(1, (time - before) / elapsed))
        }, limit: limit)
    }

    // MARK: - Memory

    func memory() -> Memory {
        var result = Memory()
        result.total = Double(ProcessInfo.processInfo.physicalMemory)
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        if status == KERN_SUCCESS {
            let page = Double(getpagesize())
            // As Activity Monitor counts: apps + wired + compressed.
            let apps = max(0, Double(info.internal_page_count) - Double(info.purgeable_count))
            result.compressed = Double(info.compressor_page_count) * page
            result.cached = (Double(info.external_page_count) + Double(info.purgeable_count)) * page
            result.used = min(result.total, (apps + Double(info.wire_count)) * page + result.compressed)
        }
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { result.swap = Double(swap.xsu_used) }
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            result.pressure = level >= 4 ? .critical : level >= 2 ? .high : .normal
        }
        return result
    }

    // MARK: - Other

    /// Average temperature of the chip in °C, or nil on Macs that don't show it.
    func temperature() -> Double? { temperatures.chip() }

    static var bootDate: Date? {
        var time = timeval(), size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    // MARK: - Helpers

    static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    static func output(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private static func eachService(_ name: String, _ body: (io_service_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            body(service)
            IOObjectRelease(service)
        }
    }

    private static func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

/// The temperature sensors of Apple silicon. Apple has no public interface for them, so the functions are looked
/// up at run time; if a future macOS drops them, the panel just shows no temperature.
private final class TemperatureSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias FloatValue = @convention(c) (CFTypeRef, Int32) -> Double

    private static let temperatureEvent: Int64 = 15
    private var sensors: [CFTypeRef] = []
    private var client: CFTypeRef?
    private var copyEvent: CopyEvent?
    private var floatValue: FloatValue?

    init() {
        guard let kit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return }
        func function<T>(_ name: String, _ type: T.Type) -> T? { dlsym(kit, name).map { unsafeBitCast($0, to: type) } }
        guard let create = function("IOHIDEventSystemClientCreate", Create.self), let setMatching = function("IOHIDEventSystemClientSetMatching", SetMatching.self),
              let copyServices = function("IOHIDEventSystemClientCopyServices", CopyServices.self), let copyProperty = function("IOHIDServiceClientCopyProperty", CopyProperty.self),
              let copyEvent = function("IOHIDServiceClientCopyEvent", CopyEvent.self), let floatValue = function("IOHIDEventGetFloatValue", FloatValue.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        self.client = client
        self.copyEvent = copyEvent
        self.floatValue = floatValue
        let services = (copyServices(client)?.takeRetainedValue() as? [CFTypeRef]) ?? []
        sensors = services.filter { (copyProperty($0, "Product" as CFString)?.takeRetainedValue() as? String)?.contains("tdie") == true }
    }

    func chip() -> Double? {
        guard let copyEvent, let floatValue else { return nil }
        let values = sensors.compactMap { copyEvent($0, Self.temperatureEvent, 0, 0)?.takeRetainedValue() }
            .map { floatValue($0, Int32(Self.temperatureEvent << 16)) }.filter { $0 > 5 && $0 < 130 }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
