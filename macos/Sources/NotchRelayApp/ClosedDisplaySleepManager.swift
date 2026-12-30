import AppKit
import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// Session duration presets for Closed-Display Keep-Awake mode.
enum SleepKeepAwakeDuration: Int, CaseIterable, Identifiable, Sendable {
    case indefinite = 0
    case minutes30 = 1800
    case hours1 = 3600
    case hours2 = 7200
    case hours4 = 14400
    case hours8 = 28800

    var id: Int { rawValue }

    var timeInterval: TimeInterval? {
        rawValue == 0 ? nil : TimeInterval(rawValue)
    }

    @MainActor var title: String {
        let i18n = LanguageManager.shared
        switch self {
        case .indefinite: return i18n.t(.sleepDurationIndefinite)
        case .minutes30: return i18n.t(.sleepDuration30m)
        case .hours1: return i18n.t(.sleepDuration1h)
        case .hours2: return i18n.t(.sleepDuration2h)
        case .hours4: return i18n.t(.sleepDuration4h)
        case .hours8: return i18n.t(.sleepDuration8h)
        }
    }

    @MainActor var shortTitle: String {
        let i18n = LanguageManager.shared
        switch self {
        case .indefinite: return i18n.t(.sleepDurationIndefiniteShort)
        case .minutes30: return "30m"
        case .hours1: return "1h"
        case .hours2: return "2h"
        case .hours4: return "4h"
        case .hours8: return "8h"
        }
    }
}

/// Low-battery fail-safe threshold (inspired by Amphetamine's Closed-Display Mode Fail-Safe).
enum LowBatteryGuardThreshold: Int, CaseIterable, Identifiable, Sendable {
    case off = 0
    case percent15 = 15
    case percent20 = 20
    case percent30 = 30
    case percent50 = 50

    var id: Int { rawValue }

    @MainActor var title: String {
        if self == .off {
            return LanguageManager.shared.t(.sleepBatteryGuardOff)
        }
        return "\(rawValue)%"
    }
}

/// Snapshot of the Mac's power source and lid state read directly from IOKit (zero subprocess overhead).
struct SystemPowerSnapshot: Equatable, Sendable {
    var sleepDisabled: Bool = false
    var isLidClosed: Bool = false
    var hasBattery: Bool = false
    var batteryPercent: Int = 100
    var isOnACPower: Bool = true
}

enum ClosedDisplayPrivilegeError: LocalizedError {
    case userCancelled
    case invalidUsername
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .userCancelled:
            return "Authorization cancelled"
        case .invalidUsername:
            return "Unsupported macOS username format for sudoers rule"
        case .commandFailed(let detail):
            return detail.isEmpty ? "Privilege command failed" : detail
        }
    }
}

/// Manages true Apple Silicon "Closed-Display Keep-Awake" (`Allow closed-display sleep = Off`),
/// modeled after Amphetamine (+ Amphetamine Enhancer) and InsomniaX:
///
/// - Uses kernel-level `pmset -a disablesleep 1/0` so the MacBook stays awake even with the lid closed
///   and WITHOUT an external monitor attached (where standard `IOPMAssertion`/`caffeinate` fails).
/// - Pairs with an `IOPMAssertion` (`PreventUserIdleSystemSleep` / optional `PreventUserIdleDisplaySleep`).
/// - Reads real kernel state (`IOPMrootDomain` -> `SleepDisabled` & `AppleClamshellState`) via IOKit.
/// - Supports both zero-setup macOS Admin Authorization (Touch ID / password) AND an optional one-time
///   scoped `/etc/sudoers.d/notchrelay-disablesleep` helper for instant, passwordless 1-click toggling
///   and silent background fail-safes (timer expiry, low-battery protection, AC-unplug guard, quit restore).
@MainActor
final class ClosedDisplaySleepManager: ObservableObject {
    private nonisolated static let sudoersPath = "/etc/sudoers.d/notchrelay-disablesleep"

    private static let defaultDurationKey = "notchrelay.closedDisplay.defaultDuration"
    private static let batteryGuardKey = "notchrelay.closedDisplay.batteryGuardThreshold"
    private static let restoreOnQuitKey = "notchrelay.closedDisplay.restoreOnQuit"
    private static let restoreOnUnplugKey = "notchrelay.closedDisplay.restoreOnACUnplug"
    private static let preventDisplaySleepKey = "notchrelay.closedDisplay.preventDisplaySleep"

