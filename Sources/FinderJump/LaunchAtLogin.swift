import Foundation
import ServiceManagement

/// Thin wrapper over SMAppService.mainApp (macOS 13+).
///
/// The registration points at wherever the bundle currently sits, so moving the
/// app afterwards leaves a dangling login item — see README.md.
enum LaunchAtLogin {

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns nil on success, or a message worth putting in front of the user.
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            Log.info("Launch at login \(enabled ? "enabled" : "disabled")")
            return nil
        } catch {
            let message = error.localizedDescription
            Log.error("Launch at login \(enabled ? "register" : "unregister") failed: \(message)")
            return message
        }
    }
}
