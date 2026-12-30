import AppKit

/// The menu-bar icon: a click opens the panel, a right-click the menu. The menu is rebuilt every time it opens so
/// checkmarks reflect `Settings`.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private weak var actions: GridDeskActions?
    private let panel: PanelController
    private var busyText: String?
    private var speedText: String?

    private static let iconSizes: [(key: String, title: String, value: CGFloat)] = [
        ("menu.iconSize.small", "Small", 48),
        ("menu.iconSize.medium", "Medium", 64),
        ("menu.iconSize.large", "Large", 80),
        ("menu.iconSize.extraLarge", "Extra Large", 96),
    ]

    private static let spacings: [(key: String, title: String, value: CGFloat)] = [
        ("menu.spacing.narrow", "Narrow", 84),
        ("menu.spacing.normal", "Normal", 100),
        ("menu.spacing.wide", "Wide", 120),
        ("menu.spacing.extraWide", "Extra Wide", 140),
    ]

    init(actions: GridDeskActions) {
        self.actions = actions
        panel = PanelController(actions: actions)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "GridDesk")
            image?.isTemplate = true
            button.image = image
            button.setAccessibilityLabel("GridDesk")
            button.toolTip = "GridDesk"
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        menu.autoenablesItems = false
        menu.delegate = self
        rebuildMenu()
        NetworkMonitor.shared.onMenuBarText = { [weak self] text in
            self?.speedText = text
            self?.updateTitle()
        }
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return panel.toggle(under: button) }
        // The menu may only be attached while it is open, or every click would open it.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    /// Shows `text` next to the icon while files are being copied; nil hides it.
    func setBusy(_ text: String?) {
        busyText = text
        updateTitle()
    }

    /// A running job is more important than the network speed.
    private func updateTitle() {
        let text = busyText ?? speedText
        // Digits of equal width, or the menu bar would jitter while the percentage counts up.
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        statusItem.button?.title = text.map { " " + $0 } ?? ""
        statusItem.button?.imagePosition = text == nil ? .imageOnly : .imageLeading
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        rebuildMenu()
    }

    // MARK: - Building

    private func rebuildMenu() {
        let settings = Settings.shared
        menu.removeAllItems()

        // Arrange By
        let arrangeMenu = NSMenu()
        for key in SortKey.allCases {
            let item = makeItem(key.title, #selector(arrangeBy(_:)), checked: settings.sortKey == key)
            item.representedObject = key.rawValue
            arrangeMenu.addItem(item)
        }
        menu.addItem(submenuItem(L("menu.arrangeBy", "Arrange By"), arrangeMenu))

        menu.addItem(makeItem(L("menu.autoArrange", "Auto Arrange"), #selector(toggleAutoArrange(_:)), checked: settings.autoArrange))
        menu.addItem(makeItem(L("menu.cleanUp", "Clean Up"), #selector(cleanUp(_:))))

        menu.addItem(.separator())

        // Icon Size
        let iconMenu = NSMenu()
        for entry in Self.iconSizes {
            let item = makeItem(L(entry.key, entry.title), #selector(setIconSize(_:)), checked: settings.iconSize == entry.value)
            item.representedObject = entry.value
            iconMenu.addItem(item)
        }
        menu.addItem(submenuItem(L("menu.iconSize", "Icon Size"), iconMenu))

        // Spacing
        let spacingMenu = NSMenu()
        for entry in Self.spacings {
            let item = makeItem(L(entry.key, entry.title), #selector(setSpacing(_:)), checked: settings.cellWidth == entry.value)
            item.representedObject = entry.value
            spacingMenu.addItem(item)
        }
        menu.addItem(submenuItem(L("menu.spacing", "Spacing"), spacingMenu))

        // Label Lines
        let linesMenu = NSMenu()
        for lines in 1...5 {
            let item = makeItem(String(lines), #selector(setLabelLines(_:)), checked: settings.labelLines == lines)
            item.representedObject = lines
            linesMenu.addItem(item)
        }
        menu.addItem(submenuItem(L("menu.labelLines", "Label Lines"), linesMenu))

        // Text Size
        let textMenu = NSMenu()
        let pointsFormat = L("menu.textSize.points", "%d pt")
        for size in 10...16 {
            let item = makeItem(String(format: pointsFormat, size), #selector(setTextSize(_:)), checked: settings.textSize == CGFloat(size))
            item.representedObject = size
            textMenu.addItem(item)
        }
        menu.addItem(submenuItem(L("menu.textSize", "Text Size"), textMenu))

        menu.addItem(makeItem(L("menu.showItemInfo", "Show Item Info"), #selector(toggleShowItemInfo(_:)), checked: settings.showItemInfo))

        menu.addItem(.separator())

        menu.addItem(makeItem(L("menu.openDesktopFolder", "Open Desktop Folder"), #selector(openDesktopFolder(_:))))
        menu.addItem(makeItem(L("menu.launchAtLogin", "Launch at Login"), #selector(toggleLaunchAtLogin(_:)), checked: LoginItem.isEnabled))
        menu.addItem(makeItem(L("menu.resetSettings", "Reset Settings"), #selector(resetSettings(_:))))

        menu.addItem(.separator())

        menu.addItem(makeItem(L("menu.about", "About GridDesk"), #selector(showAbout(_:))))
        menu.addItem(makeItem(L("menu.quit", "Quit GridDesk"), #selector(quit(_:)), keyEquivalent: "q"))
    }

    private func makeItem(_ title: String, _ action: Selector, checked: Bool = false, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.isEnabled = true
        item.state = checked ? .on : .off
        return item
    }

    private func submenuItem(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        submenu.title = title
        submenu.autoenablesItems = false
        item.submenu = submenu
        return item
    }

    // MARK: - Actions

    @objc private func arrangeBy(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let key = SortKey(rawValue: raw) else { return }
        actions?.arrange(by: key)
    }

    @objc private func toggleAutoArrange(_ sender: NSMenuItem) {
        actions?.toggleAutoArrange()
    }

    @objc private func cleanUp(_ sender: NSMenuItem) {
        actions?.cleanUp()
    }

    @objc private func setIconSize(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? CGFloat else { return }
        Settings.shared.iconSize = value
    }

    @objc private func setSpacing(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? CGFloat else { return }
        Settings.shared.cellWidth = value
    }

    @objc private func setLabelLines(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Int else { return }
        Settings.shared.labelLines = value
    }

    @objc private func setTextSize(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Int else { return }
        Settings.shared.textSize = CGFloat(value)
    }

    @objc private func toggleShowItemInfo(_ sender: NSMenuItem) {
        Settings.shared.showItemInfo.toggle()
    }

    @objc private func openDesktopFolder(_ sender: NSMenuItem) {
        actions?.revealDesktopFolder()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        LoginItem.setEnabled(!LoginItem.isEnabled)
    }

    @objc private func resetSettings(_ sender: NSMenuItem) {
        Settings.shared.resetToDefaults()
    }

    @objc private func showAbout(_ sender: NSMenuItem) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func quit(_ sender: NSMenuItem) {
        actions?.quitRestoringFinder()
    }
}
