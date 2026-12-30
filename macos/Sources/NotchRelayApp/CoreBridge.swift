import AppKit
import Darwin
import Foundation
import SwiftUI

@MainActor
final class CoreBridge: ObservableObject {
    private static let displayModeKey = "notchrelay.quotaDisplayMode"
    private static let pinnedIslandAgentKey = "notchrelay.pinnedIslandAgent"

    @Published var report: UsageReport?
    @Published var providers: [ProviderStatus] = []
    @Published var recentSessions: [SessionMeta] = []
    @Published var handoffPreview: HandoffBundle?
    @Published var isRefreshing = false
    @Published var isProbingProviders = false
    @Published var isLoadingSessions = false
    @Published var isDistillingPreview = false
    @Published var activeLoginAgent: AgentKind?
    @Published var loginAuthURL: URL?
    @Published var lastError: String?
    @Published var toastMessage: String?
    @Published var screenshotShortcutLabel: String? = "⌥A"
    @Published var isClosedDisplayAwake: Bool = false
    @Published var isClosedDisplayBusy: Bool = false
    @Published var closedDisplayRemainingLabel: String? = nil
    @Published var closedDisplayBatteryPercent: Int? = nil
    @Published var closedDisplayOnAC: Bool = true
    @Published var demoMode: Bool = ProcessInfo.processInfo.environment["NOTCHRELAY_DEMO"] == "1" {
        didSet {
            Task { await refresh() }
        }
    }
    @Published var windowDuration = "5h" {
        didSet {
            Task { await refresh() }
        }
    }
    @Published var launchInTerminal: Bool = UserDefaults.standard.bool(forKey: "notchrelay.launchInTerminal") {
        didSet {
            UserDefaults.standard.set(launchInTerminal, forKey: "notchrelay.launchInTerminal")
        }
    }
    @Published var quotaDisplayMode: QuotaDisplayMode = {
        if let raw = UserDefaults.standard.string(forKey: CoreBridge.displayModeKey),
           let mode = QuotaDisplayMode(rawValue: raw) {
            return mode
        }
        return .remaining
    }() {
        didSet {
            UserDefaults.standard.set(quotaDisplayMode.rawValue, forKey: Self.displayModeKey)
        }
    }
    /// Optional user-chosen agent pinned to the collapsed/minimal Dynamic Island gauge.
    /// `nil` means Auto (follow the most recently active session).
    @Published var pinnedIslandAgent: AgentKind? = {
        guard let raw = UserDefaults.standard.string(forKey: CoreBridge.pinnedIslandAgentKey),
              !raw.isEmpty else {
            return nil
        }
        return AgentKind(rawValue: raw)
    }() {
        didSet {
            if let pinnedIslandAgent {
                UserDefaults.standard.set(pinnedIslandAgent.rawValue, forKey: Self.pinnedIslandAgentKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pinnedIslandAgentKey)
            }
        }
    }
    /// User-chosen source agent in Quick Handoff (`nil` follows the most recently active or inspected agent).
    @Published var selectedHandoffSource: AgentKind?

    func resolvedHandoffSource(preferred: AgentKind? = nil, available: [AgentKind]) -> AgentKind {
        if let chosen = selectedHandoffSource, available.contains(chosen) {
            return chosen
        }
        if let preferred, available.contains(preferred) {
            return preferred
        }
        if let active = report?.activeSession?.agent, available.contains(active) {
            return active
        }
        return available.first ?? .agy
    }

    func resolvedIslandAgent(from availableAgents: [UsageSummary]) -> AgentKind {
        if let pinned = pinnedIslandAgent,
           availableAgents.contains(where: { $0.agent == pinned }) {
            return pinned
        }
        if let sessionAgent = report?.activeSession?.agent,
           availableAgents.contains(where: { $0.agent == sessionAgent }) {
            return sessionAgent
        }
        return availableAgents.first?.agent ?? .agy
    }

    func togglePinnedIslandAgent(_ agent: AgentKind) {
        if pinnedIslandAgent == agent {
            pinnedIslandAgent = nil
            showToast("Dynamic Island: Auto (follow active)")
        } else {
            pinnedIslandAgent = agent
            showToast("Dynamic Island: Pinned \(agent.shortLabel)")
        }
    }

    func setPinnedIslandAgent(_ agent: AgentKind?) {
        pinnedIslandAgent = agent
        if let agent {
            showToast("Dynamic Island: Pinned \(agent.shortLabel)")
        } else {
            showToast("Dynamic Island: Auto (follow active)")
        }
    }

