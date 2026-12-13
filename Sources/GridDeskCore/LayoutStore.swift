import Foundation

/// Persists item cells per display as JSON.
/// Cells (not pixels) are stored, so changing icon size or spacing never shuffles the desktop.
public final class LayoutStore {
    public struct FileFormat: Codable, Equatable {
        public var version: Int = 1
        /// displayKey -> (item name -> cell)
        public var displays: [String: [String: Cell]] = [:]
        public init() {}
    }

    public let url: URL
    public private(set) var data: FileFormat

    public init(url: URL) {
        self.url = url
        if let raw = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(FileFormat.self, from: raw) {
            data = decoded
        } else {
            data = FileFormat()
        }
    }

    /// `~/Library/Application Support/GridDesk/layout.json`
    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("GridDesk", isDirectory: true).appendingPathComponent("layout.json")
    }

    public var isEmpty: Bool { data.displays.isEmpty }

    public func layout(for displayKey: String) -> [String: Cell] {
        data.displays[displayKey] ?? [:]
    }

    public func setLayout(_ layout: [String: Cell], for displayKey: String) {
        guard data.displays[displayKey] != layout else { return }
        data.displays[displayKey] = layout
        save()
    }

    public func removeAll() {
        data = FileFormat()
        save()
    }

    public func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(data).write(to: url, options: .atomic)
        } catch {
            NSLog("GridDesk: could not save layout: \(error)")
        }
    }
}
