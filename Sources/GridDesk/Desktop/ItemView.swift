import AppKit

/// Draws one desktop item: icon, a multi-line label (middle-truncated like Finder, but with up to N lines),
/// an optional info line and the selection highlight. Pure drawing — all mouse handling lives in DesktopView.
final class ItemView: NSView {
    private(set) var item: DesktopItem
    var image: NSImage { didSet { needsDisplay = true } }
    var info: String? { didSet { if info != oldValue { needsDisplay = true } } }
    var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    /// Highlight shown while something is dragged over a folder.
    var isDropTarget = false { didSet { if isDropTarget != oldValue { needsDisplay = true } } }
    /// Dimmed while the item itself is being dragged.
    var isGhosted = false { didSet { alphaValue = isGhosted ? 0.4 : 1 } }
    /// Hides the label while an inline rename field covers it.
    var isRenaming = false { didSet { needsDisplay = true } }

    private var cachedLabel: (key: String, text: String, size: NSSize)?
    private var tintCache: (source: ObjectIdentifier, label: Int, image: NSImage)?
    private var hasCustomIcon = false

    init(item: DesktopItem, image: NSImage) {
        self.item = item
        self.image = image
        super.init(frame: .zero)
        toolTip = item.name
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.displayName)
        hasCustomIcon = Self.folderHasCustomIcon(item)
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func folderHasCustomIcon(_ item: DesktopItem) -> Bool {
        item.isFolder && FileManager.default.fileExists(atPath: item.url.appendingPathComponent("Icon\r").path)
    }

    /// Finder (macOS 26+) paints tagged folders in their tag colour; the system icon API doesn't,
    /// so tint plain folder icons ourselves.
    private var displayImage: NSImage {
        let colors = NSWorkspace.shared.fileLabelColors
        guard item.isFolder, !hasCustomIcon, item.labelNumber > 0, item.labelNumber < colors.count else { return image }
        if let c = tintCache, c.source == ObjectIdentifier(image), c.label == item.labelNumber { return c.image }
        let source = image
        let color = colors[item.labelNumber]
        let tinted = NSImage(size: source.size, flipped: false) { rect in
            source.draw(in: rect)
            color.set()
            rect.fill(using: .color)          // take the tag's hue, keep the folder's shading
            source.draw(in: rect, from: .zero, operation: .destinationIn, fraction: 1) // restore the shape
            return true
        }
        tintCache = (ObjectIdentifier(image), item.labelNumber, tinted)
        return tinted
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    /// All mouse handling lives in DesktopView; never take clicks ourselves (this also makes the very
    /// first click on the desktop work while another app is active).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(item: DesktopItem) {
        guard item != self.item else { return }
        self.item = item
        hasCustomIcon = Self.folderHasCustomIcon(item)
        toolTip = item.name
        setAccessibilityLabel(item.displayName)
        cachedLabel = nil
        needsDisplay = true
    }

    // MARK: Geometry (shared with DesktopView for hit-testing and rename placement)

    private var settings: Settings { Settings.shared }

    var iconRect: NSRect {
        let s = settings.iconSize
        return NSRect(x: (bounds.width - s) / 2, y: 6, width: s, height: s)
    }

    /// Box in which the label text is laid out.
    var labelBox: NSRect {
        NSRect(x: 4, y: iconRect.maxY + 4, width: bounds.width - 8,
               height: CGFloat(settings.labelLines) * settings.labelLineHeight)
    }

    /// The rectangle actually covered by label text (for hit testing and the selection pill).
    var labelTextRect: NSRect {
        let size = label().size
        let box = labelBox
        return NSRect(x: box.midX - size.width / 2, y: box.minY, width: size.width, height: size.height)
    }

    /// Clickable area: icon plus the visible label text, like Finder.
    func hitTest(localPoint p: NSPoint) -> Bool {
        iconRect.insetBy(dx: -4, dy: -4).contains(p) || labelTextRect.insetBy(dx: -3, dy: -2).contains(p)
    }

    // MARK: Label layout

    private func labelAttributes(selected: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        style.minimumLineHeight = settings.labelLineHeight
        style.maximumLineHeight = settings.labelLineHeight
        var attrs: [NSAttributedString.Key: Any] = [
            .font: settings.labelFont,
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
        ]
        if !selected {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2.5
            attrs[.shadow] = shadow
        }
        return attrs
    }

