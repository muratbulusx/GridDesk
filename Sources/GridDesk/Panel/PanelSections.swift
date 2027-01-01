import CoreAudio
import GridDeskCore
import SwiftUI

// MARK: - Desktop

/// Lets SwiftUI follow `Settings`, which reports changes with a notification.
@MainActor
@Observable
final class DesktopOptions {
    private var revision = 0
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: .gridDeskSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }

    func binding<T>(_ path: ReferenceWritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { _ = self.revision; return Settings.shared[keyPath: path] }, set: { Settings.shared[keyPath: path] = $0 })
    }
}

struct DesktopSection: View {
    let actions: GridDeskActions?
    let close: () -> Void
    @State private var options = DesktopOptions()
    @State private var opensAtLogin = LoginItem.isEnabled
    @Bindable private var wheel = MouseWheel.shared

    var body: some View {
        VStack(spacing: 10) {
            Card(title: L("panel.icons", "Icons")) {
                slider(L("menu.iconSize", "Icon Size"), options.binding(\.iconSize), 32...128, step: 4)
                slider(L("menu.spacing", "Spacing"), options.binding(\.cellWidth), 70...180, step: 2)
                slider(L("menu.textSize", "Text Size"), options.binding(\.textSize), 10...16, step: 1)
                HStack {
                    Text(L("menu.labelLines", "Label Lines"))
                    Spacer()
                    Picker("", selection: options.binding(\.labelLines)) { ForEach(1...5, id: \.self) { Text(String($0)).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SwitchRow(title: L("menu.showItemInfo", "Show Item Info"), isOn: options.binding(\.showItemInfo))
            }
            Card(title: L("panel.arrangement", "Arrangement")) {
                SwitchRow(title: L("menu.autoArrange", "Auto Arrange"), isOn: Binding(get: { options.binding(\.autoArrange).wrappedValue }, set: { _ in actions?.toggleAutoArrange() }))
                HStack {
                    Menu(L("menu.arrangeBy", "Arrange By")) {
                        ForEach(SortKey.allCases, id: \.self) { key in Button(key.title) { actions?.arrange(by: key) } }
                    }
                    .fixedSize()
                    Button(L("menu.cleanUp", "Clean Up")) { actions?.cleanUp() }
                    Spacer()
                }
            }
            Card {
                SwitchRow(title: L("wheel.windows", "Mouse wheel like in Windows"), detail: wheel.isNaturalScrollingOn
                    ? L("wheel.windows.detail", "Turns the other way; the trackpad stays as it is")
                    : L("wheel.windows.already", "It already is: natural scrolling is off in macOS"), isOn: $wheel.scrollsLikeWindows)
                if wheel.needsPermission {
                    NoticeRow(text: wheel.permissionHint, button: L("sound.permission.open", "Open System Settings")) { wheel.openSettings() }
                }
            }
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("panel.convert", "Convert files"))
                        Text(L("panel.convert.detail", "Or right-click a file and choose Convert To"))
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button(L("panel.convert.choose", "Choose…")) { close(); actions?.chooseFilesToConvert() }
                }
                Divider()
                SwitchRow(title: L("menu.launchAtLogin", "Launch at Login"), isOn: Binding(get: { opensAtLogin }, set: { LoginItem.setEnabled($0); opensAtLogin = LoginItem.isEnabled }))
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<CGFloat>, _ range: ClosedRange<CGFloat>, step: CGFloat) -> some View {
        HStack {
            Text(title).frame(width: 104, alignment: .leading)
            // Rounded by hand: a stepped slider draws a tick for every step.
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step }), in: range).controlSize(.small)
            Text(String(Int(value.wrappedValue))).monospacedDigit().foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Keep Awake

struct AwakeSection: View {
    @Bindable var awake = KeepAwake.shared
    @State private var choosesTime = false
    @State private var time = Date().addingTimeInterval(3600)

    private static let lengths = [15, 30, 60, 120, 240, 480]

    var body: some View {
        VStack(spacing: 10) {
            Card {
                HStack(spacing: 10) {
                    Image(systemName: awake.isOn ? "sun.max.fill" : "moon.zzz.fill").font(.system(size: 22)).foregroundStyle(awake.isOn ? .orange : .secondary)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(awake.isOn ? L("awake.on", "The Mac stays awake") : L("awake.off", "The Mac sleeps as usual")).fontWeight(.medium)
                        status.font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    Toggle("", isOn: Binding(get: { awake.isOn }, set: { $0 ? awake.start(minutes: nil) : awake.stop() })).toggleStyle(.switch).labelsHidden()
                        .accessibilityLabel(L("panel.awake", "Keep Awake"))
                }
                if let notice = awake.notice { NoticeRow(text: notice) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Self.lengths, id: \.self) { minutes in chip(label(minutes)) { awake.start(minutes: minutes) } }
                    chip("∞", help: L("awake.forever", "Until switched off")) { awake.start(minutes: nil) }
                    chip(L("awake.until", "Until…")) { choosesTime.toggle() }
                }
                if choosesTime {
                    HStack {
                        DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden()
                        Button(L("awake.untilStart", "Stay awake until then")) {
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                            awake.start(until: KeepAwakeRules.nextOccurrence(hour: parts.hour ?? 0, minute: parts.minute ?? 0, after: Date()))
                            choosesTime = false
                        }
                        Spacer()
                    }
                }
            }
            Card {
                SwitchRow(title: L("awake.lid", "Also with the lid closed"), detail: lidDetail, isOn: $awake.worksWithLidClosed).disabled(awake.lid == .preparing)
                Divider()
                SwitchRow(title: L("awake.display", "Keep the screen on too"), isOn: $awake.keepsDisplayOn)
                if Battery.read() != nil {
                    Divider()
                    HStack {
                        Text(L("awake.floor", "Stop when the battery is at"))
                        Spacer()
                        Picker("", selection: $awake.batteryFloor) { ForEach([5, 10, 15, 20, 30, 50], id: \.self) { Text(percent(Double($0) / 100)).tag($0) } }
                            .labelsHidden().fixedSize()
                    }
                }
            }
        }
    }

    private var lidDetail: String {
        switch awake.lid {
        case .preparing: return L("awake.lid.preparing", "Asking macOS…")
        case .on: return L("awake.lid.on", "On: the Mac keeps running when you close it. Don't put it in a bag like this.")
        case .off:
            return awake.isOn ? L("awake.lid.sleeps", "Off: the Mac sleeps when you close the lid") : L("awake.lid.off", "Applies while Keep Awake is on")
        }
    }

    @ViewBuilder private var status: some View {
        if let session = awake.session {
            if let end = session.end {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(String(format: L("awake.left", "%1$@ left, until %2$@"), KeepAwakeRules.countdown(end.timeIntervalSince(context.date)), end.formatted(date: .omitted, time: .shortened))).monospacedDigit()
                }
            } else { Text(L("awake.forever", "Until switched off")) }
        } else { Text(L("awake.hint", "Choose how long it should stay awake")) }
    }

