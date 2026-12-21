import AppKit
import Carbon.HIToolbox
import Foundation

/// Persisted global keyboard shortcut for triggering interactive screenshots.
struct ScreenshotShortcut: Codable, Equatable, Hashable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let optionA = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(optionKey))
    static let optionS = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: UInt32(optionKey))
    static let optionX = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_X), carbonModifiers: UInt32(optionKey))
    static let controlOptionA = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(controlKey | optionKey))
    static let cmdShift1 = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_1), carbonModifiers: UInt32(cmdKey | shiftKey))
    static let cmdShift2 = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_2), carbonModifiers: UInt32(cmdKey | shiftKey))
    static let cmdShiftA = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(cmdKey | shiftKey))
    static let cmdShiftX = ScreenshotShortcut(keyCode: UInt32(kVK_ANSI_X), carbonModifiers: UInt32(cmdKey | shiftKey))

    static let presets: [ScreenshotShortcut] = [
        .optionA,
        .optionS,
        .optionX,
        .controlOptionA,
        .cmdShift1,
        .cmdShift2,
        .cmdShiftA,
        .cmdShiftX,
    ]

    /// Creates a validated shortcut from an AppKit keyDown `NSEvent`.
    /// Requires at least one modifier key (`⌃`, `⌥`, `⇧`, `⌘`) unless it is a Function key (`F1`–`F12`).
    init?(nsEvent: NSEvent) {
        let code = UInt32(nsEvent.keyCode)
        // Reject Escape (used to cancel recording) and modifier-only virtual key codes.
        if code == UInt32(kVK_Escape) || Self.modifierOnlyKeyCodes.contains(code) {
            return nil
        }

        let flags = nsEvent.modifierFlags.intersection([.command, .option, .control, .shift])
        let mods = Self.carbonModifiers(from: flags)
        let isFunctionKey = Self.functionKeyCodes.contains(code)

        // Prevent hijacking bare typing keys (e.g. plain "A" or "Shift+A" without Cmd/Opt/Ctrl).
        if !isFunctionKey {
            let hasCommandOptOrCtrl = (mods & UInt32(cmdKey | optionKey | controlKey)) != 0
            guard hasCommandOptOrCtrl else { return nil }
        }

        self.keyCode = code
        self.carbonModifiers = mods
    }

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    /// Individual visual keycap tokens in standard macOS order (e.g. `["⌥", "A"]` or `["⌘", "⇧", "1"]`).
    var keycapTokens: [String] {
        var tokens: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { tokens.append("⌃") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { tokens.append("⌥") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { tokens.append("⇧") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { tokens.append("⌘") }
        tokens.append(Self.displayName(for: keyCode))
        return tokens
    }

    var displayString: String {
        keycapTokens.joined()
    }

    var menuModifierMask: NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { mask.insert(.control) }
        if (carbonModifiers & UInt32(optionKey)) != 0 { mask.insert(.option) }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { mask.insert(.shift) }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { mask.insert(.command) }
        return mask
    }

    /// Key equivalent string suitable for `NSMenuItem.keyEquivalent` (empty for non-character keys).
    var menuKeyEquivalent: String {
        Self.menuKeyEquivalentMap[keyCode] ?? ""
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    private static let modifierOnlyKeyCodes: Set<UInt32> = [
        UInt32(kVK_Command), UInt32(kVK_RightCommand),
        UInt32(kVK_Shift), UInt32(kVK_RightShift),
        UInt32(kVK_Option), UInt32(kVK_RightOption),
        UInt32(kVK_Control), UInt32(kVK_RightControl),
        UInt32(kVK_CapsLock), UInt32(kVK_Function),
    ]

    private static let functionKeyCodes: Set<UInt32> = [
        UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4),
        UInt32(kVK_F5), UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8),
        UInt32(kVK_F9), UInt32(kVK_F10), UInt32(kVK_F11), UInt32(kVK_F12),
    ]

    static func displayName(for keyCode: UInt32) -> String {
        keyDisplayMap[keyCode] ?? "Key\(keyCode)"
    }

    private static let keyDisplayMap: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_ANSI_Minus): "-", UInt32(kVK_ANSI_Equal): "=",
        UInt32(kVK_ANSI_LeftBracket): "[", UInt32(kVK_ANSI_RightBracket): "]",
        UInt32(kVK_ANSI_Backslash): "\\", UInt32(kVK_ANSI_Semicolon): ";",
        UInt32(kVK_ANSI_Quote): "'", UInt32(kVK_ANSI_Comma): ",",
        UInt32(kVK_ANSI_Period): ".", UInt32(kVK_ANSI_Slash): "/",
        UInt32(kVK_ANSI_Grave): "`",
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦",
        UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
        UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8", UInt32(kVK_F9): "F9",
        UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
    ]

    private static let menuKeyEquivalentMap: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "a", UInt32(kVK_ANSI_B): "b", UInt32(kVK_ANSI_C): "c",
        UInt32(kVK_ANSI_D): "d", UInt32(kVK_ANSI_E): "e", UInt32(kVK_ANSI_F): "f",
        UInt32(kVK_ANSI_G): "g", UInt32(kVK_ANSI_H): "h", UInt32(kVK_ANSI_I): "i",
        UInt32(kVK_ANSI_J): "j", UInt32(kVK_ANSI_K): "k", UInt32(kVK_ANSI_L): "l",
        UInt32(kVK_ANSI_M): "m", UInt32(kVK_ANSI_N): "n", UInt32(kVK_ANSI_O): "o",
        UInt32(kVK_ANSI_P): "p", UInt32(kVK_ANSI_Q): "q", UInt32(kVK_ANSI_R): "r",
        UInt32(kVK_ANSI_S): "s", UInt32(kVK_ANSI_T): "t", UInt32(kVK_ANSI_U): "u",
        UInt32(kVK_ANSI_V): "v", UInt32(kVK_ANSI_W): "w", UInt32(kVK_ANSI_X): "x",
        UInt32(kVK_ANSI_Y): "y", UInt32(kVK_ANSI_Z): "z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_ANSI_Minus): "-", UInt32(kVK_ANSI_Equal): "=",
        UInt32(kVK_ANSI_LeftBracket): "[", UInt32(kVK_ANSI_RightBracket): "]",
        UInt32(kVK_ANSI_Backslash): "\\", UInt32(kVK_ANSI_Semicolon): ";",
        UInt32(kVK_ANSI_Quote): "'", UInt32(kVK_ANSI_Comma): ",",
        UInt32(kVK_ANSI_Period): ".", UInt32(kVK_ANSI_Slash): "/",
        UInt32(kVK_ANSI_Grave): "`",
        UInt32(kVK_Space): " ",
    ]
}

