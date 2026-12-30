import AppKit
import GridDeskCore
import Quartz

/// The desktop surface: lays out ItemViews on the grid and handles selection, dragging, dropping,
/// keyboard, context menus, inline rename and Quick Look. File operations are delegated to AppController.
final class DesktopView: NSView {
    weak var controller: AppController?

    private(set) var grid = GridMetrics(cellWidth: 100, cellHeight: 130, origin: .zero, columns: 1, rows: 1)
    private(set) var layout: [String: Cell] = [:]
    private(set) var items: [String: DesktopItem] = [:]
    private var itemViews: [String: ItemView] = [:]
    private var imageKeys: [String: String] = [:]

    private(set) var selection = Set<String>() { didSet { syncSelection() } }
    /// Names to select as soon as they appear (after a rename, paste or drop).
    private var arrivals = Set<String>()
    /// The part of the selection that was made that way.
    private var autoSelected = Set<String>()
    private var focusName: String?

    // Mouse tracking
    private var mouseDownName: String?
    private var mouseDownPoint: NSPoint = .zero
    private var mouseDownEvent: NSEvent?
    private var collapseSelectionOnMouseUp = false
    private var rubberStart: NSPoint?
    private var rubberRect: NSRect? { didSet { needsDisplay = true } }
    private var rubberBase = Set<String>()

    // Dragging
    private var dragNames: [String] = []
    private var dragAnchor: Cell?
    private var dragGrabOffset: NSPoint = .zero
    private var dropCells: [Cell] = [] { didSet { if dropCells != oldValue { needsDisplay = true } } }
    private var incoming: Incoming?
    private var dropFolderName: String? {
        didSet {
            if let old = oldValue { itemViews[old]?.isDropTarget = false }
            if let new = dropFolderName { itemViews[new]?.isDropTarget = true }
        }
    }

    // Rename
    private var renameField: NSTextField?
    private var renameName: String?
    private var renameCancelled = false

    // Type-to-select
    private var typeBuffer = ""
    private var typeBufferTime = Date.distantPast

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Content

    func update(items list: [DesktopItem], layout: [String: Cell], grid: GridMetrics) {
        let gridChanged = grid != self.grid
        self.grid = grid
        self.layout = layout
        var byName: [String: DesktopItem] = [:]
        for item in list { byName[item.name] = item }
        items = byName

        for (name, view) in itemViews where byName[name] == nil {
            if name == renameName { endRename(commit: false) }
            view.removeFromSuperview()
            IconProvider.shared.invalidate(url: view.item.url)
            ItemInfoProvider.shared.invalidate(url: view.item.url)
            itemViews[name] = nil
            imageKeys[name] = nil
        }
        let iconSize = Settings.shared.iconSize
        for item in list {
            let name = item.name
            let view: ItemView
            if let existing = itemViews[name] {
                view = existing
                view.update(item: item)
            } else {
                view = ItemView(item: item, image: NSWorkspace.shared.icon(forFile: item.url.path))
                itemViews[name] = view
                addSubview(view)
            }
            let imageKey = "\(item.modificationDate.timeIntervalSince1970)|\(item.size)|\(iconSize)"
            if imageKeys[name] != imageKey {
                imageKeys[name] = imageKey
                view.image = IconProvider.shared.image(for: item, pointSize: iconSize) { [weak view] img in
                    view?.image = img
                }
                view.info = ItemInfoProvider.shared.info(for: item) { [weak view] info in
                    view?.info = info
                }
            }
            if let cell = layout[name] {
                view.frame = grid.frame(for: cell).integral
            }
            if gridChanged { view.needsDisplay = true }
        }
        let appeared = arrivals.filter { byName[$0] != nil }
        if !appeared.isEmpty {
            // Files of one batch arrive one by one; keep the earlier ones selected.
            let earlier = selection == autoSelected ? selection.filter { byName[$0] != nil } : []
            selection = appeared.union(earlier)
            autoSelected = selection
            focusName = appeared.first
            arrivals.subtract(appeared)
        } else {
            selection = selection.filter { byName[$0] != nil }
        }
        if let r = renameName, let v = itemViews[r] { positionRenameField(over: v) }
    }

