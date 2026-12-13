import Foundation
import ServiceManagement

/// "Launch at Login" via `SMAppService.mainApp` (macOS 13+). Only works from a signed .app bundle.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                guard service.status != .enabled else { return }
                try service.register()
                if service.status == .requiresApproval {
                    NSLog("GridDesk: login item needs approval in System Settings > General > Login Items")
                }
            } else {
                guard service.status == .enabled || service.status == .requiresApproval else { return }
                try service.unregister()
            }
        } catch {
            NSLog("GridDesk: failed to %@ login item: %@", enabled ? "register" : "unregister", error.localizedDescription)
        }
    }
}