/// Lightweight global hotkey manager powered by Carbon `RegisterEventHotKey`.
///
/// Targets `GetApplicationEventTarget()` (required by AppKit/SwiftUI's event loop so
/// `kEventHotKeyPressed` is actually dispatched) and registers after `applicationDidFinishLaunching`
/// with zero Accessibility or Input Monitoring permissions required.
@MainActor
final class GlobalHotkeyManager {
    enum RegistrationState: Equatable {
        case disabled
        case registered
        case failed(OSStatus)
    }

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private let signature: OSType = 0x4E525353 // "NRSS" (NotchRelay ScreenShot)
    private let hotKeyIDValue: UInt32 = 1

    private(set) var state: RegistrationState = .disabled
    var onTrigger: (() -> Void)?

    deinit {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    @discardableResult
    func register(shortcut: ScreenshotShortcut) -> Bool {
        register(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers)
    }

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let target = GetApplicationEventTarget()
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            target,
            Self.hotKeyCallback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        guard installStatus == noErr else {
            state = .failed(installStatus)
            return false
        }

        let hotKeyID = EventHotKeyID(signature: signature, id: hotKeyIDValue)
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            target,
            0,
            &hotKeyRef
        )

        guard registerStatus == noErr else {
            if let handler = eventHandlerRef {
                RemoveEventHandler(handler)
                eventHandlerRef = nil
            }
            state = .failed(registerStatus)
            return false
        }

        state = .registered
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        state = .disabled
    }

    private func handleEvent(_ event: EventRef?) -> OSStatus {
        guard let event else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr,
              hotKeyID.signature == signature,
              hotKeyID.id == hotKeyIDValue else {
            return OSStatus(eventNotHandledErr)
        }

        DispatchQueue.main.async { [weak self] in
            self?.onTrigger?()
        }
        return noErr
    }

    private static let hotKeyCallback: EventHandlerUPP = { _, event, userData in
        guard let userData else { return OSStatus(eventNotHandledErr) }
        let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
        return MainActor.assumeIsolated {
            manager.handleEvent(event)
        }
    }
}