    private func label(_ minutes: Int) -> String {
        minutes < 60 ? String(format: L("awake.minutes", "%d min"), minutes) : String(format: L("awake.hours", "%d h"), minutes / 60)
    }

    private func chip(_ title: String, help: String? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.help(help ?? title)
    }
}

// MARK: - System

struct SystemSection: View {
    private let monitor = SystemMonitor.shared

    var body: some View {
        VStack(spacing: 10) {
            Card {
                LoadBar(title: "CPU", share: monitor.cpu, tint: .blue)
                Sparkline(lines: [(monitor.cpuHistory, .blue)], top: 1)
                rows(monitor.topCPU)
            }
            if let gpu = monitor.gpu {
                Card {
                    LoadBar(title: "GPU", share: gpu, tint: .purple)
                    Sparkline(lines: [(monitor.gpuHistory, .purple)], top: 1)
                    rows(monitor.topGPU)
                }
            }
            Card {
                LoadBar(title: "RAM", share: monitor.memory.total > 0 ? monitor.memory.used / monitor.memory.total : 0, tint: pressure.color)
                HStack(spacing: 5) {
                    Circle().fill(pressure.color).frame(width: 7, height: 7)
                    Text(pressure.text)
                    Spacer()
                    Text("\(gigabytes(monitor.memory.used)) / \(gigabytes(monitor.memory.total))").monospacedDigit()
                }
                .font(.system(size: 12))
                Group {
                    ValueRow(title: L("system.compressed", "Compressed"), value: gigabytes(monitor.memory.compressed))
                    ValueRow(title: L("system.cached", "Cached files"), value: gigabytes(monitor.memory.cached))
                    ValueRow(title: L("system.swap", "Swap used"), value: gigabytes(monitor.memory.swap))
                }
                .font(.system(size: 12))
            }
            Card {
                Group {
                    if let temperature = monitor.temperature { ValueRow(title: L("system.temperature", "Chip temperature"), value: "\(Int(temperature.rounded())) °C") }
                    if let boot = monitor.bootDate {
                        ValueRow(title: L("system.uptime", "Running for"), value: Duration.seconds(Date().timeIntervalSince(boot)).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2)))
                    }
                }
                .font(.system(size: 12))
            }
        }
        .onAppear { monitor.isWatched = true }
        .onDisappear { monitor.isWatched = false }
    }

    private var pressure: (text: String, color: Color) {
        switch monitor.memory.pressure {
        case .normal: return (L("system.pressure.normal", "Enough memory"), .green)
        case .high: return (L("system.pressure.high", "Memory is getting tight"), .orange)
        case .critical: return (L("system.pressure.critical", "Memory is full"), .red)
        }
    }

    private func rows(_ apps: [AppLoad]) -> some View {
        VStack(spacing: 5) { ForEach(apps) { AppRow(app: $0, value: percent($0.share)) } }
    }

    private func gigabytes(_ bytes: Double) -> String { Int64(bytes).formatted(.byteCount(style: .memory)) }
}

