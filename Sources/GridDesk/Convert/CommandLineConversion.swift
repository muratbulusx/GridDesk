import AppKit
import GridDeskCore

/// `GridDesk --convert <format> <files…>`: the Convert menu for scripts.
enum CommandLineConversion {
    static func run(_ arguments: [String]) -> Never {
        let files = arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        guard let target = arguments.first.flatMap(ConversionTarget.init(rawValue:)), !files.isEmpty else {
            print("usage: GridDesk --convert <\(ConversionTarget.allCases.map(\.rawValue).joined(separator: "|"))> <files…>")
            exit(2)
        }
        guard Conversions.targets(forNames: files.map(\.lastPathComponent), tools: Converter.tools).contains(target) else {
            print("These files can't be converted to \(target.rawValue).")
            exit(1)
        }
        _ = NSApplication.shared
        DispatchQueue.global(qos: .userInitiated).async {
            var failed = false
            for batch in ConversionPlan.batches(files, to: target) {
                let started = Date(), progress = JobProgress()
                let folder = Converter.makesFolder(batch[0], to: target)
                let name = ConversionPlan.name(for: batch, to: target, asFolder: folder)
                let destination = FileOps.uniqueURL(for: name, in: batch[0].deletingLastPathComponent(), isFolder: folder)
                do {
                    try Converter.convert(batch, to: target, at: destination, progress: progress)
                    print(destination.path, String(format: "(%.1f s)", Date().timeIntervalSince(started)))
                } catch {
                    failed = true
                    print("\(batch[0].lastPathComponent): \(error.localizedDescription)")
                }
            }
            OfficeApp.quitUnused()
            exit(failed ? 1 : 0)
        }
        // Not dispatchMain(), which would leave the main thread that laying out text for a PDF needs.
        while true { RunLoop.main.run(mode: .default, before: .distantFuture) }
    }
}

/// Which files go into which result.
enum ConversionPlan {
    static func batches(_ files: [URL], to target: ConversionTarget) -> [[URL]] {
        target == .mergedPDF ? [files] : files.filter { Conversions.needsConversion($0.lastPathComponent, to: target) }.map { [$0] }
    }

    static func name(for batch: [URL], to target: ConversionTarget, asFolder: Bool) -> String {
        if target == .mergedPDF { return L("convert.mergedName", "Combined") + ".pdf" }
        return Conversions.outputName(for: batch[0].lastPathComponent, target: target, asFolder: asFolder)
    }
}
