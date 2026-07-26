# Changelog

All notable changes to FinderJump are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] — 2026-07-26

First release.

### Added

- Global hotkey (default **⌃G**) that points a frontmost Open or Save dialog at
  the folder shown in the frontmost Finder window.
- Panel detection via the focused window's `AXIdentifier` (`open-panel` /
  `save-panel`), which works whether the panel is a sheet or a standalone
  window, and in Electron apps.
- Two navigation strategies: setting the "Go to Folder" text field's `AXValue`
  directly (default, leaves the clipboard alone), with a pasteboard round trip
  as a fallback.
- Folder resolution falls back from Finder's front window to the enclosing
  folder of the selection, then to `~/Desktop`.
- Silent no-op with keystroke re-posting when no file dialog is present, so the
  shortcut keeps its normal behaviour everywhere else.
- Menu bar item with live permission status, hotkey display and a recorder for
  changing it, Launch at Login, and links to both privacy settings panes.
- First-launch setup guide explaining the Accessibility and Automation grants.
- **Follow Finder Automatically** (opt-in): re-navigates an open dialog when
  Finder moved to a different folder while you were away from it.
- **Hide Menu Bar Icon** (opt-in), with a prompt to restore or quit when the app
  is launched again.
