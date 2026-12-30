import AppKit
import GridDeskCore

/// Word, Excel and PowerPoint, used to save a document in another format exactly as they would lay it out.
///
/// They run in Apple's sandbox: without asking the user, they can open a file handed to them in an Apple event
/// and save only inside their own container. So the result is written there and moved out afterwards.
enum OfficeApp: String, CaseIterable {
    case word = "com.microsoft.Word", excel = "com.microsoft.Excel", powerPoint = "com.microsoft.Powerpoint"

    var name: String {
        switch self {
        case .word: return "Microsoft Word"
        case .excel: return "Microsoft Excel"
        case .powerPoint: return "Microsoft PowerPoint"
        }
    }

    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil }
    /// Asks the system each time: `NSRunningApplication` can be out of date away from the main thread.
    private var isRunning: Bool { (try? Tool.run("/usr/bin/pgrep", ["-U", String(getuid()), "-f", "/Contents/MacOS/\(name)"]))?.status == 0 }

    enum Format: String { case pdf, native }

    /// One at a time: the apps have a single queue of commands anyway.
    private static let lock = NSLock()
    /// Apps that were not running before a conversion opened them.
    nonisolated(unsafe) private static var openedByUs = Set<OfficeApp>()

    /// Saves `source` as `format` in `folder` and returns the new file.
    func save(_ source: URL, as format: Format, in folder: URL) throws -> URL {
        guard !Self.isLocked(source) else { throw ConversionError.locked }
        return try Self.lock.withLock {
            let fm = FileManager.default
            // Under a name of our own, so that a document of the same name the user has open is never touched.
            let id = "griddesk-" + UUID().uuidString.prefix(8)
            let input = folder.appendingPathComponent(id + "." + source.pathExtension)
            let ext = format == .pdf ? "pdf" : self == .word ? "docx" : self == .excel ? "xlsx" : "pptx"
            try fm.copyItem(at: source, to: input)
            let outbox = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers/\(rawValue)/Data/tmp", isDirectory: true)
            let saved = outbox.appendingPathComponent(id + "-out." + ext)

            if !isRunning { Self.openedByUs.insert(self) }
            let (status, output) = try Tool.run("/usr/bin/osascript", ["-e", script, input.path, input.lastPathComponent, saved.path, format.rawValue])
            guard status == 0 else { throw error(output) }
            let result = folder.appendingPathComponent(id + "-out." + ext)
            do { try fm.moveItem(at: saved, to: result) } catch {
                if (error as? CocoaError)?.code == .fileNoSuchFile { throw self.error("no file was saved") }
                // macOS asks once whether GridDesk may read the other app's folder.
                throw ConversionError.message(String(format: L("convert.error.container", "%@ saved the file, but macOS didn't let GridDesk collect it. Convert again and choose Allow when macOS asks about data from other apps."), name))
            }
            return result
        }
    }

    /// A document with a password is an encrypted package inside an old-style Office file. The app would ask for the
    /// password in a window that nobody expects.
    static func isLocked(_ source: URL) -> Bool {
        guard ["docx", "docm", "xlsx", "xlsm", "pptx", "pptm"].contains(source.pathExtension.lowercased()),
              let data = try? Data(contentsOf: source, options: .mappedIfSafe), data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) else { return false }
        return data.range(of: "EncryptedPackage".data(using: .utf16LittleEndian)!) != nil
    }

    /// Quits the apps that were opened only for converting, unless the user started using them meanwhile.
    static func quitUnused() {
        lock.withLock {
            // An app that is still closing its last document refuses at first.
            for attempt in 0..<4 where !openedByUs.isEmpty {
                if attempt > 0 { Thread.sleep(forTimeInterval: 0.7) }
                for app in openedByUs {
                    let documents = app == .excel ? "workbooks" : app == .powerPoint ? "presentations" : "documents"
                    let answer = app.isRunning ? try? Tool.run("/usr/bin/osascript", ["-e", """
                    with timeout of 10 seconds
                        tell application id "\(app.rawValue)"
                            if (count of \(documents)) > 0 then return "in use"
                            if frontmost then return "in front"
                            quit
                        end tell
                    end timeout
                    """]).output : ""
                    if answer?.contains("in use") == true || !app.isRunning { openedByUs.remove(app) } else if attempt == 3 { NSLog("GridDesk: %@ is still open: %@", app.name, answer ?? "") }
                }
            }
        }
    }

    private func error(_ output: String) -> ConversionError {
        if output.contains("-1743") {
            return .message(String(format: L("convert.error.automation", "GridDesk isn't allowed to use %@. Allow it in System Settings → Privacy & Security → Automation."), name))
        }
        if output.contains("-1712") {
            return .message(String(format: L("convert.error.timeout", "%@ didn't answer. It may be waiting for you in one of its windows, for example for a password."), name))
        }
        NSLog("GridDesk: %@ failed: %@", name, output)
        return .message(String(format: L("convert.error.office", "%@ couldn't open or save this file."), name))
    }

    // MARK: - Scripts

    /// Arguments: file to open, its name, where to save, "pdf" or "native".
    private var script: String {
        let (document, save): (String, String)
        switch self {
        case .word:
            document = "document"
            save = """
            if fmt is "pdf" then
                save as document docName file name outPath file format format PDF
            else
                save as document docName file name outPath file format format document default
            end if
            """
        case .excel:
            document = "workbook"
            save = """
            if fmt is "pdf" then
                save workbook as workbook docName filename outPath file format PDF file format
            else
                save workbook as workbook docName filename outPath file format Excel XML file format
            end if
            """
        case .powerPoint:
            document = "presentation"
            // Given a plain path, PowerPoint reports success and writes nothing.
            save = """
            if fmt is "pdf" then
                save presentation docName in (POSIX file outPath) as save as PDF
            else
                save presentation docName in (POSIX file outPath) as save as Open XML presentation
            end if
            """
        }
        return """
        on run argv
            set {inPath, docName, outPath, fmt} to argv
            set inFile to POSIX file inPath as alias
            with timeout of 300 seconds
                tell application "\(name)"
                    launch
                    open inFile
                    repeat 300 times
                        if exists \(document) docName then exit repeat
                        delay 0.1
                    end repeat
                    try
                        \(save)
                    on error msg number n
                        try
                            close \(document) docName saving no
                        end try
                        error msg number n
                    end try
                    -- Saving in another format may have renamed the document.
                    repeat with openName in (get name of every \(document))
                        if openName starts with "griddesk-" then close \(document) openName saving no
                    end repeat
                end tell
            end timeout
        end run
        """
    }
}

enum ConversionError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }

    static var unreadable: ConversionError { .message(L("convert.error.unreadable", "The file is damaged, or its contents don't match its name.")) }
    static var locked: ConversionError { .message(L("convert.error.locked", "The file is protected with a password.")) }
}

/// Runs a command line tool and waits for it.
enum Tool {
    /// - Returns: exit status and what it wrote to standard error (and output, if `onOutput` is nil).
    static func run(_ path: String, _ arguments: [String], onOutput: ((String) -> Void)? = nil) throws -> (status: Int32, output: String) {
        let process = Process(), errors = Pipe(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = errors
        process.standardOutput = onOutput == nil ? errors : out
        if let onOutput {
            out.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil } else { onOutput(String(decoding: data, as: UTF8.self)) }
            }
        }
        try process.run()
        // Read before waiting: a full pipe would block the tool forever.
        let output = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }

    /// Homebrew's and MacPorts' folders are not in the PATH of apps.
    static func find(_ name: String) -> String? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["GRIDDESK_NO_TOOLS"] != nil { return nil }
        #endif
        return ["/opt/homebrew/bin/", "/usr/local/bin/", "/opt/local/bin/"].map { $0 + name }.first(where: FileManager.default.isExecutableFile(atPath:))
    }
}
