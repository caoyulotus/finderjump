import AppKit
import Carbon.HIToolbox

enum FinderPathSource: String {
    case frontWindow = "front Finder window"
    case selectionContainer = "enclosing folder of Finder selection"
    case desktop = "~/Desktop fallback"
}

struct FinderPathResult {
    let path: String
    let source: FinderPathSource
}

enum FinderQueryError: Error {
    case finderNotRunning
    case automationDenied
    case scriptFailed(String)
}

/// Asks Finder, over Apple Events, which folder to jump to.
///
/// Order: front window's target → enclosing folder of the selection → ~/Desktop.
/// Must be called on the main thread (NSAppleScript requirement).
enum FinderQuery {

    private static let frontWindowScript = """
        tell application "Finder" to return POSIX path of (target of front window as alias)
        """

    private static let selectionContainerScript = """
        tell application "Finder"
            set sel to selection
            if (count of sel) is 0 then error "no Finder selection" number -1728
            return POSIX path of ((container of item 1 of sel) as alias)
        end tell
        """

    /// Front window only — no selection or Desktop fallback.
    ///
    /// Auto-follow uses this rather than `resolveFolder()`: falling back to
    /// ~/Desktop makes sense when the user explicitly asked for a jump, but
    /// silently dragging a dialog to the Desktop just because the last Finder
    /// window got closed would be obnoxious.
    static func frontWindowFolder() -> String? {
        guard PermissionsManager.isFinderRunning else { return nil }
        guard case .success(let path) = run(frontWindowScript) else { return nil }
        return path
    }

    static func resolveFolder() -> Result<FinderPathResult, FinderQueryError> {
        guard PermissionsManager.isFinderRunning else {
            return .failure(.finderNotRunning)
        }

        switch run(frontWindowScript) {
        case .success(let path):
            return .success(FinderPathResult(path: path, source: .frontWindow))
        case .failure(.automationDenied):
            // Never fall through on a TCC denial — the user needs to see it.
            return .failure(.automationDenied)
        case .failure(let error):
            Log.info("No front Finder window (\(error)); trying the selection")
        }

        switch run(selectionContainerScript) {
        case .success(let path):
            return .success(FinderPathResult(path: path, source: .selectionContainer))
        case .failure(.automationDenied):
            return .failure(.automationDenied)
        case .failure(let error):
            Log.info("No usable Finder selection (\(error)); falling back to Desktop")
        }

        let desktop = (NSHomeDirectory() as NSString).appendingPathComponent("Desktop")
        guard FileManager.default.fileExists(atPath: desktop) else {
            return .failure(.scriptFailed("~/Desktop does not exist"))
        }
        return .success(FinderPathResult(path: desktop, source: .desktop))
    }

    // MARK: - AppleScript plumbing

    private static func run(_ source: String) -> Result<String, FinderQueryError> {
        guard let script = NSAppleScript(source: source) else {
            return .failure(.scriptFailed("could not compile script"))
        }

        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)

        if let errorInfo {
            let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown AppleScript error"

            switch code {
            case Int(errAEEventNotPermitted):
                return .failure(.automationDenied)
            case Int(procNotFound), -609:
                return .failure(.finderNotRunning)
            default:
                return .failure(.scriptFailed("\(message) (\(code))"))
            }
        }

        guard let path = descriptor.stringValue, !path.isEmpty else {
            return .failure(.scriptFailed("script returned no path"))
        }
        return .success(path)
    }
}
