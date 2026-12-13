import AppKit

/// User preferences, persisted in `UserDefaults.standard` (keys are the property names).
/// Every change (except `hasCompletedFirstRun`) posts `.gridDeskSettingsChanged`.
@MainActor
final class Settings {
    static let shared = Settings()

    private enum Defaults {
        static let iconSize: CGFloat = 64
        static let cellWidth: CGFloat = 100
        static let labelLines = 3
        static let textSize: CGFloat = 12
        static let showItemInfo = true
        static let autoArrange = false
        static let sortKey = SortKey.name
        static let gridMargin: CGFloat = 8
        static let hasCompletedFirstRun = false
    }

    private enum Limits {
        static let iconSize: ClosedRange<CGFloat> = 32...128
        static let cellWidth: ClosedRange<CGFloat> = 70...180
        static let labelLines: ClosedRange<Int> = 1...5
        static let textSize: ClosedRange<CGFloat> = 10...16
    }

    private let defaults = UserDefaults.standard

    private var _iconSize: CGFloat
    private var _cellWidth: CGFloat
    private var _labelLines: Int
    private var _textSize: CGFloat
    private var _showItemInfo: Bool
    private var _autoArrange: Bool
    private var _sortKey: SortKey
    private var _gridMargin: CGFloat
    private var _hasCompletedFirstRun: Bool

    private init() {
        let d = UserDefaults.standard
        func double(_ key: String) -> CGFloat? {
            guard let number = d.object(forKey: key) as? NSNumber else { return nil }
            let value = number.doubleValue
            return value.isFinite ? CGFloat(value) : nil
        }
        func bool(_ key: String) -> Bool? { (d.object(forKey: key) as? NSNumber)?.boolValue }

        _iconSize = Self.clamp(double("iconSize") ?? Defaults.iconSize, Limits.iconSize)
        _cellWidth = Self.clamp(double("cellWidth") ?? Defaults.cellWidth, Limits.cellWidth)
        _labelLines = Self.clamp((d.object(forKey: "labelLines") as? NSNumber)?.intValue ?? Defaults.labelLines, Limits.labelLines)
        _textSize = Self.clamp(double("textSize") ?? Defaults.textSize, Limits.textSize)
        _showItemInfo = bool("showItemInfo") ?? Defaults.showItemInfo
        _autoArrange = bool("autoArrange") ?? Defaults.autoArrange
        _sortKey = d.string(forKey: "sortKey").flatMap(SortKey.init(rawValue:)) ?? Defaults.sortKey
        _gridMargin = max(0, double("gridMargin") ?? Defaults.gridMargin)
        _hasCompletedFirstRun = bool("hasCompletedFirstRun") ?? Defaults.hasCompletedFirstRun
    }

    // MARK: - Stored preferences

    var iconSize: CGFloat {
        get { _iconSize }
        set { set(&_iconSize, Self.clamp(newValue, Limits.iconSize), key: "iconSize") }
    }

    var cellWidth: CGFloat {
        get { _cellWidth }
        set { set(&_cellWidth, Self.clamp(newValue, Limits.cellWidth), key: "cellWidth") }
    }

    var labelLines: Int {
        get { _labelLines }
        set { set(&_labelLines, Self.clamp(newValue, Limits.labelLines), key: "labelLines") }
    }

    var textSize: CGFloat {
        get { _textSize }
        set { set(&_textSize, Self.clamp(newValue, Limits.textSize), key: "textSize") }
    }

    var showItemInfo: Bool {
        get { _showItemInfo }
        set { set(&_showItemInfo, newValue, key: "showItemInfo") }
    }

    var autoArrange: Bool {
        get { _autoArrange }
        set { set(&_autoArrange, newValue, key: "autoArrange") }
    }

    var sortKey: SortKey {
        get { _sortKey }
        set {
            guard newValue != _sortKey else { return }
            _sortKey = newValue
            defaults.set(newValue.rawValue, forKey: "sortKey")
            postChanged()
        }
    }

    var gridMargin: CGFloat {
        get { _gridMargin }
        set { set(&_gridMargin, newValue.isFinite ? max(0, newValue) : Defaults.gridMargin, key: "gridMargin") }
    }

    /// Not a visual setting, so changing it posts no notification.
    var hasCompletedFirstRun: Bool {
        get { _hasCompletedFirstRun }
        set { set(&_hasCompletedFirstRun, newValue, key: "hasCompletedFirstRun", notify: false) }
    }

    // MARK: - Derived metrics

    var labelFont: NSFont { .systemFont(ofSize: textSize, weight: .medium) }
    var infoFont: NSFont { .systemFont(ofSize: textSize - 1) }

    var labelLineHeight: CGFloat { ceil(NSLayoutManager().defaultLineHeight(for: labelFont)) }
    var infoLineHeight: CGFloat { ceil(NSLayoutManager().defaultLineHeight(for: infoFont)) }

    var cellHeight: CGFloat {
        ceil(6 + iconSize + 4 + CGFloat(labelLines) * labelLineHeight + (showItemInfo ? infoLineHeight : 0) + 6)
    }

    // MARK: - Reset

    /// Restores every visual preference to its default (keeps `hasCompletedFirstRun`) and posts one notification.
    func resetToDefaults() {
        for key in ["iconSize", "cellWidth", "labelLines", "textSize", "showItemInfo", "autoArrange", "sortKey", "gridMargin"] {
            defaults.removeObject(forKey: key)
        }
        _iconSize = Defaults.iconSize
        _cellWidth = Defaults.cellWidth
        _labelLines = Defaults.labelLines
        _textSize = Defaults.textSize
        _showItemInfo = Defaults.showItemInfo
        _autoArrange = Defaults.autoArrange
        _sortKey = Defaults.sortKey
        _gridMargin = Defaults.gridMargin
        postChanged()
    }

    // MARK: - Helpers

    private func set<T: Equatable>(_ storage: inout T, _ newValue: T, key: String, notify: Bool = true) {
        guard storage != newValue else { return }
        storage = newValue
        defaults.set(newValue, forKey: key)
        // Post after the setter returns: observers read the settings, and reading a property while
        // its inout write is still in progress is an exclusivity violation (crash).
        if notify { DispatchQueue.main.async { [weak self] in self?.postChanged() } }
    }

    private func postChanged() {
        NotificationCenter.default.post(name: .gridDeskSettingsChanged, object: self)
    }

    private static func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func clamp(_ value: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
