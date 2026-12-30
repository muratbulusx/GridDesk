import AppKit

/// Menu bar shown while the desktop is focused (like Finder's when you click the desktop).
/// Items target the first responder, which is the DesktopView.
enum MainMenu {
    @MainActor
    static func build() -> NSMenu {
        let main = NSMenu()

        func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                 _ mods: NSEvent.ModifierFlags = .command) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            menu.addItem(item)
        }

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "GridDesk")
        add(appMenu, L("menu.about", "About GridDesk"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        appMenu.addItem(.separator())
        add(appMenu, L("menu.hideOthers", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        appMenu.addItem(.separator())
        add(appMenu, L("menu.quit", "Quit GridDesk"), #selector(NSApplication.terminate(_:)), "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L("menu.file", "File"))
        add(fileMenu, L("ctx.newFolder", "New Folder"), #selector(DesktopView.newFolder(_:)), "n", [.command, .shift])
        add(fileMenu, L("ctx.open", "Open"), #selector(DesktopView.openSelection(_:)), "o")
        fileMenu.addItem(.separator())
        add(fileMenu, L("ctx.getInfo", "Get Info"), #selector(DesktopView.getInfo(_:)), "i")
        add(fileMenu, L("ctx.duplicate", "Duplicate"), #selector(DesktopView.duplicateSelection(_:)), "d")
        add(fileMenu, L("ctx.rename", "Rename"), #selector(DesktopView.renameSelection(_:)))
        add(fileMenu, L("ctx.quickLook", "Quick Look"), #selector(DesktopView.quickLook(_:)), "y")
        add(fileMenu, L("ctx.showInFinder", "Show in Finder"), #selector(DesktopView.showInFinder(_:)), "r")
        fileMenu.addItem(.separator())
        add(fileMenu, L("ctx.trash", "Move to Trash"), #selector(DesktopView.trashSelection(_:)), "\u{8}")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L("menu.edit", "Edit"))
        add(editMenu, L("menu.undo", "Undo"), #selector(DesktopView.undo(_:)), "z")
        add(editMenu, L("menu.redo", "Redo"), #selector(DesktopView.redo(_:)), "z", [.command, .shift])
        editMenu.addItem(.separator())
        add(editMenu, L("ctx.copy", "Copy"), #selector(DesktopView.copy(_:)), "c")
        add(editMenu, L("ctx.paste", "Paste"), #selector(DesktopView.paste(_:)), "v")
        add(editMenu, L("ctx.pasteMove", "Move Items Here"), #selector(DesktopView.pasteMoving(_:)), "v", [.command, .option])
        add(editMenu, L("menu.selectAll", "Select All"), #selector(NSResponder.selectAll(_:)), "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: L("menu.view", "View"))
        add(viewMenu, L("ctx.cleanUp", "Clean Up"), #selector(DesktopView.cleanUp(_:)))
        add(viewMenu, L("ctx.autoArrange", "Auto Arrange"), #selector(DesktopView.toggleAutoArrange(_:)))
        viewItem.submenu = viewMenu
        main.addItem(viewItem)

        return main
    }
}
