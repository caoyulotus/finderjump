# FinderJump

A macOS menu bar utility that does one thing: when an Open or Save dialog is
frontmost, pressing a global hotkey (default **⌃G**) navigates that dialog to
the folder your frontmost Finder window is showing.

Press it anywhere else and nothing happens — the keystroke is passed straight
through to whatever would normally receive it.

---

## Requirements

- macOS 14.0 or later
- Xcode command line tools (Swift 5.9+)
- Not sandboxed. FinderJump needs Accessibility and Apple Events, which the App
  Sandbox forbids. There are deliberately no entitlements in this project.

## Build and run

```bash
make run
```

That builds a universal (arm64 + x86_64) binary, assembles `FinderJump.app`,
code signs it, and launches it. The icon appears in the menu bar; there is no
Dock icon and no main window.

| Target | What it does |
| --- | --- |
| `make build` | Compile only |
| `make bundle` | Assemble `.build/FinderJump.app` |
| `make sign` | Bundle, then code sign |
| `make run` | Sign, then launch (kills any running copy first) |
| `make logs` | Live tail of the app's os_log output |
| `make stop` | Quit the running app |
| `make clean` | Remove `.build/` |
| `make reset-tcc` | Wipe FinderJump's Accessibility and Apple Events grants |

FinderJump has no UI feedback beyond the menu bar. To watch what it is doing:

```bash
make logs
```

---

## Permissions

FinderJump needs two separate grants. The Setup Guide in the menu bar shows the
live state of both and links to the right settings panes.

**1. Accessibility** — reads the frontmost window to recognise a file dialog and
types the path into it. Without it the hotkey does nothing.

**2. Automation → Finder** — asks Finder which folder its front window is
showing. macOS prompts for this the first time you press the hotkey.

If Finder has no open window, FinderJump falls back to the enclosing folder of
the Finder selection, then to `~/Desktop`. If Finder is not running at all, it
beeps and does nothing.

---

## Ad-hoc signing and TCC — read this before you rebuild

`make` signs ad-hoc (`codesign -s -`) by default. **An ad-hoc signature gives the
bundle a new code identity on every single build.** macOS ties Accessibility and
Automation grants to that identity, so every rebuild silently drops FinderJump
out of the Accessibility list and you have to grant it again — and stale entries
pile up in System Settings.

The fix is a stable self-signed code-signing certificate. The Makefile picks it
up automatically: if an identity named **`FinderJump Dev`** exists in your
keychain it signs with that, otherwise it falls back to ad-hoc.

### Creating the certificate

Either through **Keychain Access → Certificate Assistant → Create a
Certificate…**, with:

- Name: `FinderJump Dev`
- Identity Type: Self Signed Root
- Certificate Type: **Code Signing**

…or from the command line:

```bash
cd "$(mktemp -d)"
cat > fj.cnf <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions    = v3_codesign
prompt             = no
[ dn ]
CN = FinderJump Dev
[ v3_codesign ]
basicConstraints     = critical,CA:false
keyUsage             = critical,digitalSignature
extendedKeyUsage     = critical,codeSigning
subjectKeyIdentifier = hash
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config fj.cnf -keyout fjdev.key -out fjdev.crt
/usr/bin/openssl pkcs12 -export -inkey fjdev.key -in fjdev.crt -name "FinderJump Dev" -out fjdev.p12 -passout pass:transient
security import fjdev.p12 -k "$HOME/Library/Keychains/login.keychain-db" -P transient -T /usr/bin/codesign
rm -f fjdev.key fjdev.p12
```

Verify the designated requirement pins the certificate rather than the binary
hash — this is the part that makes the grant survive rebuilds:

```bash
codesign -d -r- .build/FinderJump.app
```

```
designated => identifier "com.trakw.finderjump" and certificate leaf = H"…"
```

If it says `cdhash` instead of `certificate leaf`, you are still on ad-hoc.

### Notes

- `security find-identity -p codesigning -v` reports **0 valid identities** and
  flags the certificate `CSSMERR_TP_NOT_TRUSTED`, because it is self-signed and
  not in the trust store. This is expected — `codesign` still signs with it and
  `codesign --verify` passes. Adding it to the trust store is not necessary.
