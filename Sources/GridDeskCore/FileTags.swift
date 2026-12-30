import Foundation

/// Reads and writes Finder tags. A file's colour lives in two places: the old label number and the tag list
/// (`com.apple.metadata:_kMDItemUserTags`, entries like "Kırmızı\n6"). Setting only the label number leaves the
/// old tag behind, and Finder keeps showing it, so both are always written together.
public enum FileTags {
    private static let attribute = "com.apple.metadata:_kMDItemUserTags"
    private static let englishNames: Set<String> = ["Gray", "Grey", "Green", "Purple", "Blue", "Yellow", "Red", "Orange"]

    /// Everything needed to put a file's tags back.
    public struct State: Equatable, Sendable {
        public var label: Int
        public var entries: [String]
    }

    public static func read(_ url: URL) -> State {
        let fresh = URL(fileURLWithPath: url.path) // no cached resource values
        let label = (try? fresh.resourceValues(forKeys: [.labelNumberKey]))?.labelNumber ?? 0
        var entries: [String] = []
        let size = getxattr(url.path, attribute, nil, 0, 0, 0)
        if size > 0 {
            var buffer = [UInt8](repeating: 0, count: size)
            let read = getxattr(url.path, attribute, &buffer, size, 0, 0)
            if read > 0, let list = try? PropertyListSerialization.propertyList(from: Data(buffer[0..<read]), format: nil) {
                entries = list as? [String] ?? []
            }
        }
        return State(label: label, entries: entries)
    }

    public static func write(_ state: State, to url: URL) throws {
        var target = URL(fileURLWithPath: url.path)
        var values = URLResourceValues()
        values.labelNumber = state.label
        try target.setResourceValues(values)
        if state.entries.isEmpty {
            if removexattr(url.path, attribute, 0) != 0, errno != ENOATTR { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        } else {
            let data = try PropertyListSerialization.data(fromPropertyList: state.entries, format: .binary, options: 0)
            let status = data.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, data.count, 0, 0) }
            if status != 0 { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        }
    }

    /// The tags after choosing colour `label` (0 = none). Colour tags are replaced; the user's own tags stay,
    /// except that removing a colour also removes the tag that gives it.
    /// - Parameter colourNames: the system's localized colour names, indexed by label number.
    public static func applying(label: Int, to state: State, colourNames: [String]) -> State {
        let standard = englishNames.union(colourNames.dropFirst())
        var entries = state.entries.filter { entry in
            let parts = entry.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let colour = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
            if standard.contains(parts[0]) { return false }
            return !(label == 0 && colour > 0)
        }
        if label > 0, label < colourNames.count { entries.append("\(colourNames[label])\n\(label)") }
        return State(label: label, entries: entries)
    }
}