    @Published private(set) var isActive: Bool = false
    @Published private(set) var isBusy: Bool = false
    @Published private(set) var hasPasswordlessHelper: Bool = false
    @Published private(set) var powerSnapshot: SystemPowerSnapshot = SystemPowerSnapshot()
    @Published private(set) var activeDuration: SleepKeepAwakeDuration = .indefinite
    @Published private(set) var expiresAt: Date? = nil
    @Published private(set) var remainingSeconds: Int? = nil
    @Published private(set) var lastStatusError: String? = nil

    @Published var defaultDuration: SleepKeepAwakeDuration {
        didSet {
            UserDefaults.standard.set(defaultDuration.rawValue, forKey: Self.defaultDurationKey)
        }
    }

    @Published var lowBatteryGuard: LowBatteryGuardThreshold {
        didSet {
            UserDefaults.standard.set(lowBatteryGuard.rawValue, forKey: Self.batteryGuardKey)
            evaluateFailSafes()
        }
    }

    @Published var restoreOnQuit: Bool {
        didSet {
            UserDefaults.standard.set(restoreOnQuit, forKey: Self.restoreOnQuitKey)
        }
    }

    @Published var restoreOnACUnplug: Bool {
        didSet {
            UserDefaults.standard.set(restoreOnACUnplug, forKey: Self.restoreOnUnplugKey)
        }
    }

    @Published var preventDisplaySleepWhenOpen: Bool {
        didSet {
            UserDefaults.standard.set(preventDisplaySleepWhenOpen, forKey: Self.preventDisplaySleepKey)
            if isActive {
                refreshAssertions()
            }
        }
    }

    var onToast: ((String) -> Void)?
    var onStateChanged: (() -> Void)?