// MARK: - Network

struct NetworkSection: View {
    @Bindable private var monitor = NetworkMonitor.shared

    var body: some View {
        VStack(spacing: 10) {
            Card {
                HStack {
                    speed("arrow.down", .blue, monitor.download, L("network.download", "Download"))
                    Spacer()
                    speed("arrow.up", .green, monitor.upload, L("network.upload", "Upload"))
                    Spacer()
                }
                Sparkline(lines: [(monitor.downloadHistory, .blue), (monitor.uploadHistory, .green)],
                          top: max(100_000, monitor.downloadHistory.values.max() ?? 0, monitor.uploadHistory.values.max() ?? 0))
                SwitchRow(title: L("network.menuBar", "Show the speed in the menu bar"), isOn: $monitor.showsInMenuBar)
            }
            Card(title: L("network.apps", "Apps using the network")) {
                if monitor.apps.isEmpty { Text(L("network.noApps", "None right now")).font(.system(size: 12)).foregroundStyle(.secondary) }
                VStack(spacing: 5) { ForEach(monitor.apps) { AppRow(app: $0, value: "↓ \(Meters.speed($0.received))  ↑ \(Meters.speed($0.sent))") } }
            }
            Card {
                Group {
                    ValueRow(title: L("network.session", "Since GridDesk started"), value: "↓ \(Meters.amount(monitor.sessionReceived))  ↑ \(Meters.amount(monitor.sessionSent))")
                    if let address = monitor.address { ValueRow(title: L("network.address", "Local address"), value: address) }
                }
                .font(.system(size: 12))
                Divider()
                HStack {
                    test
                    Spacer()
                    Button(L("network.test", "Speed test")) { monitor.testSpeed() }.disabled(monitor.speedTest == .running)
                }
            }
        }
        .onAppear { monitor.isWatched = true }
        .onDisappear { monitor.isWatched = false }
    }

    @ViewBuilder private var test: some View {
        switch monitor.speedTest {
        case .idle: Text(L("network.test.hint", "Takes about 20 seconds")).font(.system(size: 12)).foregroundStyle(.secondary)
        case .running: HStack(spacing: 6) { ProgressView().controlSize(.small); Text(L("network.test.running", "Measuring…")).font(.system(size: 12)) }
        case .failed: Text(L("network.test.failed", "No connection to the test server")).font(.system(size: 12)).foregroundStyle(.secondary)
        case .done(let down, let up): Text("↓ \(megabits(down))  ↑ \(megabits(up))").monospacedDigit().fontWeight(.medium)
        }
    }

    private func megabits(_ bits: Double) -> String { (bits / 1_000_000).formatted(.number.precision(.fractionLength(bits < 10_000_000 ? 1 : 0))) + " Mbps" }

