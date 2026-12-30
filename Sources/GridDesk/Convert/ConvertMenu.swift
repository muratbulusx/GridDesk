import AppKit
import GridDeskCore

/// The formats that make sense for some files, as a menu. Used on the desktop, in Finder's Services and in the panel.
@MainActor
enum ConvertMenu {
    /// nil when nothing can be done with these files.
    static func make(for urls: [URL], _ choose: @escaping @MainActor (ConversionTarget) -> Void) -> NSMenu? {
        let targets = Conversions.targets(forNames: urls.map(\.lastPathComponent), tools: Converter.tools)
        guard !targets.isEmpty else { return nil }
        let onlyText = urls.contains { FileKind(fileName: $0.lastPathComponent) == .pdf }
        let menu = NSMenu()
        var group: Int?
        for target in targets {
            if let group, group != Self.group(target) { menu.addItem(.separator()) }
            group = Self.group(target)
            menu.addItem(ActionItem(title(target, onlyText: onlyText)) { choose(target) })
        }
        return menu
    }

    /// Opens the menu where the mouse is.
    static func popUp(for urls: [URL], _ choose: @escaping @MainActor (ConversionTarget) -> Void) {
        guard let menu = make(for: urls, choose) else {
            let alert = NSAlert()
            alert.messageText = L("convert.nothing.title", "These files can't be converted")
            alert.informativeText = L("convert.nothing.text", "Pictures, PDFs, Word, Excel, PowerPoint and text files, videos and sound files can. When several are selected, they need a format in common.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        let heading = NSMenuItem(title: L("ctx.convert", "Convert To"), action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.insertItem(heading, at: 0)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private static func group(_ target: ConversionTarget) -> Int {
        switch target {
        case .pdf, .mergedPDF: return 0
        case .docx, .xlsx, .pptx, .csv, .txt: return 1
        case .jpg, .png, .heic, .webp, .tiff: return 2
        case .mp4, .mov, .gif: return 3
        case .mp3, .m4a, .wav, .flac: return 4
        }
    }

    private static func title(_ target: ConversionTarget, onlyText: Bool) -> String {
        switch target {
        case .pdf: return "PDF"
        case .mergedPDF: return L("convert.merged", "Combine into One PDF")
        case .docx: return onlyText ? L("convert.docxText", "Word (text only)") : "Word (.docx)"
        case .xlsx: return "Excel (.xlsx)"
        case .pptx: return "PowerPoint (.pptx)"
        case .csv: return L("convert.csv", "CSV Table")
        case .txt: return L("convert.txt", "Plain Text")
        case .jpg: return "JPEG"
        case .webp: return "WebP"
        case .m4a: return "M4A (AAC)"
        default: return target.rawValue.uppercased()
        }
    }

    private final class ActionItem: NSMenuItem {
        private let run: @MainActor () -> Void
        init(_ title: String, _ run: @escaping @MainActor () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(chosen), keyEquivalent: "")
            target = self
        }
        @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
        @objc private func chosen() { MainActor.assumeIsolated(run) }
    }
}

/// "Convert with GridDesk" in the menu Finder shows for a right-click on files.
final class ConvertService: NSObject {
    private let convert: @MainActor ([URL]) -> Void
    init(_ convert: @escaping @MainActor ([URL]) -> Void) { self.convert = convert }

    @objc func convertFiles(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return }
        // Finder waits for this function to return; the menu stays open for as long as the user likes.
        DispatchQueue.main.async { MainActor.assumeIsolated { self.convert(urls) } }
    }
}