- `spctl -a` rejects the bundle for the same reason. Also expected: locally built
  apps carry no quarantine attribute, so Gatekeeper never gets consulted.
- To force ad-hoc anyway: `make CODESIGN_ID=- run`

### Clearing stale grants

```bash
make reset-tcc
```

Runs `tccutil reset Accessibility com.trakw.finderjump` and
`tccutil reset AppleEvents com.trakw.finderjump`. Use it when switching signing
identities, or when the permission state stops making sense.

---

## Follow Finder automatically

**Menu bar → Follow Finder Automatically** (off by default).

With it on, you don't have to press the hotkey twice. Leave a dialog open,
switch to Finder, change folders, switch back — the dialog follows.

The rule is deliberately narrow. When you leave an app that has a file dialog
focused, FinderJump remembers where Finder's front window was. When you return
to that same app, it re-navigates **only if Finder moved somewhere else while
you were away.** Come back without having changed folders and the dialog is left
exactly where it was, including wherever you had navigated it to by hand.

Other deliberate choices:

- It uses Finder's front window only, with no `~/Desktop` fallback. Dragging a
  dialog to the Desktop just because you closed your last Finder window would be
  obnoxious.
- Failures are silent — no beep. You didn't press anything, so a noise you can't
  connect to an action is worse than nothing.

## Hide the menu bar icon

**Menu bar → Hide Menu Bar Icon.** FinderJump keeps running and the hotkey keeps
working; there is simply nothing to click.

To get it back, launch `FinderJump.app` again. The running instance puts up a
prompt with **Show Menu Bar Icon**, **Keep Hidden** and **Quit FinderJump** —
the last one matters, because without it a hidden instance could only be stopped
with `pkill`.

From the command line:

```bash
defaults write com.trakw.finderjump hideMenuBarIcon -bool false
```

(then relaunch the app)

## Launch at Login

The menu bar toggle uses `SMAppService.mainApp`. The registration points at
wherever the bundle is *at the time you enable it*, so if you enable it while the
app is in `.build/` and then move or `make clean` the bundle, the login item
dangles. Toggle it off and on again after moving the app, or copy
`FinderJump.app` to `/Applications` first.

---

## What works and what cannot

Apps that use the real `NSOpenPanel` / `NSSavePanel` are all supported —
including Electron apps, which use the native panel. Verified on **TextEdit**
(save), **Preview** (open), **Visual Studio Code** (open) and **Claude** (open).

On modern macOS these panels are rendered out of process by
`com.apple.appkit.xpc.openAndSavePanelService`, but they still appear in the
*host* application's accessibility tree, which is where FinderJump looks.

Apps that draw their own file dialogs — Java/Swing, Qt, and some other
cross-platform toolkits — will not work, and cannot. FinderJump detects that no
file dialog is present and does nothing at all rather than firing stray
keystrokes into an unknown window.

### How a panel is recognised

The frontmost app's `kAXFocusedWindow` is checked for an `AXIdentifier` of
`open-panel` or `save-panel`. Nothing else is matched on — in particular not
`AXRole`, which is `AXSheet` when the panel hangs off a document window
(TextEdit, VS Code) but `AXWindow` when it stands alone (Preview). Sheets do not
appear in `kAXWindows` at all, which is why the focused-window attribute is the
only reliable entry point.

### Navigation strategies

**Strategy A (default)** synthesises ⌘⇧G, polls the accessibility tree until the
`GoToWindow` sheet appears, sets `AXValue` on its `PathTextField` directly, and
posts Return. The clipboard is never touched.

**Strategy B (fallback)** snapshots the pasteboard, writes the path, sends
⌘⇧G → ⌘A → ⌘V → Return, then restores the pasteboard about a second later.

Strategy A has succeeded in every app tested; B exists for the case where it does
not. To exercise B deliberately:

```bash
defaults write com.trakw.finderjump forceStrategyB -bool true
# ... test ...
defaults delete com.trakw.finderjump forceStrategyB
```