    var onOpenConnections: (() -> Void)?
    var onOpenHandoffStudio: ((AgentKind?, AgentKind?) -> Void)?
    var onTriggerScreenshot: (() -> Void)?
    var onOpenScreenshotSettings: (() -> Void)?
    var onToggleClosedDisplaySleep: (() -> Void)?
    var onOpenClosedDisplaySettings: (() -> Void)?
    var onSetClosedDisplayDuration: ((SleepKeepAwakeDuration) -> Void)?
    var onLockScreenAndKeepAwake: (() -> Void)?

    /// Suggests a 1-click relay when any active agent's 5h remaining quota drops to <= 15%
    /// while another connected agent has >= 30% remaining.
    var lowQuotaRelaySuggestion: (source: UsageSummary, target: UsageSummary)? {
        let active = (report?.agents ?? []).filter(\.hasActiveQuota)
        guard active.count >= 2 else { return nil }
        let lowSource = active.first { summary in
            let used = summary.rateLimitPrimary?.usedPercent ?? summary.budgetUsedPercent
            return used >= 85.0
        }
        guard let source = lowSource else { return nil }
        let bestTarget = active
            .filter { $0.agent != source.agent }
            .max { a, b in
                let aRem = 100.0 - (a.rateLimitPrimary?.usedPercent ?? a.budgetUsedPercent)
                let bRem = 100.0 - (b.rateLimitPrimary?.usedPercent ?? b.budgetUsedPercent)
                return aRem < bRem
            }
        guard let target = bestTarget else { return nil }
        let targetRem = 100.0 - (target.rateLimitPrimary?.usedPercent ?? target.budgetUsedPercent)
        guard targetRem >= 30.0 else { return nil }
        return (source, target)
    }

    private var pollTimer: Timer?
    private var toastDismissTask: Task<Void, Never>?
    private var pendingRefresh = false
    private var loginProcess: Process?
    private var loginTask: Task<Void, Never>?

    init() {
        startPolling()
    }

    deinit {
        pollTimer?.invalidate()
    }