    private var systemAssertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var pollTimer: Timer?
    private var countdownTimer: Timer?
    private var powerRunLoopSource: CFRunLoopSource?
    private var previousOnACPower: Bool?
    private var isAutoRestoring = false
    private let settingsController = ClosedDisplaySettingsWindowController()

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: Self.defaultDurationKey) != nil,
           let savedDur = SleepKeepAwakeDuration(rawValue: d.integer(forKey: Self.defaultDurationKey)) {
            self.defaultDuration = savedDur
        } else {
            self.defaultDuration = .indefinite
        }

        if d.object(forKey: Self.batteryGuardKey) != nil,
           let savedBat = LowBatteryGuardThreshold(rawValue: d.integer(forKey: Self.batteryGuardKey)) {
            self.lowBatteryGuard = savedBat
        } else {
            self.lowBatteryGuard = .percent20
        }

        if d.object(forKey: Self.restoreOnQuitKey) == nil {
            self.restoreOnQuit = true
        } else {
            self.restoreOnQuit = d.bool(forKey: Self.restoreOnQuitKey)
        }

        self.restoreOnACUnplug = d.bool(forKey: Self.restoreOnUnplugKey)
        self.preventDisplaySleepWhenOpen = d.bool(forKey: Self.preventDisplaySleepKey)
    }

    // MARK: - Lifecycle

    func start() {
        syncFromSystem(announceExternalChange: false)
        previousOnACPower = powerSnapshot.isOnACPower
        Task {
            await refreshHelperStatus()
        }
        startPowerSourceObserver()

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncFromSystem(announceExternalChange: false)
                self?.evaluateFailSafes()
            }
        }
        pollTimer?.tolerance = 2.0
    }

    func shutdownSyncIfPossible() {
        stopTimersAndObservers()
        releaseAssertions()
        settingsController.close()
    }

    /// Called by `AppDelegate.applicationShouldTerminate` to guarantee normal sleep is restored cleanly.
    /// Returns `true` if termination can proceed immediately, or `false` if the user cancelled quit.
    func handleApplicationShouldTerminate() -> Bool {
        guard isActive && restoreOnQuit else {
            releaseAssertions()
            return true
        }

        // Fast silent path when passwordless helper is active
        if hasPasswordlessHelper {
            let ok = Self.runPasswordlessPmsetSync(disableSleep: false)
            if ok {
                isActive = false
                clearTimer()
                releaseAssertions()
                return true
            }
        }

        // Without the passwordless helper, warn the user so `SleepDisabled = 1` isn't left stuck on.
        let i18n = LanguageManager.shared
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = i18n.t(.sleepQuitAlertTitle)
        alert.informativeText = i18n.t(.sleepQuitAlertMessage)
        alert.addButton(withTitle: i18n.t(.sleepQuitRestoreBtn))
        alert.addButton(withTitle: i18n.t(.sleepQuitLeaveOnBtn))
        alert.addButton(withTitle: i18n.t(.cancel))

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            do {
                try Self.runAdminAppleScriptSync(shellCommand: "/usr/bin/pmset -a disablesleep 0")
                isActive = false
                clearTimer()
                releaseAssertions()
                return true
            } catch {
                // If user cancelled the admin dialog, keep the app open so they don't lose track.
                return false
            }
        case .alertSecondButtonReturn:
            releaseAssertions()
            return true
        default:
            return false
        }
    }

    func openSettings() {
        syncFromSystem(announceExternalChange: false)
        Task { await refreshHelperStatus() }
        settingsController.show(manager: self)
    }

    // MARK: - Public Toggle & Session Actions

    func toggle() {
        Task {
            if isActive {
                await disable(reason: nil)
            } else {
                await enable(duration: defaultDuration)
            }
        }
    }

    func enable(duration: SleepKeepAwakeDuration? = nil) async {
        guard !isBusy else { return }
        let chosenDuration = duration ?? defaultDuration

        // Pre-check low-battery guard before turning on (if on battery and already at/below threshold)
        syncFromSystem(announceExternalChange: false)
        if powerSnapshot.hasBattery && !powerSnapshot.isOnACPower,
           lowBatteryGuard != .off,
           powerSnapshot.batteryPercent <= lowBatteryGuard.rawValue {
            let msg = LanguageManager.shared.fmt(.sleepBlockedLowBatteryFmt, powerSnapshot.batteryPercent, lowBatteryGuard.rawValue)
            lastStatusError = msg
            onToast?(msg)
            return
        }

        isBusy = true
        lastStatusError = nil
        defer { isBusy = false }

        do {
            try await applyDisableSleepFlag(true)
            isActive = true
            activeDuration = chosenDuration
            configureTimer(for: chosenDuration)
            refreshAssertions()
            syncFromSystem(announceExternalChange: false)
            previousOnACPower = powerSnapshot.isOnACPower
            onStateChanged?()

            let i18n = LanguageManager.shared
            if chosenDuration == .indefinite {
                onToast?(i18n.t(.sleepEnabledToast))
            } else {
                onToast?(i18n.fmt(.sleepEnabledDurationToastFmt, chosenDuration.title))
            }
        } catch ClosedDisplayPrivilegeError.userCancelled {
            // Silent cancel when user dismisses Touch ID / password sheet
        } catch {
            lastStatusError = error.localizedDescription
            onToast?(LanguageManager.shared.fmt(.sleepFailedToastFmt, error.localizedDescription))
        }
    }

    func disable(reason: String? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        lastStatusError = nil
        defer { isBusy = false }

        do {
            try await applyDisableSleepFlag(false)
            isActive = false
            clearTimer()
            releaseAssertions()
            syncFromSystem(announceExternalChange: false)
            onStateChanged?()

            if let reason {
                onToast?(reason)
            } else {
                onToast?(LanguageManager.shared.t(.sleepDisabledToast))
            }
        } catch ClosedDisplayPrivilegeError.userCancelled {
            // Silent cancel
        } catch {
            lastStatusError = error.localizedDescription
            onToast?(LanguageManager.shared.fmt(.sleepFailedToastFmt, error.localizedDescription))
        }
    }

    /// Ensures Closed-Display Keep-Awake is active, then immediately locks the macOS screen
    /// so background & network services continue running safely behind the Lock Screen.
    func lockScreenAndKeepAwake() {
        Task {
            if !isActive {
                await enable(duration: defaultDuration)
            }
            guard isActive else { return }
            // Brief yield so menus/buttons finish dismissing cleanly before locking.
            try? await Task.sleep(nanoseconds: 140_000_000)
            Self.lockScreenNow()
        }
    }

    private nonisolated static func lockScreenNow() {
        typealias LockFn = @convention(c) () -> Void
        let loginFramework = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        if let handle = dlopen(loginFramework, RTLD_LAZY) {
            defer { dlclose(handle) }
            if let sym = dlsym(handle, "SACLockScreenImmediate") {
                let lockFn = unsafeBitCast(sym, to: LockFn.self)
                lockFn()
                return
            }
        }
        // Fallback: turn display off immediately (honors system lock-after-display-sleep setting).
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["displaysleepnow"]
        try? proc.run()
    }

    /// Updates the session duration while already active (or activates with that duration if inactive).
    func setSessionDuration(_ duration: SleepKeepAwakeDuration) {
        defaultDuration = duration
        if isActive {
            activeDuration = duration
            configureTimer(for: duration)
            onStateChanged?()
            let i18n = LanguageManager.shared
            if duration == .indefinite {
                onToast?(i18n.t(.sleepEnabledToast))
            } else {
                onToast?(i18n.fmt(.sleepEnabledDurationToastFmt, duration.title))
            }
        } else {
            Task {
                await enable(duration: duration)
            }
        }
    }

    // MARK: - Instant Passwordless Helper (Scoped /etc/sudoers.d rule)

    func refreshHelperStatus() async {
        let installed = await Task.detached(priority: .utility) {
            Self.probePasswordlessHelper()
        }.value
        if hasPasswordlessHelper != installed {
            hasPasswordlessHelper = installed
            onStateChanged?()
        }
    }

    func installPasswordlessHelper() async {
        guard !isBusy else { return }
        isBusy = true
        lastStatusError = nil
        defer { isBusy = false }

        let username = NSUserName()
        guard Self.isSafeUsername(username) else {
            let err = ClosedDisplayPrivilegeError.invalidUsername
            lastStatusError = err.localizedDescription
            onToast?(err.localizedDescription)
            return
        }

        // Strict, minimal sudoers drop-in: ONLY allows the current user to run exact
        // `/usr/bin/pmset -a disablesleep 1` and `/usr/bin/pmset -a disablesleep 0`.
        // Validated with `visudo -cf` BEFORE atomically moving into `/etc/sudoers.d/`.
        let ruleLine = "\(username) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0"
        let script = [
            "set -eu",
            "TMP=$(/usr/bin/mktemp /tmp/notchrelay-sudoers.XXXXXX)",
            "trap '/bin/rm -f \"$TMP\"' EXIT",
            "/usr/bin/printf '# Managed by NotchRelay — scoped closed-display sleep toggle only\\n%s\\n' '\(ruleLine)' > \"$TMP\"",
            "/bin/chmod 0440 \"$TMP\"",
            "/usr/sbin/chown root:wheel \"$TMP\"",
            "/usr/sbin/visudo -cf \"$TMP\" >/dev/null",
            "/bin/mkdir -p /etc/sudoers.d",
            "/bin/mv \"$TMP\" '\(Self.sudoersPath)'",
            "/bin/chmod 0440 '\(Self.sudoersPath)'",
            "/usr/sbin/chown root:wheel '\(Self.sudoersPath)'",
        ].joined(separator: " && ")

        do {
            try await Self.runAdminAppleScript(shellCommand: script)
            await refreshHelperStatus()
            if hasPasswordlessHelper {
                onToast?(LanguageManager.shared.t(.sleepHelperInstalledToast))
            } else {
                let msg = LanguageManager.shared.t(.sleepHelperVerifyFailedToast)
                lastStatusError = msg
                onToast?(msg)
            }
        } catch ClosedDisplayPrivilegeError.userCancelled {
            // Silent cancel
        } catch {
            lastStatusError = error.localizedDescription
            onToast?(LanguageManager.shared.fmt(.sleepFailedToastFmt, error.localizedDescription))
        }
    }

    func removePasswordlessHelper() async {
        guard !isBusy else { return }
        isBusy = true
        lastStatusError = nil
        defer { isBusy = false }

        let script = "rm -f '\(Self.sudoersPath)'"
        do {
            try await Self.runAdminAppleScript(shellCommand: script)
            await refreshHelperStatus()
            onToast?(LanguageManager.shared.t(.sleepHelperRemovedToast))
        } catch ClosedDisplayPrivilegeError.userCancelled {
            // Silent cancel
        } catch {
            lastStatusError = error.localizedDescription
            onToast?(LanguageManager.shared.fmt(.sleepFailedToastFmt, error.localizedDescription))
        }
    }

    // MARK: - Formatting

    var formattedRemainingTime: String? {
        guard let secs = remainingSeconds, secs > 0 else { return nil }
        let hours = secs / 3600
        let mins = (secs % 3600) / 60
        let remSecs = secs % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        }
        if mins > 0 {
            return String(format: "%dm %02ds", mins, remSecs)
        }
        return String(format: "%ds", remSecs)
    }

    // MARK: - System State Sync & Fail-Safes

    func syncFromSystem(announceExternalChange: Bool = false) {
        let snapshot = Self.readSystemPowerSnapshot()
        let prevActive = isActive
        powerSnapshot = snapshot

        if snapshot.sleepDisabled != isActive {
            isActive = snapshot.sleepDisabled
            if isActive {
                refreshAssertions()
            } else {
                clearTimer()
                releaseAssertions()
            }
            if prevActive != isActive {
                onStateChanged?()
                if announceExternalChange {
                    onToast?(isActive ? LanguageManager.shared.t(.sleepEnabledToast) : LanguageManager.shared.t(.sleepDisabledToast))
                }
            }
        }
    }

    private func evaluateFailSafes() {
        guard isActive, !isBusy, !isAutoRestoring else { return }

        // 1. Timer expiration check
        if let exp = expiresAt, Date() >= exp {
            triggerAutoRestore(reason: LanguageManager.shared.t(.sleepExpiredToast))
            return
        }

        // 2. Low-battery protection (on battery power only)
        if powerSnapshot.hasBattery && !powerSnapshot.isOnACPower,
           lowBatteryGuard != .off,
           powerSnapshot.batteryPercent <= lowBatteryGuard.rawValue {
            let msg = LanguageManager.shared.fmt(.sleepLowBatteryRestoredToastFmt, powerSnapshot.batteryPercent)
            triggerAutoRestore(reason: msg)
            return
        }

        // 3. Optional AC power disconnect protection
        if restoreOnACUnplug,
           powerSnapshot.hasBattery,
           previousOnACPower == true,
           !powerSnapshot.isOnACPower {
            triggerAutoRestore(reason: LanguageManager.shared.t(.sleepUnpluggedRestoredToast))
            return
        }
        previousOnACPower = powerSnapshot.isOnACPower
    }

    private func triggerAutoRestore(reason: String) {
        guard !isAutoRestoring else { return }
        isAutoRestoring = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isAutoRestoring = false }

            // Auto-restore tries passwordless helper silently first; avoids popping an auth modal while lid is closed.
            if self.hasPasswordlessHelper {
                let ok = await Task.detached(priority: .userInitiated) {
                    Self.runPasswordlessPmsetSync(disableSleep: false)
                }.value
                if ok {
                    self.isActive = false
                    self.clearTimer()
                    self.releaseAssertions()
                    self.syncFromSystem(announceExternalChange: false)
                    self.onStateChanged?()
                    self.onToast?(reason)
                    return
                }
            }

            // If passwordless helper isn't installed and lid is open, fall back to admin dialog.
            if !self.powerSnapshot.isLidClosed {
                await self.disable(reason: reason)
            } else {
                // Lid is closed without passwordless helper — clear timer so we don't spin, and warn once on wake.
                self.clearTimer()
                self.lastStatusError = LanguageManager.shared.t(.sleepHelperNeededForAutoRestore)
            }
        }
    }

    // MARK: - Countdown Timer

    private func configureTimer(for duration: SleepKeepAwakeDuration) {
        clearTimer()
        guard let interval = duration.timeInterval else { return }
        let target = Date().addingTimeInterval(interval)
        expiresAt = target
        remainingSeconds = max(1, Int(ceil(interval)))

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let exp = self.expiresAt else { return }
                let left = Int(ceil(exp.timeIntervalSinceNow))
                if left <= 0 {
                    self.remainingSeconds = 0
                    self.evaluateFailSafes()
                } else {
                    self.remainingSeconds = left
                }
            }
        }
        countdownTimer?.tolerance = 0.25
    }

    private func clearTimer() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        expiresAt = nil
        remainingSeconds = nil
    }

    private func stopTimersAndObservers() {
        pollTimer?.invalidate()
        pollTimer = nil
        clearTimer()
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            powerRunLoopSource = nil
        }
    }

    // MARK: - IOKit Power Source Observer

    private func startPowerSourceObserver() {
        if let existing = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), existing, .defaultMode)
            powerRunLoopSource = nil
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let manager = Unmanaged<ClosedDisplaySleepManager>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                let prevAC = manager.powerSnapshot.isOnACPower
                manager.previousOnACPower = prevAC
                manager.syncFromSystem(announceExternalChange: false)
                manager.evaluateFailSafes()
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerRunLoopSource = source
        }
    }

    // MARK: - Companion IOPMAssertions

    private func refreshAssertions() {
        releaseAssertions()

        let reason = "NotchRelay Closed-Display Keep-Awake" as CFString
        var sysID: IOPMAssertionID = 0
        let sysRes = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &sysID
        )
        if sysRes == kIOReturnSuccess {
            systemAssertionID = sysID
        }

        if preventDisplaySleepWhenOpen {
            var dispID: IOPMAssertionID = 0
            let dispRes = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &dispID
            )
            if dispRes == kIOReturnSuccess {
                displayAssertionID = dispID
            }
        }
    }

    private func releaseAssertions() {
        if systemAssertionID != 0 {
            IOPMAssertionRelease(systemAssertionID)
            systemAssertionID = 0
        }
        if displayAssertionID != 0 {
            IOPMAssertionRelease(displayAssertionID)
            displayAssertionID = 0
        }
    }

    // MARK: - Privilege Execution

    private func applyDisableSleepFlag(_ disable: Bool) async throws {
        // Always prefer the instant passwordless helper if installed.
        if hasPasswordlessHelper {
            let ok = await Task.detached(priority: .userInitiated) {
                Self.runPasswordlessPmsetSync(disableSleep: disable)
            }.value
            if ok {
                return
            }
            // Rule may have been removed externally — refresh status and fall through to admin dialog.
            await refreshHelperStatus()
        }

        let value = disable ? "1" : "0"
        try await Self.runAdminAppleScript(shellCommand: "/usr/bin/pmset -a disablesleep \(value)")
    }

    private nonisolated static func probePasswordlessHelper() -> Bool {
        // `/etc/sudoers.d` is mode 0750 (root:wheel), so probing directly via non-interactive
        // `sudo -n -l` reliably verifies whether the exact scoped pmset commands are permitted.
        checkSudoListAllowsPmset()
    }

    private nonisolated static func checkSudoListAllowsPmset() -> Bool {
        for flag in ["1", "0"] {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            proc.arguments = ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", flag]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus != 0 {
                    return false
                }
            } catch {
                return false
            }
        }
        return true
    }

    private nonisolated static func runPasswordlessPmsetSync(disableSleep: Bool) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        proc.arguments = ["-n", "/usr/bin/pmset", "-a", "disablesleep", disableSleep ? "1" : "0"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private nonisolated static func runAdminAppleScript(shellCommand: String) async throws {
        try await Task.detached(priority: .userInitiated) {
            try Self.runAdminAppleScriptSync(shellCommand: shellCommand)
        }.value
    }

    private nonisolated static func runAdminAppleScriptSync(shellCommand: String) throws {
        // Escape backslashes and double quotes for AppleScript string literal
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        try proc.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        if proc.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if errText.contains("-128") || errText.lowercased().contains("user canceled") || errText.lowercased().contains("user cancelled") {
                throw ClosedDisplayPrivilegeError.userCancelled
            }
            throw ClosedDisplayPrivilegeError.commandFailed(errText)
        }
    }

    private nonisolated static func isSafeUsername(_ username: String) -> Bool {
        guard !username.isEmpty, username.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return username.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    // MARK: - Direct IOKit Hardware / Power Reader

    nonisolated static func readSystemPowerSnapshot() -> SystemPowerSnapshot {
        var snapshot = SystemPowerSnapshot()

        // 1. Read kernel `SleepDisabled` & `AppleClamshellState` from `IOPMrootDomain`
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let prop = IORegistryEntryCreateCFProperty(service, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool {
                snapshot.sleepDisabled = prop
            }
            if let lid = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool {
                snapshot.isLidClosed = lid
            }
        }

        // 2. Read battery & AC power state via IOKit Power Sources
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                if let type = desc[kIOPSTypeKey as String] as? String,
                   type == (kIOPSInternalBatteryType as String) {
                    snapshot.hasBattery = true
                    let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 100
                    let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
                    snapshot.batteryPercent = min(100, max(0, Int(round(Double(current) * 100.0 / Double(maxCap)))))
                    let state = desc[kIOPSPowerSourceStateKey as String] as? String
                    snapshot.isOnACPower = (state == (kIOPSACPowerValue as String))
                    break
                }
            }
        }

        return snapshot
    }
}
