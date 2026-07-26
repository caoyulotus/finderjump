import Foundation
import os

/// Bundled LSUIElement apps launched via `open` have nowhere useful to send
/// stdout, so everything goes to os_log as well. Watch it with `make logs`.
enum Log {
    private static let logger = Logger(subsystem: "com.trakw.finderjump", category: "app")

    /// Stamped into the bundle from the latest git tag by `make bundle`.
    static var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (build \(build))"
    }

    /// `.notice`, not `.info` — info-level entries are dropped by `log stream`
    /// and `log show` unless you remember to pass `--level info`.
    static func info(_ message: String) {
        print(message)
        logger.notice("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        print("ERROR: \(message)")
        logger.error("\(message, privacy: .public)")
    }
}