    func startPolling() {
        pollTimer?.invalidate()
        Task { await refresh() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.refresh()
            }
        }
    }

    func refresh(forceRefresh: Bool = false) async {
        if isRefreshing {
            pendingRefresh = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if pendingRefresh {
                pendingRefresh = false
                Task { await self.refresh() }
            }
        }

        guard let binary = Self.resolveBinaryPath() else {
            lastError = "notchrelay CLI not found. Run `make app` or install notchrelay."
            return
        }

        let requestedWindow = windowDuration
        let requestedDemo = demoMode
        var args = ["usage", "--window", requestedWindow, "--json"]
        if requestedDemo {
            args.append("--demo")
        } else if forceRefresh {
            args.append("--refresh")
        }

        do {
            let output = try await Self.runProcess(executable: binary, arguments: args)
            let decoded = try Formatters.makeJSONDecoder().decode(UsageReport.self, from: output)
            self.report = decoded
            self.lastError = nil
        } catch {
            self.lastError = error.localizedDescription
        }
    }

    func refreshProviders(forceRefresh: Bool = false) async {
        guard !isProbingProviders else { return }
        isProbingProviders = true
        defer { isProbingProviders = false }

        guard let binary = Self.resolveBinaryPath() else {
            lastError = "notchrelay CLI not found."
            return
        }

        var args = ["providers", "--json"]
        if forceRefresh {
            args.append("--refresh")
        }

        do {
            let output = try await Self.runProcess(executable: binary, arguments: args)
            let decoded = try Formatters.makeJSONDecoder().decode(ProvidersReport.self, from: output)
            self.providers = decoded.providers
            await refresh(forceRefresh: false)
        } catch {
            showToast("Probe failed: \(error.localizedDescription)")
        }
    }

    func launchLogin(for provider: ProviderStatus) {
        cancelLogin(silent: true)

        guard let binary = (provider.binaryPath?.isEmpty == false ? provider.binaryPath : nil)
            ?? Self.resolveProviderBinary(provider.agent) else {
            showToast("\(provider.displayName) CLI not found — install it first")
            return
        }

        let args: [String]
        switch provider.agent {
        case .agy:
            args = ["login"]
        case .codex:
            args = ["login"]
        case .claude:
            args = ["auth", "login", "--claudeai"]
        }

        activeLoginAgent = provider.agent
        loginAuthURL = nil
        showToast("Opening browser for \(provider.displayName) sign-in…")

        let agent = provider.agent
        let displayName = provider.displayName

        loginTask = Task { [weak self] in
            guard let self else { return }
            let exitCode = await Self.runInteractiveLoginInBackground(
                executable: binary,
                arguments: args,
                onProcessStarted: { [weak self] proc in
                    Task { @MainActor [weak self] in
                        self?.loginProcess = proc
                    }
                },
                onURLDetected: { [weak self] url in
                    Task { @MainActor [weak self] in
                        guard let self, self.activeLoginAgent == agent else { return }
                        if self.loginAuthURL == nil {
                            self.loginAuthURL = url
                        }
                    }
                }
            )

            guard !Task.isCancelled else { return }
            if self.activeLoginAgent == agent {
                self.activeLoginAgent = nil
                self.loginAuthURL = nil
                self.loginProcess = nil
            }

            if exitCode == 0 {
                self.showToast("Signed in to \(displayName) — syncing live quota…")
                await self.refreshProviders(forceRefresh: true)
                await self.refresh(forceRefresh: true)
            } else {
                await self.refreshProviders(forceRefresh: true)
                let nowAuth = self.providers.first(where: { $0.agent == agent })?.authenticated ?? false
                if nowAuth {
                    self.showToast("Connected \(displayName)!")
                } else {
                    self.showToast("\(displayName) sign-in did not complete")
                }
            }
        }
    }

    func cancelLogin(silent: Bool = false) {
        let wasAgent = activeLoginAgent
        loginTask?.cancel()
        loginTask = nil
        if let proc = loginProcess, proc.isRunning {
            proc.terminate()
        }
        loginProcess = nil
        activeLoginAgent = nil
        loginAuthURL = nil
        if !silent, let wasAgent {
            showToast("Cancelled \(wasAgent.displayName) sign-in")
        }
    }

    func openCapturedLoginURL() {
        guard let url = loginAuthURL else { return }
        NSWorkspace.shared.open(url)
    }

    private nonisolated static func resolveProviderBinary(_ kind: AgentKind) -> String? {
        let name = kind.rawValue
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.npm-global/bin/\(name)",
            "\(home)/go/bin/\(name)",
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Runs an official OAuth login CLI silently inside a background POSIX PTY so the CLI
    /// launches the user's default browser cleanly without ever opening a Terminal window.
    private nonisolated static func runInteractiveLoginInBackground(
        executable: String,
        arguments: [String],
        onProcessStarted: @escaping @Sendable (Process) -> Void,
        onURLDetected: @escaping @Sendable (URL) -> Void
    ) async -> Int32 {
        await Task.detached(priority: .userInitiated) {
            var masterFD: Int32 = -1
            var slaveFD: Int32 = -1
            let hasPTY = (Darwin.openpty(&masterFD, &slaveFD, nil, nil, nil) == 0)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var env = ProcessInfo.processInfo.environment
            let extraPaths = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            if let existing = env["PATH"], !existing.isEmpty {
                env["PATH"] = "\(extraPaths):\(existing)"
            } else {
                env["PATH"] = extraPaths
            }
            env["TERM"] = "xterm-256color"
            process.environment = env

            var masterHandle: FileHandle?
            var slaveHandle: FileHandle?
            var pipeOut: Pipe?

            if hasPTY {
                masterHandle = FileHandle(fileDescriptor: masterFD, closeOnDealloc: true)
                slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
                process.standardInput = slaveHandle
                process.standardOutput = slaveHandle
                process.standardError = slaveHandle
            } else {
                let pipe = Pipe()
                pipeOut = pipe
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = pipe
                process.standardError = pipe
            }

            do {
                try process.run()
            } catch {
                return Int32(-1)
            }
            onProcessStarted(process)

            // Close parent's copy of slave FD so master reads EOF cleanly when child exits.
            if let sh = slaveHandle {
                try? sh.close()
            }

            let readHandle = masterHandle ?? pipeOut?.fileHandleForReading
            if let readHandle {
                DispatchQueue.global(qos: .utility).async {
                    var buffer = ""
                    while true {
                        let data = readHandle.availableData
                        if data.isEmpty { break }
                        if let chunk = String(data: data, encoding: .utf8) {
                            buffer.append(chunk)
                            if buffer.count > 16_384 {
                                buffer = String(buffer.suffix(8_192))
                            }
                            if let url = Self.extractAuthURL(from: buffer) {
                                onURLDetected(url)
                            }
                        }
                    }
                }
            }

            // 3-minute safety timeout so abandoned browser sign-ins never leak a background process.
            let timeoutItem = DispatchWorkItem { [weak process] in
                if let p = process, p.isRunning {
                    p.terminate()
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 180, execute: timeoutItem)

            process.waitUntilExit()
            timeoutItem.cancel()
            if let mh = masterHandle {
                try? mh.close()
            }
            return process.terminationStatus
        }.value
    }

    private nonisolated static func extractAuthURL(from raw: String) -> URL? {
        // Strip ANSI escape sequences before matching https:// URLs.
        let cleaned = raw.replacingOccurrences(
            of: #"\u{001B}\[[0-9;?]*[ -/]*[@-~]"#,
            with: "",
            options: .regularExpression
        )
        guard let regex = try? NSRegularExpression(pattern: #"https://[^\s"'<>)\]]+"#) else {
            return nil
        }
        let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
        for match in regex.matches(in: cleaned, range: range) {
            if let swiftRange = Range(match.range, in: cleaned) {
                let candidate = String(cleaned[swiftRange]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
                if let url = URL(string: candidate),
                   let host = url.host?.lowercased(),
                   !host.contains("docs") {
                    return url
                }
            }
        }
        return nil
    }

    func copyInstallCommand(for provider: ProviderStatus) {
        let cmd = provider.installCommand ?? ""
        guard !cmd.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        showToast("Copied \(provider.displayName) install command")
    }

    func openWorkspace(_ rawPath: String?, copyOnly: Bool = false) {
        guard let rawPath, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("No workspace path recorded for this session")
            return
        }
        let expanded = (rawPath as NSString).expandingTildeInPath
        let fm = FileManager.default

        if copyOnly || !fm.fileExists(atPath: expanded) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(expanded, forType: .string)
            let label = copyOnly ? "Copied path" : "Copied workspace path (not on disk)"
            showToast("\(label): \(Formatters.shortWorkspace(expanded))")
            return
        }

        let url = URL(fileURLWithPath: expanded)
        if NSWorkspace.shared.open(url) {
            showToast("Opened \(url.lastPathComponent) in Finder")
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(expanded, forType: .string)
            showToast("Copied path: \(Formatters.shortWorkspace(expanded))")
        }
    }

    func loadRecentSessions(agent: AgentKind? = nil, limit: Int = 18) async {
        isLoadingSessions = true
        defer { isLoadingSessions = false }

        guard let binary = Self.resolveBinaryPath() else { return }
        var args = ["ls", "--limit", "\(limit)", "--json"]
        if let agent {
            args += ["--agent", agent.rawValue]
        }
        if demoMode {
            args.append("--demo")
        }

        do {
            let output = try await Self.runProcess(executable: binary, arguments: args)
            let decoded = try Formatters.makeJSONDecoder().decode([SessionMeta].self, from: output)
            self.recentSessions = decoded
        } catch {
            self.recentSessions = []
        }
    }

    func loadHandoffPreview(from source: AgentKind, to target: AgentKind, sessionID: String?, note: String) async {
        isDistillingPreview = true
        defer { isDistillingPreview = false }

        if demoMode {
            let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let noteBlock = trimmedNote.isEmpty ? "" : "\n## Priority Handoff Note from User\n> \(trimmedNote)\n"
            let md = """
            # NotchRelay Context Handoff (\(source.displayName) -> \(target.displayName))

            ## 1. Session Metadata
            - **Source Agent**: \(source.displayName) (`\(source.rawValue)`)
            - **Session ID**: `\(sessionID ?? "demo-session")`
            - **Workspace**: `~/projects/NotchRelay`
            \(noteBlock)
            ## 2. Active Task & Recent Requests
            - **Current Focus**: Demo handoff bundle preview.

            ## 5. Handoff Instruction
            Continue directly from the current focus and workspace state above.
            """
            self.handoffPreview = HandoffBundle(
                sourceAgent: source,
                targetAgent: target,
                sessionID: sessionID ?? "demo-session",
                workspace: "~/projects/NotchRelay",
                gitBranch: "main",
                gitRecentCommits: nil,
                gitStatus: nil,
                gitDiffStat: nil,
                goal: "Demo session",
                currentFocus: "Demo handoff bundle preview.",
                userNote: trimmedNote.isEmpty ? nil : trimmedNote,
                touchedFiles: nil,
                markdown: md,
                generatedAt: Date()
            )
            return
        }

        guard let binary = Self.resolveBinaryPath() else {
            self.handoffPreview = nil
            return
        }

        var args = [
            "handoff",
            "--from", source.rawValue,
            "--to", target.rawValue,
            "--clipboard=false",
            "--json"
        ]
        if let sessionID, !sessionID.isEmpty {
            args += ["--session", sessionID]
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            args += ["--note", trimmedNote]
        }

        do {
            let output = try await Self.runProcess(executable: binary, arguments: args)
            let decoded = try Formatters.makeJSONDecoder().decode(HandoffJSONResponse.self, from: output)
            self.handoffPreview = decoded.bundle
        } catch {
            self.handoffPreview = nil
        }
    }

    func triggerHandoff(
        from source: AgentKind?,
        to target: AgentKind?,
        sessionID: String? = nil,
        note: String? = nil,
        openTerminalOverride: Bool? = nil,
        writeFile: Bool = false
    ) async {
        let shouldOpenTerminal = (openTerminalOverride ?? launchInTerminal) && (target == .codex || target == .claude)

        if demoMode {
            let fromName = source?.displayName ?? report?.activeSession?.agent.displayName ?? "Antigravity"
            let toName = target?.displayName ?? "Clipboard"
            let sample = handoffPreview?.markdown ?? """
            # NotchRelay Context Handoff (\(fromName) -> \(toName))

            ## Goal
            Demo handoff bundle copied from NotchRelay Dynamic Island.

            ## Handoff Instruction
            Continue directly from the state above without re-doing completed steps.
            """
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(sample, forType: .string)
            if shouldOpenTerminal, let target {
                showToast("Demo: copied & would launch \(target.shortLabel) in Terminal")
            } else {
                showToast("Copied demo handoff: \(source?.shortLabel ?? "Active") → \(target?.shortLabel ?? "Clipboard")")
            }
            return
        }

        guard let binary = Self.resolveBinaryPath() else {
            showToast("notchrelay binary not found")
            return
        }

        var args = ["handoff", "--clipboard=true"]
        if let source {
            args += ["--from", source.rawValue]
        }
        if let target {
            args += ["--to", target.rawValue]
        }
        if let sessionID, !sessionID.isEmpty {
            args += ["--session", sessionID]
        }
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            args += ["--note", note]
        }
        if writeFile {
            args.append("--write-file")
        }
        if shouldOpenTerminal {
            args += ["--open-terminal", "--terminal", "auto"]
        }

        do {
            _ = try await Self.runProcess(executable: binary, arguments: args)
            if shouldOpenTerminal, let target {
                showToast("Launched \(target.shortLabel) in Terminal (+ copied to clipboard)")
            } else if writeFile {
                showToast("Wrote .notchrelay-handoff.md (+ copied to clipboard)")
            } else if let source, let target {
                showToast("Copied \(source.shortLabel) → \(target.shortLabel) handoff")
            } else {
                showToast("Copied active session handoff to clipboard")
            }
        } catch {
            showToast("Handoff failed: \(error.localizedDescription)")
        }
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    self?.toastMessage = nil
                }
            }
        }
    }

    nonisolated static func resolveBinaryPath() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []

        if let envBin = ProcessInfo.processInfo.environment["NOTCHRELAY_BIN"], !envBin.isEmpty {
            candidates.append(envBin)
        }
        if let resPath = Bundle.main.resourcePath {
            candidates.append((resPath as NSString).appendingPathComponent("notchrelay"))
        }
        if let execPath = Bundle.main.executablePath {
            let execDir = (execPath as NSString).deletingLastPathComponent
            candidates.append((execDir as NSString).appendingPathComponent("notchrelay"))
        }

        let cwd = fm.currentDirectoryPath
        candidates.append((cwd as NSString).appendingPathComponent("dist/notchrelay"))
        candidates.append((cwd as NSString).appendingPathComponent("../dist/notchrelay"))

        let home = fm.homeDirectoryForCurrentUser.path
        candidates.append("\(home)/go/bin/notchrelay")
        candidates.append("/opt/homebrew/bin/notchrelay")
        candidates.append("/usr/local/bin/notchrelay")

        for path in candidates {
            let standardized = (path as NSString).standardizingPath
            if fm.isExecutableFile(atPath: standardized) {
                return standardized
            }
        }
        return nil
    }

    private nonisolated static func runProcess(executable: String, arguments: [String]) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()
            let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw NSError(
                    domain: "NotchRelay.CoreBridge",
                    code: Int(process.terminationStatus),
                    userInfo: [NSLocalizedDescriptionKey: errText?.isEmpty == false ? errText! : "CLI exited with status \(process.terminationStatus)"]
                )
            }
            return outData
        }.value
    }
}