    /// Selects these files as soon as they show up (after a copy, rename or undo) — unless the user clicks or
    /// types before that, so the selection never changes under their hands.
    func selectWhenAppearing(names: Set<String>) {
        arrivals = names.filter { items[$0] == nil }
        autoSelected = []
        let present = names.subtracting(arrivals)
        if !present.isEmpty {
            selection = present
            autoSelected = present
            focusName = present.first
        }
    }

    func refreshAllItemViews() {
        imageKeys.removeAll()
        for v in itemViews.values { v.needsDisplay = true }
    }

    private func syncSelection() {
        for (name, v) in itemViews { v.isSelected = selection.contains(name) }
    }

    func select(names: [String]) {
        selection = Set(names.filter { items[$0] != nil })
        focusName = names.last
    }

    private var selectedItems: [DesktopItem] {
        orderedNames(selection).compactMap { items[$0] }
    }

    /// Names in column-major grid order.
    private func orderedNames(_ names: Set<String>) -> [String] {
        names.sorted { a, b in
            guard let ca = layout[a], let cb = layout[b] else { return a < b }
            return Cell.columnMajorLess(ca, cb)
        }
    }

    private func name(at point: NSPoint) -> String? {
        for (name, v) in itemViews where v.frame.contains(point) {
            if v.hitTest(localPoint: convert(point, to: v)) { return name }
        }
        return nil
    }

    private func name(at cell: Cell) -> String? {
        layout.first(where: { $0.value == cell })?.key
    }

    // MARK: - Drawing (rubber band, drop preview)

    override func draw(_ dirtyRect: NSRect) {
        for cell in dropCells {
            let r = grid.frame(for: cell).insetBy(dx: 6, dy: 4)
            let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
            NSColor.white.withAlphaComponent(0.12).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.55).setStroke()
            path.lineWidth = 1.5
            path.setLineDash([5, 4], count: 2, phase: 0)
            path.stroke()
        }
        if let r = rubberRect {
            let path = NSBezierPath(rect: r.integral.insetBy(dx: 0.5, dy: 0.5))
            NSColor.white.withAlphaComponent(0.15).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.7).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        activateDesktop()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        if renameField != nil { endRename(commit: true) }
        arrivals = []
        contextCell = nil

        let p = convert(event.locationInWindow, from: nil)
        let flags = event.modifierFlags
        mouseDownPoint = p
        mouseDownEvent = event
        collapseSelectionOnMouseUp = false

        if let hit = name(at: p) {
            if flags.contains(.command) {
                if selection.contains(hit) { selection.remove(hit) } else { selection.insert(hit) }
            } else if flags.contains(.shift), let anchor = focusName, let a = layout[anchor], let b = layout[hit] {
                selection = selection.union(rangeSelection(from: a, to: b))
            } else if !selection.contains(hit) {
                selection = [hit]
            } else if selection.count > 1 {
                collapseSelectionOnMouseUp = true
            }
            focusName = hit
            if event.clickCount == 2, !flags.contains(.command), !flags.contains(.shift) {
                openSelection(nil)
                mouseDownName = nil
                return
            }
            mouseDownName = selection.contains(hit) ? hit : nil
        } else {
            mouseDownName = nil
            if !flags.contains(.command) && !flags.contains(.shift) { selection = [] }
            rubberStart = p
            rubberBase = selection
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let grabbed = mouseDownName {
            if hypot(p.x - mouseDownPoint.x, p.y - mouseDownPoint.y) > 4, let down = mouseDownEvent {
                collapseSelectionOnMouseUp = false
                startDrag(grabbed: grabbed, event: down)
                mouseDownName = nil
            }
            return
        }
        guard let start = rubberStart else { return }
        let rect = NSRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
        rubberRect = rect
        var sel = rubberBase
        for (name, v) in itemViews {
            let icon = v.convert(v.iconRect, to: self)
            let label = v.convert(v.labelTextRect, to: self)
            if rect.intersects(icon) || rect.intersects(label) { sel.insert(name) }
        }
        selection = sel
    }

