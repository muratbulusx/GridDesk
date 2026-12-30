import AppKit
import AudioToolbox
import CoreAudio
import GridDeskCore
import Observation

/// Sound devices, their volume, and the volume of single apps.
@MainActor
@Observable
final class AudioMixer {
    static let shared = AudioMixer()

    struct Device: Identifiable, Equatable {
        let id: AudioObjectID
        let uid: String
        let name: String
    }

    struct App: Identifiable, Equatable {
        /// Path of the app; its settings are stored under this.
        let id: String
        let name: String
        let icon: NSImage
        var isPlaying: Bool
        fileprivate var processes: [AudioObjectID]
    }

    /// What the user chose for an app.
    struct Choice: Equatable {
        /// 0...1.5, 1 = unchanged.
        var volume: Double = 1
        var isMuted = false
        /// UID of the output device, nil = wherever everything else plays.
        var device: String?

        var gain: Double { isMuted ? 0 : volume }
        var isDefault: Bool { self == Choice() }
    }

    static let loudest = 1.5

    private(set) var outputs: [Device] = []
    private(set) var inputs: [Device] = []
    private(set) var output = AudioObjectID(kAudioObjectUnknown)
    private(set) var input = AudioObjectID(kAudioObjectUnknown)
    private(set) var alerts = AudioObjectID(kAudioObjectUnknown)
    /// nil when the device has no volume of its own, such as most monitors.
    private(set) var outputVolume: Double?
    private(set) var inputVolume: Double?
    private(set) var isOutputMuted = false
    private(set) var apps: [App] = []
    private(set) var choices: [String: Choice] = [:]
    private(set) var needsPermission = false
    private(set) var problem: String?

    /// Changing single apps needs macOS 14.2.
    let canMixApps: Bool

    private var observations: [AudioObservation?] = []
    private var deviceObservations: [AudioObservation?] = []
    private var processObservations: [AudioObjectID: AudioObservation] = [:]
    private var engines: [String: AnyObject] = [:]
    private var silentSince: [String: Date] = [:]
    private var refreshScheduled = false
    private var isAsking = false
    private var icons: [String: NSImage] = [:]
    private static let storageKey = "mixer"

