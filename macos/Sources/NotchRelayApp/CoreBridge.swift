import AppKit
import Foundation
import SwiftUI

@MainActor
final class CoreBridge: ObservableObject {
    private static let displayModeKey = "notchrelay.quotaDisplayMode"

    @Published var report: UsageReport?
    @Published var providers: [ProviderStatus] = []
    @Published var isRefreshing = false
    @Published var isProbingProviders = false
    @Published var lastError: String?
    @Published var toastMessage: String?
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

    var onOpenConnections: (() -> Void)?

    private var pollTimer: Timer?
    private var toastDismissTask: Task<Void, Never>?
    private var pendingRefresh = false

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
        let cmd = (provider.loginCommand?.isEmpty == false ? provider.loginCommand! : "\(provider.agent.rawValue) login")
        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            try? proc.run()
            proc.waitUntilExit()
        }
        showToast("Opened Terminal for \(provider.displayName) login — click Re-scan after signing in")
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

    func triggerHandoff(from source: AgentKind?, to target: AgentKind?, openTerminalOverride: Bool? = nil) async {
        let shouldOpenTerminal = (openTerminalOverride ?? launchInTerminal) && (target == .codex || target == .claude)

        if demoMode {
            let fromName = source?.displayName ?? report?.activeSession?.agent.displayName ?? "Antigravity"
            let toName = target?.displayName ?? "Clipboard"
            let sample = """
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
        if shouldOpenTerminal {
            args += ["--open-terminal", "--terminal", "auto"]
        }

        do {
            _ = try await Self.runProcess(executable: binary, arguments: args)
            if shouldOpenTerminal, let target {
                showToast("Launched \(target.shortLabel) in Terminal (+ copied)")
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
