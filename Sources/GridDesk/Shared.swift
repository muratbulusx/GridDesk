import AppKit

/// Localized string from the app bundle (`Contents/Resources/<lang>.lproj/Localizable.strings`, copied there by
/// `scripts/build-app.sh`). `value` is the English text used when no translation exists.
func L(_ key: String, _ value: String) -> String {
    Bundle.main.localizedString(forKey: key, value: value, table: nil)
}

/// One file or folder on the desktop.
struct DesktopItem: Hashable {
    let url: URL
    /// Name shown under the icon (extension hidden when Finder would hide it). Read once per scan: looking it
    /// up touches the disk, and drawing, sorting and hit-testing need it all the time.
    let displayName: String
    let isDirectory: Bool
    /// Bundles such as .app are directories that open like files.
    let isPackage: Bool
    /// File system inode, used to recognise renames.
    let inode: UInt64
    let modificationDate: Date
    let creationDate: Date
    /// Bytes (0 for folders).
    let size: Int64
    /// UTType identifier, e.g. "public.png".
    let typeIdentifier: String
    /// Localized kind, e.g. "PNG image".
    let kind: String
    /// Finder color label 0...7 (0 = none).
    let labelNumber: Int

    var name: String { url.lastPathComponent }
    /// Folders the user can drop into (not packages like .app).
    var isFolder: Bool { isDirectory && !isPackage }
}

enum SortKey: String, CaseIterable {
    case name, kind, dateModified, dateCreated, size

    var title: String {
        switch self {
        case .name: return L("sort.name", "Name")
        case .kind: return L("sort.kind", "Kind")
        case .dateModified: return L("sort.dateModified", "Date Modified")
        case .dateCreated: return L("sort.dateCreated", "Date Created")
        case .size: return L("sort.size", "Size")
        }
    }

    /// Folders first (like Windows), then by the key; names compared like Finder.
    func sorted(_ items: [DesktopItem]) -> [DesktopItem] {
        items.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let byName = a.name.localizedStandardCompare(b.name) == .orderedAscending
            switch self {
            case .name: return byName
            case .kind: return a.kind != b.kind ? a.kind.localizedStandardCompare(b.kind) == .orderedAscending : byName
            case .dateModified: return a.modificationDate != b.modificationDate ? a.modificationDate > b.modificationDate : byName
            case .dateCreated: return a.creationDate != b.creationDate ? a.creationDate > b.creationDate : byName
            case .size: return a.size != b.size ? a.size > b.size : byName
            }
        }
    }
}

extension Notification.Name {
    /// Posted by `Settings` whenever any preference changes.
    static let gridDeskSettingsChanged = Notification.Name("GridDeskSettingsChanged")
}

/// Actions the status-bar menu asks the app to perform. Implemented by `AppController`.
@MainActor
protocol GridDeskActions: AnyObject {
    /// Snap everything back into a tidy grid, keeping the current rough order (like "Clean Up").
    func cleanUp()
    /// Re-arrange all icons sorted by `key`, column-major from the top-left.
    func arrange(by key: SortKey)
    /// Turn Auto Arrange on or off.
    func toggleAutoArrange()
    /// Let the user pick files anywhere and what to turn them into.
    func chooseFilesToConvert()
    /// Open the desktop folder in Finder.
    func revealDesktopFolder()
    /// Restore Finder's own desktop icons and quit.
    func quitRestoringFinder()
}
