import CoreGraphics

/// Turns the wheel of a mouse the way Windows does.
///
/// "Natural scrolling" is one switch for everything: on a trackpad the page follows the fingers, but a mouse wheel then
/// runs backwards for anyone used to Windows. With it switched off, the wheel is right and the trackpad isn't.
public enum WheelDirection {
    /// Lines, exact lines, points, accelerated and raw movement; vertical and horizontal.
    private static let fields: [[CGEventField]] = [[11, 93, 96, 176, 178], [12, 94, 97, 175, 177]].map { $0.compactMap(CGEventField.init(rawValue:)) }

    /// A wheel scrolls in lines. A trackpad and the surface of a Magic Mouse scroll continuously.
    public static func isWheel(_ event: CGEvent) -> Bool { event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 }

    public static func correct(_ event: CGEvent, naturalScrolling: Bool) {
        guard naturalScrolling, isWheel(event) else { return }
        for axis in fields {
            let values = axis.map { event.getDoubleValueField($0) }
            // In this order: when the lines change, macOS works the other values out again, without the acceleration.
            for (field, value) in zip(axis, values) where value != 0 { event.setDoubleValueField(field, value: -value) }
        }
    }
}
