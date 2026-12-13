import AppKit

/// Borderless, transparent window that sits at Finder's desktop-icon level on every Space.
final class DesktopPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        isOpaque = false
        // Not fully transparent: the window server passes clicks on alpha-0 pixels through to the
        // window below. 1/255 is invisible but keeps background clicks (rubber band, menus) ours.
        backgroundColor = NSColor(calibratedWhite: 0, alpha: 1.0 / 255.0)
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true
        setFrame(screen.frame, display: false)
    }


    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
