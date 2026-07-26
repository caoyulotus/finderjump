import Foundation

/// User-visible preferences. Both default to off, so nothing about the app's
/// behaviour changes until it is asked for.
enum Settings {

    private enum Key {
        static let autoFollow = "autoFollowEnabled"
        static let hideMenuBarIcon = "hideMenuBarIcon"
    }

    /// Re-navigate an open dialog when you change folders in Finder and come
    /// back to it, without pressing the hotkey again.
    static var autoFollowEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.autoFollow) }
        set { UserDefaults.standard.set(newValue, forKey: Key.autoFollow) }
    }

    /// Run with no menu bar icon at all. Launching the app again brings up a
    /// prompt to restore it — see AppDelegate.applicationShouldHandleReopen.
    static var hideMenuBarIcon: Bool {
        get { UserDefaults.standard.bool(forKey: Key.hideMenuBarIcon) }
        set { UserDefaults.standard.set(newValue, forKey: Key.hideMenuBarIcon) }
    }
}
