import AppKit
import SwiftUI

enum PanelTab: String, CaseIterable, Identifiable {
    case desktop, awake, system, network, sound, security
    var id: String { rawValue }

    var title: String {
        switch self {
        case .desktop: return L("panel.desktop", "Desktop")
        case .awake: return L("panel.awakeTab", "Awake")
        case .system: return L("panel.system", "System")
        case .network: return L("panel.network", "Network")
        case .sound: return L("panel.sound", "Sound")
        case .security: return L("panel.security", "Security")
        }
    }

    var symbol: String {
        switch self {
        case .desktop: return "square.grid.3x3.fill"
        case .awake: return "moon.zzz.fill"
        case .system: return "cpu"
        case .network: return "network"
        case .sound: return "speaker.wave.2.fill"
        case .security: return "lock.shield.fill"
        }
    }
}

struct PanelView: View {
    let actions: GridDeskActions?
    let close: () -> Void
    @AppStorage("panelTab") private var tab = PanelTab.desktop

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 2) { ForEach(PanelTab.allCases) { tabButton($0) } }
            Group {
                switch tab {
                case .desktop: DesktopSection(actions: actions, close: close)
                case .awake: AwakeSection()
                case .system: SystemSection()
                case .network: NetworkSection()
                case .sound: SoundSection()
                case .security: SecuritySection()
                }
            }
            HStack {
                Text("GridDesk \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
                Spacer()
                Button(L("menu.quit", "Quit GridDesk")) { close(); actions?.quitRestoringFinder() }.controlSize(.small)
            }
            .padding(.horizontal, 2)
        }
        .font(.system(size: 13))
        .padding(12)
        .frame(width: 356)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tabButton(_ item: PanelTab) -> some View {
        Button { tab = item } label: {
            VStack(spacing: 3) {
                Image(systemName: item.symbol).font(.system(size: 15)).frame(height: 18)
                Text(item.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(tab == item ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .background(tab == item ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == item ? .isSelected : [])
    }
}

/// Shows the panel under the menu bar icon.
@MainActor
final class PanelController {
    private let popover = NSPopover()
    private weak var actions: GridDeskActions?

    init(actions: GridDeskActions) {
        self.actions = actions
        popover.behavior = .transient
        popover.animates = false
    }

    func toggle(under button: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil) } else { show(under: button) }
    }

    private func show(under button: NSStatusBarButton) {
        // Made new each time: what isn't on screen measures nothing and holds no memory.
        let host = NSHostingController(rootView: PanelView(actions: actions, close: { [weak self] in self?.popover.performClose(nil) }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }
}