    private init() {
        if #available(macOS 14.2, *) { canMixApps = true } else { canMixApps = false }
        let stored = UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: [String: Any]] ?? [:]
        choices = stored.mapValues { d in
            Choice(volume: min(Self.loudest, max(0, d["volume"] as? Double ?? 1)), isMuted: d["muted"] as? Bool ?? false, device: d["device"] as? String)
        }
        for property in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice,
                         kAudioHardwarePropertyDefaultSystemOutputDevice, kAudioHardwarePropertyProcessObjectList] {
            observations.append(AudioObjectID.system.observe(property) { [weak self] in self?.setNeedsRefresh() })
        }
        refresh()
    }

    /// Several notifications arrive for every change; one look afterwards is enough.
    private func setNeedsRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated {
            self.refreshScheduled = false
            self.refresh()
        } }
    }

    // MARK: - Devices

    func refresh() {
        let all = AudioObjectID.system.ids(kAudioHardwarePropertyDevices).compactMap { id -> Device? in
            guard let uid = id.string(kAudioDevicePropertyDeviceUID), !uid.hasPrefix("GridDesk-"), let name = id.string(kAudioObjectPropertyName),
                  (id.value(kAudioDevicePropertyIsHidden) ?? UInt32(0)) == 0 else { return nil }
            // Other devices often carry their owner's name.
            guard AppController.demoDirectory == nil || id.value(kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn else { return nil }
            return Device(id: id, uid: uid, name: name)
        }
        assign(\.outputs, all.filter { !$0.id.ids(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty })
        assign(\.inputs, all.filter { !$0.id.ids(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).isEmpty })
        let newOutput: AudioObjectID = AudioObjectID.system.value(kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        let newInput: AudioObjectID = AudioObjectID.system.value(kAudioHardwarePropertyDefaultInputDevice) ?? 0
        if newOutput != output || newInput != input || deviceObservations.isEmpty {
            output = newOutput
            input = newInput
            let update: @MainActor () -> Void = { [weak self] in self?.readVolumes() }
            deviceObservations = [
                output.observe(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput, update),
                output.observe(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, update),
                input.observe(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeInput, update),
            ]
        }
        assign(\.alerts, AudioObjectID.system.value(kAudioHardwarePropertyDefaultSystemOutputDevice) ?? 0)
        readVolumes()
        refreshApps()
    }

    /// Only real changes may redraw the panel.
    private func assign<T: Equatable>(_ path: ReferenceWritableKeyPath<AudioMixer, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private func readVolumes() {
        func volume(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Double? {
            guard device.canSet(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: scope) else { return nil }
            return device.value(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: scope, as: Float32.self).map(Double.init)
        }
        assign(\.outputVolume, volume(output, kAudioObjectPropertyScopeOutput))
        assign(\.inputVolume, volume(input, kAudioObjectPropertyScopeInput))
        assign(\.isOutputMuted, (output.value(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput) ?? UInt32(0)) != 0)
    }

    func select(output device: AudioObjectID) { AudioObjectID.system.set(kAudioHardwarePropertyDefaultOutputDevice, to: device) }
    func select(input device: AudioObjectID) { AudioObjectID.system.set(kAudioHardwarePropertyDefaultInputDevice, to: device) }
    func select(alerts device: AudioObjectID) { AudioObjectID.system.set(kAudioHardwarePropertyDefaultSystemOutputDevice, to: device) }

    func setOutputVolume(_ value: Double) {
        output.set(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput, to: Float32(value))
        if isOutputMuted, value > 0 { setOutputMuted(false) }
        readVolumes()
    }

    func setInputVolume(_ value: Double) {
        input.set(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeInput, to: Float32(value))
        readVolumes()
    }

    func setOutputMuted(_ muted: Bool) {
        output.set(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, to: UInt32(muted ? 1 : 0))
        readVolumes()
    }

    // MARK: - Apps

    func choice(for app: App) -> Choice { choices[app.id] ?? Choice() }

    func change(_ app: App, _ body: (inout Choice) -> Void) {
        var choice = self.choice(for: app)
        body(&choice)
        if (0.97...1.03).contains(choice.volume) { choice.volume = 1 } // easy to hit "unchanged"
        guard choice.isDefault || AudioCapturePermission.status == .granted else { return askForPermission { self.store(choice, for: app.id) } }
        store(choice, for: app.id)
    }

    private func store(_ choice: Choice, for id: String) {
        choices[id] = choice.isDefault ? nil : choice
        UserDefaults.standard.set(choices.mapValues { c -> [String: Any] in
            var d: [String: Any] = ["volume": c.volume, "muted": c.isMuted]
            if let device = c.device { d["device"] = device }
            return d
        }, forKey: Self.storageKey)
        problem = nil
        updateEngines()
    }

    /// Asks once and calls `then` if the user agrees. Without the permission nothing may be changed: the app would
    /// fall silent.
    private func askForPermission(then: @escaping @MainActor () -> Void) {
        guard AudioCapturePermission.status == .unknown else { needsPermission = true; return }
        guard !isAsking else { return } // a slider reports many values while macOS is asking
        isAsking = true
        Task {
            let granted = await AudioCapturePermission.request()
            isAsking = false
            needsPermission = !granted
            if granted { then() }
        }
    }

    private func refreshApps() {
        struct Found { var processes: [AudioObjectID] = []; var isPlaying = false; var isRegular = false }
        var found: [String: Found] = [:]
        var seen = Set<AudioObjectID>()
        let regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path })
        for process in AudioObjectID.system.ids(kAudioHardwarePropertyProcessObjectList) {
            guard let pid: pid_t = process.value(kAudioProcessPropertyPID), pid != getpid(),
                  let program = Sampler.path(of: Self.responsible(for: pid)), let app = Meters.appPath(ofExecutable: program), AppController.mayList(app) else { continue }
            seen.insert(process)
            if processObservations[process] == nil {
                processObservations[process] = process.observe(kAudioProcessPropertyIsRunningOutput) { [weak self] in self?.setNeedsRefresh() }
            }
            let plays = (process.value(kAudioProcessPropertyIsRunningOutput) ?? UInt32(0)) != 0
            found[app, default: Found()].processes.append(process)
            if plays { found[app]?.isPlaying = true }
            if regular.contains(app) { found[app]?.isRegular = true }
        }
        processObservations = processObservations.filter { seen.contains($0.key) }

        // Background helpers only show up while they make a sound, or if their volume was changed.
        let list = found.filter { $0.value.isPlaying || $0.value.isRegular || choices[$0.key] != nil }.map { path, item in
            App(id: path, name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""), icon: icon(path),
                isPlaying: item.isPlaying, processes: item.processes.sorted())
        }
        assign(\.apps, list.sorted { a, b in
            a.isPlaying != b.isPlaying ? a.isPlaying : a.name.localizedStandardCompare(b.name) == .orderedAscending
        })
        updateEngines()
    }

    private func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }

    /// Safari and other WebKit apps play sound in a helper of the system; macOS knows which app it works for.
    private static func responsible(for pid: pid_t) -> pid_t {
        typealias Function = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return pid }
        let owner = unsafeBitCast(symbol, to: Function.self)(pid)
        // Apps started from a terminal belong to it as well, but should appear under their own name.
        guard owner > 0, owner != pid, Sampler.path(of: pid).flatMap(Meters.appPath) == nil else { return pid }
        return owner
    }

    // MARK: - Engines

    /// An engine runs only while its app plays: it keeps the sound hardware busy and the Mac awake.
    private func updateEngines() {
        guard #available(macOS 14.2, *) else { return }
        guard choices.isEmpty == false || engines.isEmpty == false else { return }
        var wanted = Set<String>()
        let defaultUID = outputs.first { $0.id == output }?.uid
        for app in apps {
            guard let choice = choices[app.id] else { continue }
            if app.isPlaying { silentSince[app.id] = nil } else {
                // Stays a moment longer, so that a short pause doesn't stop and start it.
                guard engines[app.id] != nil else { continue }
                let since = silentSince[app.id] ?? Date()
                silentSince[app.id] = since
                guard Date().timeIntervalSince(since) < 3 else { continue }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { MainActor.assumeIsolated { self.setNeedsRefresh() } }
            }
            let device = choice.device.flatMap { uid in outputs.contains { $0.uid == uid } ? uid : nil } ?? defaultUID
            guard let device else { continue }
            wanted.insert(app.id)
            if let engine = engines[app.id] as? TapEngine, engine.processes == app.processes, engine.deviceUID == device {
                engine.gain = Float(choice.gain)
                continue
            }
            guard AudioCapturePermission.status == .granted else {
                askForPermission { self.updateEngines() }
                wanted.remove(app.id)
                continue
            }
            needsPermission = false
            do {
                engines[app.id] = nil // the old one first: two would play the app twice
                engines[app.id] = try TapEngine(processes: app.processes, deviceUID: device, gain: Float(choice.gain))
            } catch {
                NSLog("GridDesk: volume engine for %@ failed: %@", app.id, "\(error)")
                problem = String(format: L("sound.failed", "The volume of %@ couldn't be changed."), app.name)
            }
        }
        for id in engines.keys where !wanted.contains(id) {
            engines[id] = nil
            silentSince[id] = nil
        }
    }

    /// Whether the volume of a playing app really changes, for `writeDiagnostics`.
    var diagnostics: String {
        guard #available(macOS 14.2, *) else { return "" }
        let state = "permission \(AudioCapturePermission.status), playing \(apps.filter(\.isPlaying).map(\.name)), problem \(problem ?? "none")"
        return ([state] + engines.compactMap { id, engine in
            guard let engine = engine as? TapEngine else { return nil }
            let peaks = engine.takePeaks()
            return "\((id as NSString).lastPathComponent): gain \(engine.gain) in \(peaks.input) out \(peaks.output)"
        }).joined(separator: "\n")
    }

    func shutDown() { engines = [:] }
}