    private func speed(_ symbol: String, _ color: Color, _ value: Double, _ title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(Meters.speed(value)).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sound

struct SoundSection: View {
    private let mixer = AudioMixer.shared

    var body: some View {
        VStack(spacing: 10) {
            Card {
                devicePicker("speaker.wave.2.fill", L("sound.output", "Output"), mixer.outputs, mixer.output) { mixer.select(output: $0) }
                if let volume = mixer.outputVolume {
                    HStack(spacing: 8) {
                        muteButton(mixer.isOutputMuted, L("sound.output", "Output")) { mixer.setOutputMuted(!mixer.isOutputMuted) }
                        slider(volume, 0...1, L("sound.output", "Output")) { mixer.setOutputVolume($0) }
                        value(volume)
                    }
                } else {
                    Text(L("sound.fixed", "The volume of this device is set on the device itself.")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                devicePicker("bell.fill", L("sound.alerts", "Alerts"), mixer.outputs, mixer.alerts) { mixer.select(alerts: $0) }
                Divider()
                devicePicker("mic.fill", L("sound.input", "Microphone"), mixer.inputs, mixer.input) { mixer.select(input: $0) }
                if let volume = mixer.inputVolume {
                    HStack(spacing: 8) {
                        Image(systemName: "mic").frame(width: 20).foregroundStyle(.secondary)
                        slider(volume, 0...1, L("sound.input", "Microphone")) { mixer.setInputVolume($0) }
                        value(volume)
                    }
                }
            }
            if mixer.canMixApps { apps }
        }
        .onAppear { mixer.refresh() }
    }

    private var apps: some View {
        Card(title: L("sound.apps", "Apps")) {
            if mixer.needsPermission {
                NoticeRow(text: L("sound.permission", "To change the volume of single apps, macOS wants you to allow GridDesk under System Audio Recording. Nothing is recorded."),
                          button: L("sound.permission.open", "Open System Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") { NSWorkspace.shared.open(url) }
                }
            }
            if let problem = mixer.problem { NoticeRow(text: problem) }
            if mixer.apps.isEmpty { Text(L("sound.noApps", "No app is using sound")).font(.system(size: 12)).foregroundStyle(.secondary) }
            let list = VStack(spacing: 12) { ForEach(mixer.apps) { row($0) } }
            if mixer.apps.count > 5 { ScrollView { list.padding(.trailing, 10) }.frame(height: 262) } else { list }
        }
    }

    private func row(_ app: AudioMixer.App) -> some View {
        let choice = mixer.choice(for: app)
        return HStack(spacing: 9) {
            Image(nsImage: app.icon).resizable().frame(width: 28, height: 28)
                .overlay(alignment: .bottomTrailing) { if app.isPlaying { Circle().fill(.green).stroke(.background, lineWidth: 1.5).frame(width: 9, height: 9) } }
            VStack(spacing: 2) {
                HStack {
                    Text(app.name).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 4)
                    Menu(mixer.outputs.first { $0.uid == choice.device }?.name ?? L("sound.default", "Default")) {
                        Button(L("sound.default", "Default")) { mixer.change(app) { $0.device = nil } }
                        Divider()
                        ForEach(mixer.outputs) { device in Button(device.name) { mixer.change(app) { $0.device = device.uid } } }
                    }
                    .menuStyle(.borderlessButton).font(.system(size: 11)).fixedSize().frame(maxWidth: 130, alignment: .trailing)
                    .accessibilityLabel(String(format: L("sound.deviceFor", "Output for %@"), app.name))
                }
                HStack(spacing: 8) {
                    muteButton(choice.isMuted, app.name) { mixer.change(app) { $0.isMuted.toggle() } }
                    slider(choice.volume, 0...AudioMixer.loudest, app.name) { v in mixer.change(app) { $0.volume = v; $0.isMuted = false } }
                    value(choice.volume)
                }
            }
        }
    }

    private func devicePicker(_ symbol: String, _ title: String, _ devices: [AudioMixer.Device], _ selected: AudioObjectID, _ select: @escaping (AudioObjectID) -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(.secondary)
            Text(title)
            Spacer(minLength: 8)
            Picker("", selection: Binding(get: { selected }, set: select)) { ForEach(devices) { Text($0.name).tag($0.id) } }
                .labelsHidden().frame(maxWidth: 190).accessibilityLabel(title)
        }
    }

    private func slider(_ current: Double, _ range: ClosedRange<Double>, _ title: String, _ set: @escaping (Double) -> Void) -> some View {
        Slider(value: Binding(get: { current }, set: set), in: range).controlSize(.small).accessibilityLabel(title)
    }

    private func value(_ volume: Double) -> some View {
        Text(volume.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
    }

    private func muteButton(_ isMuted: Bool, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.fill").frame(width: 20).foregroundStyle(isMuted ? .red : .secondary) }
            .buttonStyle(.plain)
            .accessibilityLabel(String(format: isMuted ? L("sound.unmute", "Unmute %@") : L("sound.mute", "Mute %@"), title))
    }
}
