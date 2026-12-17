import AppKit
import Foundation
import SwiftUI

@MainActor
final class CoreBridge: ObservableObject {
    @Published var report: UsageReport?
    @Published var isRefreshing = false
    @Published var lastError: String?
    @Published var toastMessage: String?
    @Published var demoMode = false {
        didSet {
            Task { await refresh() }
        }
    }
    @Published var windowDuration = "5h" {
        didSet {
            Task { await refresh() }
        }
    }

    private var pollTimer: Timer?
    private var toastDismissTask: Task<Void, Never>?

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

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        guard let binary = Self.resolveBinaryPath() else {
            lastError = "notchrelay CLI not found. Run `make app` or install notchrelay."
            return
        }

        var args = ["usage", "--window", windowDuration, "--json"]
        if demoMode {
            args.append("--demo")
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

    func triggerHandoff(from source: AgentKind?, to target: AgentKind?) async {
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
            showToast("Copied demo handoff: \(source?.shortLabel ?? "Active") → \(target?.shortLabel ?? "Clipboard")")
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

        do {
            _ = try await Self.runProcess(executable: binary, arguments: args)
            if let source, let target {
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