    override func mouseUp(with event: NSEvent) {
        if collapseSelectionOnMouseUp, let n = mouseDownName { selection = [n] }
        collapseSelectionOnMouseUp = false
        mouseDownName = nil
        rubberStart = nil
        rubberRect = nil
    }

    private func rangeSelection(from a: Cell, to b: Cell) -> Set<String> {
        let lo = Cell.columnMajorLess(a, b) ? a : b
        let hi = Cell.columnMajorLess(a, b) ? b : a
        return Set(layout.compactMap { name, c in
            (!Cell.columnMajorLess(c, lo) && !Cell.columnMajorLess(hi, c)) ? name : nil
        })
    }

    /// Clicking the desktop makes GridDesk the active app (like clicking Finder's desktop), so
    /// ⌘-shortcuts and the menu bar go to the desktop.
    func activateDesktop() {
        if !NSApp.isActive {
            if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        }
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Context menus

    private var contextCell: Cell?

    override func menu(for event: NSEvent) -> NSMenu? {
        if renameField != nil { endRename(commit: true) }
        activateDesktop()
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if let hit = name(at: p) {
            if !selection.contains(hit) { selection = [hit] }
            focusName = hit
            return itemMenu()
        }
        selection = []
        contextCell = grid.cell(at: p)
        return backgroundMenu()
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = mods
        item.target = self
        return item
    }

    #if DEBUG
    /// Selects a file and returns its menu and where a right-click on it would open the menu.
    func demoMenu(for name: String) -> (NSMenu, NSPoint)? {
        guard let cell = layout[name] else { return nil }
        select(names: [name])
        let frame = grid.frame(for: cell)
        return (itemMenu(), NSPoint(x: frame.midX + 10, y: frame.minY + 40))
    }
    #endif

    private func itemMenu() -> NSMenu {
        // Same order as Finder's context menu.
        let menu = NSMenu()
        menu.addItem(menuItem(L("ctx.open", "Open"), #selector(openSelection(_:)), "o"))
        if let first = selectedItems.first, selection.count == 1, !first.isFolder {
            let openWith = NSMenuItem(title: L("ctx.openWith", "Open With"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            let apps = NSWorkspace.shared.urlsForApplications(toOpen: first.url)
            let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: first.url)
            for app in apps.prefix(12) {
                var title = FileManager.default.displayName(atPath: app.path)
                if app == defaultApp { title += " " + L("ctx.default", "(default)") }
                let mi = NSMenuItem(title: title, action: #selector(openWithApp(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = app
                let icon = NSWorkspace.shared.icon(forFile: app.path)
                icon.size = NSSize(width: 16, height: 16)
                mi.image = icon
                sub.addItem(mi)
            }
            openWith.submenu = sub
            if !apps.isEmpty { menu.addItem(openWith) }
        }
        menu.addItem(.separator())
        menu.addItem(menuItem(L("ctx.trash", "Move to Trash"), #selector(trashSelection(_:)), "\u{8}"))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("ctx.getInfo", "Get Info"), #selector(getInfo(_:)), "i"))
        if selection.count == 1 {
            menu.addItem(menuItem(L("ctx.rename", "Rename"), #selector(renameSelection(_:))))
        }
        if let formats = ConvertMenu.make(for: selectedItems.map(\.url), { [weak self] target in
            guard let self else { return }
            controller?.convert(selectedItems.map(\.url), to: target)
        }) {
            let convert = NSMenuItem(title: L("ctx.convert", "Convert To"), action: nil, keyEquivalent: "")
            convert.submenu = formats
            menu.addItem(convert)
        }
        menu.addItem(menuItem(L("ctx.compress", "Compress"), #selector(compressSelection(_:))))
        menu.addItem(menuItem(L("ctx.duplicate", "Duplicate"), #selector(duplicateSelection(_:)), "d"))
        menu.addItem(menuItem(L("ctx.makeAlias", "Make Alias"), #selector(makeAliasOfSelection(_:)), "l", [.command, .control]))
        menu.addItem(menuItem(L("ctx.quickLook", "Quick Look"), #selector(quickLook(_:)), " ", []))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("ctx.copy", "Copy"), #selector(copy(_:)), "c"))
        menu.addItem(menuItem(L("ctx.share", "Share…"), #selector(shareSelection(_:))))
        menu.addItem(.separator())
        let current = Set(selectedItems.map(\.labelNumber))
        let tags = NSMenuItem()
        tags.view = TagRowView(selected: current.count == 1 ? current.first! : 0) { [weak self, weak menu] label in
            menu?.cancelTracking()
            self?.setLabel(label)
        }
        menu.addItem(tags)
        menu.addItem(.separator())
        menu.addItem(menuItem(L("ctx.showInFinder", "Show in Finder"), #selector(showInFinder(_:))))
        menu.addItem(menuItem(L("ctx.copyPath", "Copy Path"), #selector(copyPath(_:))))
        return menu
    }

    private func backgroundMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem(L("ctx.newFolder", "New Folder"), #selector(newFolder(_:)), "n", [.command, .shift]))
        let paste = menuItem(L("ctx.paste", "Paste"), #selector(paste(_:)), "v")
        paste.isEnabled = pasteboardHasFiles
        menu.addItem(paste)
        // Hold ⌥ to move the copied files here instead, like Finder.
        let move = menuItem(L("ctx.pasteMove", "Move Items Here"), #selector(pasteMoving(_:)), "v", [.command, .option])
        move.isAlternate = true
        menu.addItem(move)
        if controller?.undoTitle != nil {
            menu.addItem(.separator())
            menu.addItem(menuItem("", #selector(undo(_:)), "z")) // titled in validateMenuItem
        }
        menu.addItem(.separator())
        let sortBy = NSMenuItem(title: L("ctx.sortBy", "Sort By"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for key in SortKey.allCases {
            let mi = NSMenuItem(title: key.title, action: #selector(sortBy(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = key.rawValue
            mi.state = Settings.shared.sortKey == key ? .on : .off
            sub.addItem(mi)
        }
        sortBy.submenu = sub
        menu.addItem(sortBy)
        let auto = menuItem(L("ctx.autoArrange", "Auto Arrange"), #selector(toggleAutoArrange(_:)))
        auto.state = Settings.shared.autoArrange ? .on : .off
        menu.addItem(auto)
        menu.addItem(menuItem(L("ctx.cleanUp", "Clean Up"), #selector(cleanUp(_:))))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("ctx.wallpaper", "Change Desktop Background…"), #selector(changeWallpaper(_:))))
        menu.addItem(menuItem(L("ctx.openDesktopFolder", "Open Desktop Folder"), #selector(openDesktopFolder(_:))))
        return menu
    }

    private var pasteboardHasFiles: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    // MARK: - Actions (also reached from the main menu via the responder chain)

    @objc func openSelection(_ sender: Any?) {
        controller?.open(selectedItems.map(\.url))
    }

    @objc func openWithApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? URL else { return }
        controller?.open(selectedItems.map(\.url), withApplication: app)
    }

    @objc func getInfo(_ sender: Any?) {
        controller?.showInfo(selectedItems.map(\.url))
    }

    @objc func compressSelection(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        controller?.compress(selectedItems.map(\.url))
    }

    @objc func duplicateSelection(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        controller?.duplicate(selectedItems.map(\.url))
    }

    @objc func makeAliasOfSelection(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        controller?.makeAlias(selectedItems.map(\.url))
    }

    @objc func shareSelection(_ sender: Any?) {
        let list = selectedItems
        guard let first = list.first, let view = itemViews[first.name] else { return }
        let picker = NSSharingServicePicker(items: list.map(\.url))
        picker.show(relativeTo: view.iconRect, of: view, preferredEdge: .maxY)
    }

    func setLabel(_ label: Int) {
        let list = selectedItems
        guard !list.isEmpty else { return }
        // Choosing the colour every selected item already has removes it, like Finder.
        let newLabel = list.allSatisfy { $0.labelNumber == label } ? 0 : label
        controller?.setLabel(newLabel, for: list.map(\.url))
    }

    @objc func renameSelection(_ sender: Any?) {
        guard selection.count == 1, let name = selection.first else { NSSound.beep(); return }
        beginRename(name: name)
    }

    @objc func copy(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        controller?.copyToPasteboard(selectedItems.map(\.url))
    }

    @objc func paste(_ sender: Any?) {
        let cell = contextCell
        contextCell = nil
        controller?.pasteFiles(at: cell)
    }

    @objc func pasteMoving(_ sender: Any?) {
        let cell = contextCell
        contextCell = nil
        controller?.pasteFiles(at: cell, move: true)
    }

    @objc func undo(_ sender: Any?) {
        // While a name is being edited, undo the typing.
        if let editor = renameField?.currentEditor() { editor.undoManager?.undo() } else { controller?.undo() }
    }

    @objc func redo(_ sender: Any?) {
        if let editor = renameField?.currentEditor() { editor.undoManager?.redo() } else { controller?.redo() }
    }

    @objc override func selectAll(_ sender: Any?) {
        selection = Set(items.keys)
    }

    @objc func trashSelection(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        controller?.trash(selectedItems.map(\.url))
    }

    @objc func showInFinder(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting(selectedItems.map(\.url))
    }

    @objc func copyPath(_ sender: Any?) {
        let paths = selectedItems.map(\.url.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths, forType: .string)
    }

    @objc func newFolder(_ sender: Any?) {
        let cell = contextCell
        contextCell = nil
        controller?.newFolder(at: cell)
    }

    @objc func sortBy(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let key = SortKey(rawValue: raw) else { return }
        controller?.arrange(by: key)
    }

    @objc func toggleAutoArrange(_ sender: Any?) { controller?.toggleAutoArrange() }

    @objc func cleanUp(_ sender: Any?) { controller?.cleanUp() }

    @objc func changeWallpaper(_ sender: Any?) { controller?.openWallpaperSettings() }

    @objc func openDesktopFolder(_ sender: Any?) { controller?.revealDesktopFolder() }

    @objc func quickLook(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        let panel = QLPreviewPanel.shared()!
        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible {
            panel.orderOut(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            panel.reloadData()
        }
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(openSelection(_:)), #selector(copy(_:)), #selector(trashSelection(_:)),
             #selector(getInfo(_:)), #selector(compressSelection(_:)), #selector(duplicateSelection(_:)),
             #selector(makeAliasOfSelection(_:)), #selector(shareSelection(_:)),
             #selector(showInFinder(_:)), #selector(quickLook(_:)), #selector(copyPath(_:)):
            return !selection.isEmpty
        case #selector(renameSelection(_:)):
            return selection.count == 1
        case #selector(paste(_:)), #selector(pasteMoving(_:)):
            return pasteboardHasFiles
        case #selector(undo(_:)):
            return validate(menuItem, title: controller?.undoTitle, plain: L("menu.undo", "Undo"), format: L("menu.undoAction", "Undo %@"))
        case #selector(redo(_:)):
            return validate(menuItem, title: controller?.redoTitle, plain: L("menu.redo", "Redo"), format: L("menu.redoAction", "Redo %@"))
        case #selector(toggleAutoArrange(_:)):
            menuItem.state = Settings.shared.autoArrange ? .on : .off
            return true
        default:
            return true
        }
    }

    private func validate(_ item: NSMenuItem, title: String?, plain: String, format: String) -> Bool {
        if renameField != nil { item.title = plain; return true }
        item.title = title.map { String(format: format, $0) } ?? plain
        return title != nil
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        arrivals = []
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        switch event.keyCode {
        case 36, 76: // Return / Enter
            if cmd { openSelection(nil) } else { renameSelection(nil) }
        case 120: // F2, like Windows
            renameSelection(nil)
        case 49: // Space
            quickLook(nil)
        case 53: // Esc
            selection = []
        case 51, 117: // Delete / Forward delete
            if cmd { trashSelection(nil) } else { NSSound.beep() }
        case 123: moveFocus(dc: -1, dr: 0, extend: flags.contains(.shift))
        case 124: moveFocus(dc: 1, dr: 0, extend: flags.contains(.shift))
        case 125:
            if cmd { openSelection(nil) } else { moveFocus(dc: 0, dr: 1, extend: flags.contains(.shift)) }
        case 126: moveFocus(dc: 0, dr: -1, extend: flags.contains(.shift))
        default:
            if cmd {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "a": selectAll(nil)
                case "c": copy(nil)
                case "v": if flags.contains(.option) { pasteMoving(nil) } else { paste(nil) }
                case "z": if flags.contains(.shift) { redo(nil) } else { undo(nil) }
                case "o": openSelection(nil)
                case "i": getInfo(nil)
                case "d": duplicateSelection(nil)
                case "n" where flags.contains(.shift): newFolder(nil)
                default: super.keyDown(with: event)
                }
            } else if let chars = event.characters, !chars.isEmpty,
                      chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                typeSelect(chars)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    private func typeSelect(_ chars: String) {
        if Date().timeIntervalSince(typeBufferTime) > 1 { typeBuffer = "" }
        typeBufferTime = Date()
        typeBuffer += chars
        let sorted = items.values.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        if let match = sorted.first(where: { $0.displayName.range(of: typeBuffer, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil }) {
            selection = [match.name]
            focusName = match.name
        }
    }

    /// Arrow-key navigation: jump to the nearest item in that direction.
    private func moveFocus(dc: Int, dr: Int, extend: Bool) {
        guard !items.isEmpty else { return }
        guard let current = focusName.flatMap({ layout[$0] }) else {
            let first = orderedNames(Set(items.keys)).first!
            selection = [first]
            focusName = first
            return
        }
        var best: (name: String, score: Int)?
        for (name, c) in layout where name != focusName {
            let ddc = c.col - current.col, ddr = c.row - current.row
            let along = dc != 0 ? ddc * dc : ddr * dr
            let across = dc != 0 ? abs(ddr) : abs(ddc)
            guard along > 0 else { continue }
            let score = along * 10 + across * 25
            if best == nil || score < best!.score { best = (name, score) }
        }
        guard let target = best?.name else { NSSound.beep(); return }
        if extend { selection.insert(target) } else { selection = [target] }
        focusName = target
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().reloadData()
        }
    }

    // MARK: - Inline rename

    func beginRename(name: String) {
        guard let view = itemViews[name], let item = items[name] else { return }
        endRename(commit: true)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        selection = [name]
        focusName = name
        renameName = name
        renameCancelled = false
        view.isRenaming = true

        let shown = FileOps.shownName(item.name)
        let field = NSTextField(string: shown)
        field.font = Settings.shared.labelFont
        field.alignment = .center
        field.isBordered = true
        field.isBezeled = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.textColor = .textColor
        field.focusRingType = .none
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byCharWrapping
        field.delegate = self
        field.wantsLayer = true
        field.layer?.cornerRadius = 3
        addSubview(field)
        renameField = field
        positionRenameField(over: view)
        window?.makeFirstResponder(field)
        if let editor = field.currentEditor() {
            let base = FileOps.splitName(shown, isFolder: item.isFolder).base
            editor.selectedRange = NSRange(location: 0, length: (base as NSString).length)
        }
    }

    private func positionRenameField(over view: ItemView) {
        guard let field = renameField else { return }
        let box = view.convert(view.labelBox, to: self)
        let width = max(box.width + 16, 120)
        let height = max(Settings.shared.labelLineHeight * 3 + 6, field.intrinsicContentSize.height)
        field.frame = NSRect(x: box.midX - width / 2, y: box.minY - 2, width: width, height: height).integral
    }

    func endRename(commit: Bool) {
        guard let field = renameField, let name = renameName else { return }
        let newName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        renameField = nil
        renameName = nil
        field.delegate = nil
        field.removeFromSuperview()
        itemViews[name]?.isRenaming = false
        window?.makeFirstResponder(self)
        if commit, !renameCancelled, !newName.isEmpty, newName != FileOps.shownName(name), let item = items[name] {
            controller?.rename(item, to: newName)
        }
    }

    // MARK: - Dragging (source)

    private func startDrag(grabbed: String, event: NSEvent) {
        let names = orderedNames(selection)
        guard !names.isEmpty, let grabbedView = itemViews[grabbed] else { return }
        dragNames = names
        dragAnchor = layout[grabbed]
        dragGrabOffset = NSPoint(x: mouseDownPoint.x - grabbedView.frame.minX, y: mouseDownPoint.y - grabbedView.frame.minY)

        var draggingItems: [NSDraggingItem] = []
        for name in names {
            guard let item = items[name], let v = itemViews[name] else { continue }
            let di = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            di.setDraggingFrame(v.frame, contents: v.snapshot())
            draggingItems.append(di)
        }
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
        for name in names { itemViews[name]?.isGhosted = true }
    }

    private func clearDragState() {
        for name in dragNames { itemViews[name]?.isGhosted = false }
        dragNames = []
        dragAnchor = nil
        dropCells = []
        dropFolderName = nil
    }

    // MARK: - Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

// MARK: - NSDraggingSource

extension DesktopView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic, .delete] : [.move, .copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let urls = dragNames.compactMap { items[$0]?.url }
        clearDragState()
        if operation == .delete { controller?.trash(urls) }
    }
}

// MARK: - NSDraggingDestination

extension DesktopView {
    private func isInternal(_ info: NSDraggingInfo) -> Bool {
        (info.draggingSource as? DesktopView) === self && !dragNames.isEmpty
    }

    /// What an incoming drag carries. Read once per drag: `draggingUpdated` runs for every mouse move.
    private struct Incoming {
        let sequence: Int
        let urls: [URL]
        /// Files the other app will only create once they are dropped (browser pictures, Photos, mail).
        let promises: [NSFilePromiseReceiver]
        var sameVolume: [String: Bool] = [:]
        var count: Int { urls.isEmpty ? promises.count : urls.count }
    }

    private func incomingDrag(_ info: NSDraggingInfo) -> Incoming {
        if let known = incoming, known.sequence == info.draggingSequenceNumber { return known }
        let pasteboard = info.draggingPasteboard
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let promises = urls.isEmpty ? pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? [] : []
        let fresh = Incoming(sequence: info.draggingSequenceNumber, urls: urls, promises: promises)
        incoming = fresh
        return fresh
    }

    private func onSameVolume(_ info: NSDraggingInfo, as destination: URL) -> Bool {
        var drag = incomingDrag(info)
        if let known = drag.sameVolume[destination.path] { return known }
        let same = drag.urls.allSatisfy { FileOps.sameVolume($0, destination) }
        drag.sameVolume[destination.path] = same
        incoming = drag
        return same
    }

    /// The cell the grabbed item would land on for a drag at `point`.
    private func targetCell(forDragAt point: NSPoint) -> Cell {
        let s = Settings.shared
        let center = NSPoint(x: point.x - dragGrabOffset.x + grid.cellWidth / 2,
                             y: point.y - dragGrabOffset.y + 6 + s.iconSize / 2)
        return grid.cell(at: center)
    }

    /// Finder's rules: move on the same disk, copy from another one; ⌥ always copies, ⌘ always moves —
    /// but only what the other app allows.
    private func externalOperation(_ info: NSDraggingInfo, destination: URL) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        let drag = incomingDrag(info)
        guard drag.count > 0 else { return [] }
        let flags = NSEvent.modifierFlags
        let prefersMove = !drag.urls.isEmpty && !flags.contains(.option)
            && (flags.contains(.command) || onSameVolume(info, as: destination))
        if prefersMove, mask.contains(.move) || mask.contains(.generic) { return .move }
        if mask.contains(.copy) { return .copy }
        if mask.contains(.generic) { return .generic }
        return []
    }

    private func updateDrag(_ info: NSDraggingInfo) -> NSDragOperation {
        let p = convert(info.draggingLocation, from: nil)
        let isOwnDrag = isInternal(info)
        if let hit = name(at: p), let item = items[hit], item.isFolder, !(isOwnDrag && dragNames.contains(hit)) {
            dropFolderName = hit
            dropCells = []
            if isOwnDrag { return NSEvent.modifierFlags.contains(.option) ? .copy : .move }
            return externalOperation(info, destination: item.url)
        }
        dropFolderName = nil
        if isOwnDrag {
            guard let anchor = dragAnchor else { return [] }
            let target = targetCell(forDragAt: p)
            if NSEvent.modifierFlags.contains(.option) {
                dropCells = freeCells(near: target, count: dragNames.count)
                return .copy
            }
            let moved = LayoutEngine.move(ids: dragNames, from: anchor, to: target, layout: layout, in: grid)
            dropCells = dragNames.compactMap { moved[$0] }
            return .move
        }
        guard let desktop = controller?.desktopURL else { return [] }
        let op = externalOperation(info, destination: desktop)
        if op.isEmpty { dropCells = []; return [] }
        dropCells = freeCells(near: grid.cell(at: p), count: incomingDrag(info).count)
        return op
    }

    private func freeCells(near start: Cell, count: Int) -> [Cell] {
        var occupied = Set(layout.values)
        var cells: [Cell] = []
        for _ in 0..<min(count, 50) {
            guard let c = LayoutEngine.nearestFree(to: start, occupied: occupied, in: grid) else { break }
            cells.append(c)
            occupied.insert(c)
        }
        return cells
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrag(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrag(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropCells = []
        dropFolderName = nil
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let p = convert(sender.draggingLocation, from: nil)
        let isOwnDrag = isInternal(sender)
        let drag = incomingDrag(sender)
        let urls = isOwnDrag ? dragNames.compactMap { items[$0]?.url } : drag.urls
        defer { dropCells = []; dropFolderName = nil; incoming = nil }
        guard let controller, !urls.isEmpty || !drag.promises.isEmpty else { return false }

        if let folderName = dropFolderName, let folder = items[folderName] {
            let op = isOwnDrag ? (NSEvent.modifierFlags.contains(.option) ? .copy : .move)
                : externalOperation(sender, destination: folder.url)
            guard !op.isEmpty else { return false }
            if urls.isEmpty {
                controller.receivePromises(drag.promises, into: folder.url, at: grid.cell(at: p))
            } else {
                controller.transfer(urls, into: folder.url, copy: op != .move)
            }
            return true
        }
        if isOwnDrag {
            guard let anchor = dragAnchor else { return false }
            if NSEvent.modifierFlags.contains(.option) {
                controller.importFiles(urls, copy: true, at: targetCell(forDragAt: p))
            } else {
                controller.moveItems(dragNames, from: anchor, to: targetCell(forDragAt: p))
            }
            return true
        }
        let op = externalOperation(sender, destination: controller.desktopURL)
        guard !op.isEmpty else { return false }
        if urls.isEmpty {
            controller.receivePromises(drag.promises, into: nil, at: grid.cell(at: p))
            return true
        }
        controller.importFiles(urls, copy: op != .move, at: grid.cell(at: p))
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        dropCells = []
        dropFolderName = nil
    }
}

// MARK: - Rename field delegate

extension DesktopView: NSMenuItemValidation {}

extension DesktopView: NSTextFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            renameCancelled = true
            endRename(commit: false)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            endRename(commit: true)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if renameField != nil { endRename(commit: true) }
    }
}

// MARK: - Quick Look data source

extension DesktopView: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedItems.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let list = selectedItems
        return index < list.count ? list[index].url as NSURL : nil
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        if event.type == .keyDown {
            keyDown(with: event)
            panel.reloadData()
            return true
        }
        return false
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let url = item as? URL ?? (item as? NSURL) as URL?,
              let view = itemViews[url.lastPathComponent], let window else { return .zero }
        return window.convertToScreen(view.convert(view.iconRect, to: nil))
    }

    func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: QLPreviewItem!, contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        guard let url = item as? URL ?? (item as? NSURL) as URL? else { return nil }
        return itemViews[url.lastPathComponent]?.image
    }
}
