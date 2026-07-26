import AppKit
import Carbon.HIToolbox

/// A registered global hotkey, stored as Carbon key code + Carbon modifier mask.
struct HotKeyBinding: Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    /// ⌃G. Collides with Emacs-style bindings in some text fields, which is why
    /// this is user-changeable (Phase 5 recorder).
    static let `default` = HotKeyBinding(keyCode: UInt32(kVK_ANSI_G),
                                         carbonModifiers: UInt32(controlKey))

    /// Carbon modifier mask translated for CGEvent, used when re-posting.
    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
        if carbonModifiers & UInt32(optionKey)  != 0 { flags.insert(.maskAlternate) }
        if carbonModifiers & UInt32(shiftKey)   != 0 { flags.insert(.maskShift) }
        if carbonModifiers & UInt32(cmdKey)     != 0 { flags.insert(.maskCommand) }
        return flags
    }

    var displayString: String {
        var out = ""
        if carbonModifiers & UInt32(controlKey) != 0 { out += "⌃" }
        if carbonModifiers & UInt32(optionKey)  != 0 { out += "⌥" }
        if carbonModifiers & UInt32(shiftKey)   != 0 { out += "⇧" }
        if carbonModifiers & UInt32(cmdKey)     != 0 { out += "⌘" }
        return out + Self.keyName(for: keyCode)
    }

    /// Keys that have no printable character, so the keyboard layout can't name
    /// them for us.
    private static let specialKeyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Escape: "⎋", kVK_Tab: "⇥",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Help: "Help",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"
    ]

    /// Asks the *current keyboard layout* what a key code prints, so the menu
    /// shows the right letter on a Dvorak or Thai-Pattachote layout instead of
    /// the QWERTY assumption.
    private static func keyName(for code: UInt32) -> String {
        if let special = specialKeyNames[Int(code)] { return special }

        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "Key\(code)"
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(rawLayout).takeUnretainedValue() as Data

        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0

        let status = layoutData.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(layout,
                                  UInt16(code),
                                  UInt16(kUCKeyActionDisplay),
                                  0,                       // no modifiers: the bare key
                                  UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                  &deadKeyState,
                                  characters.count,
                                  &length,
                                  &characters)
        }

        guard status == noErr, length > 0 else { return "Key\(code)" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}

/// Registers a system-wide hotkey through Carbon's RegisterEventHotKey.
/// No third-party dependency, and unlike a CGEventTap it needs no extra
/// permission of its own.
final class HotKeyManager {

    private static let signature: OSType = 0x464A_4D50  // 'FJMP'
    private static let defaultsKeyCode = "hotKeyCode"
    private static let defaultsModifiers = "hotKeyModifiers"

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    /// Distinguishes this hotkey from the other ones the app registers — every
    /// installed handler sees every hotkey event, so each must filter by id.
    private let id: UInt32

    /// Debug hotkeys don't belong in the user's preferences.
    private let persists: Bool

    /// Fired on the main thread when the hotkey is pressed.
    var onPress: (() -> Void)?

    private(set) var binding: HotKeyBinding

    init(id: UInt32 = 1, defaultBinding: HotKeyBinding = .default, persists: Bool = true) {
        self.id = id
        self.persists = persists
        self.binding = persists ? Self.loadBinding() : defaultBinding
    }

    deinit {
        unregister()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    // MARK: - Persistence

    private static func loadBinding() -> HotKeyBinding {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: defaultsKeyCode) != nil,
              defaults.object(forKey: defaultsModifiers) != nil else {
            return .default
        }
        return HotKeyBinding(
            keyCode: UInt32(defaults.integer(forKey: defaultsKeyCode)),
            carbonModifiers: UInt32(defaults.integer(forKey: defaultsModifiers))
        )
    }

    private func saveBinding() {
        guard persists else { return }
        let defaults = UserDefaults.standard
        defaults.set(Int(binding.keyCode), forKey: Self.defaultsKeyCode)
        defaults.set(Int(binding.carbonModifiers), forKey: Self.defaultsModifiers)
    }

    // MARK: - Registration

    @discardableResult
    func register(logging: Bool = true) -> Bool {
        unregister()
        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.keyCode,
                                         binding.carbonModifiers,
                                         hotKeyID,
                                         GetApplicationEventTarget(),
                                         0,
                                         &ref)
        guard status == noErr, let ref else {
            Log.error("RegisterEventHotKey failed for \(binding.displayString) (OSStatus \(status)) — another app probably owns this shortcut")
            return false
        }
        hotKeyRef = ref
        if logging {
            Log.info("Hotkey registered: \(binding.displayString)")
        }
        return true
    }

    /// Hand the keystroke back to whoever would normally receive it, so that
    /// pressing the hotkey outside a file dialog behaves as if FinderJump were
    /// not installed. The hotkey must be unregistered while the event is in
    /// flight or we would immediately catch our own synthetic press.
    func repostToFrontmostApp() {
        unregister()
        KeySynth.post(keyCode: CGKeyCode(binding.keyCode), flags: binding.cgEventFlags)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.register(logging: false)
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    /// Swap the shortcut and persist it. Returns false (and restores the old
    /// binding) if the new one is already taken.
    @discardableResult
    func update(to newBinding: HotKeyBinding) -> Bool {
        let previous = binding
        binding = newBinding
        if register() {
            saveBinding()
            return true
        }
        binding = previous
        register()
        return false
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))

        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }

            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event,
                                           EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),
                                           nil,
                                           MemoryLayout<EventHotKeyID>.size,
                                           nil,
                                           &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }

            // Every HotKeyManager installs a handler on the same target, so all
            // of them see this event; only the owner of this id should act.
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            guard hotKeyID.id == manager.id else { return OSStatus(eventNotHandledErr) }

            manager.onPress?()
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(),
                            callback,
                            1,
                            &spec,
                            Unmanaged.passUnretained(self).toOpaque(),
                            &handlerRef)
    }
}