---

## Changing the hotkey

**Menu bar → Change Hotkey…**, then press the new combination. It must include
⌃, ⌥ or ⌘ (Shift alone would shadow ordinary typing). The choice is stored in
`UserDefaults` and survives restarts.

The default ⌃G is worth changing if you use Emacs-style key bindings — ⌃G is
"cancel" in Cocoa text fields. FinderJump re-posts the keystroke when no file
dialog is present, so the binding still works, but a different shortcut avoids
the round trip entirely.

---

## Manual test checklist

Run `make logs` in a terminal alongside these.

| # | Setup | Action | Expected |
| --- | --- | --- | --- |
| 1 | Finder window open at a distinctive folder (e.g. `~/Pictures`). TextEdit, new document | ⌘S, then ⌃G | Save panel jumps to `~/Pictures`. Log: `save-panel in TextEdit`, `strategy A` |
| 2 | Same Finder window. Preview | ⌘O, then ⌃G | Open panel jumps there. Log: `open-panel in Preview` |
| 3 | Same Finder window. VS Code | ⌘O, then ⌃G | Open panel jumps there. Log: `open-panel in Code` — confirms Electron works |
| 4 | Close every Finder window, leave Finder running. Any open panel | ⌃G | Panel goes to `~/Desktop`. Log: `via ~/Desktop fallback` |
| 5 | Quit Finder entirely. Any open panel | ⌃G | Single beep, nothing else. Log: `Finder is not running — aborting` |
| 6 | No dialog anywhere — click into Safari or a text editor | ⌃G | **Nothing at all.** No beep, no alert, no flicker. Log: `re-posting the keystroke` |
| 7 | `make reset-tcc`, relaunch, deny the Accessibility prompt. Any open panel | ⌃G | Alert explaining Accessibility, with a button to the settings pane. Menu reads `Needs Accessibility permission` |
| 8 | Revoke Automation in Privacy & Security → Automation. Any open panel | ⌃G | Alert explaining Automation, deep-linking to the pane |
| 9 | Copy some text first | Any successful jump | Clipboard is unchanged (Strategy A never touches it; B restores it) |
| 10 | Menu bar → Change Hotkey…, press ⌥⌘J | Then use the panel | Menu shows `Hotkey: ⌥⌘J`, new shortcut works, ⌃G no longer does |
| 11 | Follow Finder Automatically on. Save panel open in TextEdit | Switch to Finder, change folder, switch back | Dialog follows on its own. Log: `Auto-follow: Finder moved … → …` |
| 12 | Same, but navigate the dialog by hand first | Switch to Finder **without** changing folder, switch back | Dialog stays put. Log shows `armed` with no navigation |
| 13 | Menu bar → Hide Menu Bar Icon → Hide | Then use a dialog + hotkey | Icon gone, hotkey still works |
| 14 | With the icon hidden | `open .build/FinderJump.app` | Prompt with Show / Keep Hidden / Quit |

---

## Project layout

```
Package.swift                    SwiftPM manifest, no dependencies
Makefile                         Bundle assembly, signing, TCC helpers
Resources/Info.plist             LSUIElement, NSAppleEventsUsageDescription
Sources/FinderJump/
  main.swift                     Entry point
  AppDelegate.swift              Wiring, hotkey handling, onboarding
  HotKeyManager.swift            Carbon RegisterEventHotKey, re-posting
  KeySynth.swift                 CGEvent keystroke synthesis
  FinderQuery.swift              AppleScript → Finder's front window folder
  PanelNavigator.swift           Panel detection, Strategy A and B
  PermissionsManager.swift       Accessibility and Automation state, alerts
  StatusMenuController.swift     The menu bar item
  AutoFollowMonitor.swift        Re-navigates a dialog when Finder moves
  Settings.swift                 UserDefaults-backed preferences
  OnboardingWindowController.swift
  HotKeyRecorderWindowController.swift
  LaunchAtLogin.swift            SMAppService wrapper
  Log.swift                      print + os_log
```