    private func measure(_ text: String, width: CGFloat) -> NSSize {
        let r = (text as NSString).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: labelAttributes(selected: true))
        return NSSize(width: ceil(r.width), height: ceil(r.height))
    }

    /// The label text that fits in `labelLines` lines: full name if possible, otherwise
    /// "beginning…end" keeping the end (and so the extension) visible, like Finder.
    func label() -> (text: String, size: NSSize) {
        let box = labelBox
        let key = "\(item.displayName)|\(box.width)|\(settings.labelLines)|\(settings.textSize)"
        if let c = cachedLabel, c.key == key { return (c.text, c.size) }

        let name = item.displayName
        let maxH = box.height + 1
        var result = (text: name, size: measure(name, width: box.width))
        if result.size.height > maxH {
            let chars = Array(name)
            let tail = min(chars.count / 3, max(6, chars.count / 4))
            // Binary-search the longest head that still fits with "…" + tail.
            var lo = 1, hi = max(1, chars.count - tail - 1), best = 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let candidate = String(chars[0..<mid]) + "…" + String(chars[(chars.count - tail)...])
                if measure(candidate, width: box.width).height <= maxH { best = mid; lo = mid + 1 } else { hi = mid - 1 }
            }
            var text = String(chars[0..<best]) + "…" + String(chars[(chars.count - tail)...])
            var size = measure(text, width: box.width)
            if size.height > maxH { // tail alone too long: plain end truncation
                text = String(chars[0..<max(1, best)]) + "…"
                size = measure(text, width: box.width)
            }
            result = (text, size)
        }
        cachedLabel = (key, result.text, result.size)
        return result
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let icon = iconRect
        if isSelected || isDropTarget {
            let bg = NSBezierPath(roundedRect: icon.insetBy(dx: -5, dy: -5), xRadius: 6, yRadius: 6)
            NSColor.white.withAlphaComponent(isDropTarget ? 0.35 : 0.22).setFill()
            bg.fill()
        }
        drawImage(in: icon)

        guard !isRenaming else { return }
        let (text, size) = label()
        let box = labelBox
        var textRect = NSRect(x: box.midX - size.width / 2, y: box.minY, width: size.width, height: size.height)

        if isSelected {
            let pill = NSBezierPath(roundedRect: textRect.insetBy(dx: -4, dy: -1), xRadius: 4, yRadius: 4)
            NSColor.selectedContentBackgroundColor.setFill()
            pill.fill()
        }
        if item.labelNumber > 0 {
            let colors = NSWorkspace.shared.fileLabelColors
            if item.labelNumber < colors.count {
                let d: CGFloat = 8
                let firstLine = settings.labelLineHeight
                var dotX = textRect.minX - d - 3
                if dotX < 1 { textRect.origin.x += 1 - dotX; dotX = 1 }
                let dot = NSRect(x: dotX, y: textRect.minY + (firstLine - d) / 2, width: d, height: d)
                colors[item.labelNumber].setFill()
                NSBezierPath(ovalIn: dot).fill()
                NSColor.white.withAlphaComponent(0.8).setStroke()
                let ring = NSBezierPath(ovalIn: dot)
                ring.lineWidth = 1
                ring.stroke()
            }
        }
        (text as NSString).draw(with: textRect.insetBy(dx: -1, dy: 0),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: labelAttributes(selected: isSelected))

        if settings.showItemInfo, let info, !info.isEmpty {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingMiddle
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2
            let attrs: [NSAttributedString.Key: Any] = [
                .font: settings.infoFont,
                .foregroundColor: NSColor(calibratedRed: 0.62, green: 0.80, blue: 1.0, alpha: 1),
                .paragraphStyle: style,
                .shadow: shadow,
            ]
            let r = NSRect(x: 2, y: textRect.maxY + 1, width: bounds.width - 4, height: settings.infoLineHeight)
            (info as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
        }
    }

    private func drawImage(in rect: NSRect) {
        let image = displayImage
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let w = size.width * scale, h = size.height * scale
        // Thumbnails sit on the bottom of the icon box like Finder; square icons fill it.
        let r = NSRect(x: rect.midX - w / 2, y: rect.maxY - h, width: w, height: h)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }

    /// Snapshot used as the drag image.
    func snapshot() -> NSImage {
        let rep = bitmapImageRepForCachingDisplay(in: bounds)!
        cacheDisplay(in: bounds, to: rep)
        let img = NSImage(size: bounds.size)
        img.addRepresentation(rep)
        return img
    }
}
