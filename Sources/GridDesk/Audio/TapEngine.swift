import CoreAudio
import Foundation
import GridDeskCore

/// Changes the volume of one app: takes the app's sound out of the normal mix and plays it itself, louder or quieter.
///
/// macOS plays the app normally again as soon as this object goes away, even if GridDesk crashes.
@available(macOS 14.2, *)
final class TapEngine {
    enum Failure: Error { case status(String, OSStatus) }

    let processes: [AudioObjectID]
    let deviceUID: String
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    /// Shared with the audio thread, which must never wait for a lock. Single aligned values can't be read half-written.
    private let state: UnsafeMutablePointer<SoundGain>

    var gain: Float {
        get { state.pointee.target }
        set { state.pointee.target = newValue }
    }

    /// Loudest samples since the last call, before and after changing the volume.
    func takePeaks() -> (input: Float, output: Float) {
        defer { state.pointee.loudestInput = 0; state.pointee.loudestOutput = 0 }
        return (state.pointee.loudestInput, state.pointee.loudestOutput)
    }

    init(processes: [AudioObjectID], deviceUID: String, gain: Float) throws {
        self.processes = processes
        self.deviceUID = deviceUID
        state = .allocate(capacity: 1)
        state.initialize(to: SoundGain(gain))
        do { try start() } catch {
            tearDown()
            state.deallocate()
            throw error
        }
    }

    deinit {
        tearDown()
        state.deallocate()
    }

    private func check(_ what: String, _ status: OSStatus) throws {
        guard status == noErr else { throw Failure.status(what, status) }
    }

    private func start() throws {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "GridDesk"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped // silent in the normal mix only while we play it
        try check("tap", AudioHardwareCreateProcessTap(description, &tap))

        // A device that nobody else sees: the app's sound goes in, the real output device is behind it.
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "GridDesk Volume",
            kAudioAggregateDeviceUIDKey: "GridDesk-" + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check("device", AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device))

        let state = self.state
        try check("procedure", AudioDeviceCreateIOProcIDWithBlock(&procedure, device, nil) { _, input, _, output, _ in
            state.pointee.render(input, output)
        })
        ignoreMicrophone()
        try check("start", AudioDeviceStart(device, procedure))
    }

    /// A headset's microphone is an input of the same device. Reading it would switch it on, with the orange dot.
    private func ignoreMicrophone() {
        let streams = device.ids(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).count
        guard streams > 1, let procedure else { return }
        // struct AudioHardwareIOProcStreamUsage { void *proc; UInt32 count; UInt32 isOn[count]; }
        let offset = MemoryLayout<UnsafeRawPointer>.size + MemoryLayout<UInt32>.size
        let size = offset + streams * MemoryLayout<UInt32>.size
        let usage = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { usage.deallocate() }
        usage.storeBytes(of: unsafeBitCast(procedure, to: UnsafeRawPointer.self), as: UnsafeRawPointer.self)
        usage.storeBytes(of: UInt32(streams), toByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UInt32.self)
        for i in 0..<streams { usage.storeBytes(of: i == streams - 1 ? 1 : 0, toByteOffset: offset + i * 4, as: UInt32.self) } // the tap comes last
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIOProcStreamUsage, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(size), usage)
    }

    private func tearDown() {
        if device != kAudioObjectUnknown {
            if let procedure {
                AudioDeviceStop(device, procedure)
                AudioDeviceDestroyIOProcID(device, procedure)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procedure = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }
}

/// The permission "System Audio Recording". macOS has no public way to ask for it: without it a tap simply
/// delivers silence, and the app whose volume was changed would fall silent.
enum AudioCapturePermission {
    enum Status { case granted, denied, unknown }

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let library = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    static var status: Status {
        guard let library, let function = dlsym(library, "TCCAccessPreflight") else { return .granted }
        switch unsafeBitCast(function, to: Preflight.self)(service, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .unknown
        }
    }

    static func request() async -> Bool {
        guard let library, let function = dlsym(library, "TCCAccessRequest") else { return true }
        return await withCheckedContinuation { continuation in
            unsafeBitCast(function, to: Request.self)(service, nil) { continuation.resume(returning: $0) }
        }
    }
}
