import AppKit

/// Row of colour dots shown in the item context menu, like Finder's tag row.
final class TagRowView: NSView {
    private let onPick: (Int) -> Void
    private let selected: Int
    private var hovered: Int?
    private let dot: CGFloat = 14
    private let gap: CGFloat = 9
    /// Finder's order: red, orange, yellow, green, blue, purple, gray (label numbers 6,7,5,2,4,3,1).
    private let order = [6, 7, 5, 2, 4, 3, 1]

    init(selected: Int, onPick: @escaping (Int) -> Void) {
        self.selected = selected
        self.onPick = onPick
        let width: CGFloat = 186 // 20 inset + 7 dots of 14 + 6 gaps of 9 + 14
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 26))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("ctx.tags", "Tags"))
    }

    required init?(coder: NSCoder) { fatalError() }

    private func rect(at index: Int) -> NSRect {
        NSRect(x: 20 + CGFloat(index) * (dot + gap), y: (bounds.height - dot) / 2, width: dot, height: dot)
    }

    private func index(at point: NSPoint) -> Int? {
        (0..<order.count).first { rect(at: $0).insetBy(dx: -4, dy: -5).contains(point) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let colors = NSWorkspace.shared.fileLabelColors
        for (i, label) in order.enumerated() where label < colors.count {
            var r = rect(at: i)
            if hovered == i { r = r.insetBy(dx: -2, dy: -2) }
            colors[label].setFill()
            NSBezierPath(ovalIn: r).fill()
            if label == selected {
                NSColor.labelColor.setStroke()
                let ring = NSBezierPath(ovalIn: r.insetBy(dx: -2.5, dy: -2.5))
                ring.lineWidth = 1.5
                ring.stroke()
            }
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        if i != hovered { hovered = i; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) { hovered = nil; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        guard let i = index(at: convert(event.locationInWindow, from: nil)) else { return }
        onPick(order[i])
    }
}
