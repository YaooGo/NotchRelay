import AppKit
import Foundation

#if NOTCHRELAY_NATIVE_ISLAND
import ActivityKit
import NotchRelayIslandKit
#endif

/// Bridges NotchRelay's live Go Core usage reports into macOS 27.3's native system
/// Dynamic Island (`ActivityKit` + `NotchRelayLiveExtension.appex`).
///
/// Compiled as a lightweight no-op stub when building on macOS 14–26 SDKs (e.g. `macos-15` CI),
/// and automatically activated on macOS 27.3+ when `NotchRelayLiveExtension.appex` is bundled.
@MainActor
final class NativeDynamicIslandBridge {
    static let shared = NativeDynamicIslandBridge()

    private init() {}

    /// True only when running on macOS 27.3+ with the native Live Activity extension bundled
    /// and Live Activities enabled by the system.
    var isSupported: Bool {
        #if NOTCHRELAY_NATIVE_ISLAND
        if #available(macOS 27.3, *) {
            return ActivityAuthorizationInfo().areActivitiesEnabled
        }
        #endif
        return false
    }

    #if NOTCHRELAY_NATIVE_ISLAND
    private var activeActivityRef: Any?
    private var lastEncodedState: Data?
    private var bootstrapWindow: NSWindow?
    private var isRequestInFlight = false
    #endif

    func sync(
        report: UsageReport?,
        windowDuration: String,
        demoMode: Bool,
        displayMode: QuotaDisplayMode = .remaining,
        skyHour: Double = CircadianSkyPalette.currentLocalHour(),
        pinnedAgent: AgentKind? = nil
    ) {
        #if NOTCHRELAY_NATIVE_ISLAND
        guard #available(macOS 27.3, *) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let availableAgents = (report?.agents ?? []).filter(\.hasActiveQuota)
        let activeAgent: AgentKind = {
            if let pinned = pinnedAgent,
               availableAgents.contains(where: { $0.agent == pinned }) {
                return pinned
            }
            if let sessionAgent = report?.activeSession?.agent,
               availableAgents.contains(where: { $0.agent == sessionAgent }) {
                return sessionAgent
            }
            return availableAgents.first?.agent ?? .agy
        }()

        let activeSummary = availableAgents.first(where: { $0.agent == activeAgent }) ?? availableAgents.first
        let rawUsed = activeSummary?.rateLimitPrimary?.usedPercent ?? activeSummary?.budgetUsedPercent ?? 0
        let activePct = Int(round(displayMode.displayPercent(usedPercent: rawUsed)))
        let activeWarn = displayMode.isWarning(usedPercent: rawUsed)
        let activeSecPct: Int? = activeSummary?.rateLimitSecondary.map {
            Int(round(displayMode.displayPercent(usedPercent: $0.usedPercent)))
        }
        let activeSecWarn = activeSummary?.rateLimitSecondary.map {
            displayMode.isWarning(usedPercent: $0.usedPercent)
        } ?? false

        let workspaceName: String = {
            if let ws = report?.activeSession?.workspace, !ws.isEmpty {
                return (ws as NSString).lastPathComponent
            }
            if let ws = activeSummary?.latestSession?.workspace, !ws.isEmpty {
                return (ws as NSString).lastPathComponent
            }
            return ""
        }()

        let entries = GaugeEntry.build(
            from: availableAgents,
            windowLabel: windowDuration,
            displayMode: displayMode
        )
        let gauges = entries.prefix(4).map { entry in
            NotchRelayIslandGauge(
                id: entry.id,
                agentRaw: entry.agent.rawValue,
                title: entry.label.replacingOccurrences(of: " ", with: " · "),
                subtitle: entry.subtitle,
                percent: Int(round(min(max(entry.percent, 0), 100))),
                isSecondary: entry.isSecondaryWindow,
                isWarning: entry.isWarning,
                secondaryPercent: entry.secondaryPercent.map { Int(round(min(max($0, 0), 100))) },
                secondaryIsWarning: entry.secondaryIsWarning,
                secondaryLabel: entry.secondaryLabel
            )
        }

        let state = NotchRelayIslandAttributes.ContentState(
            windowLabel: windowDuration,
            workspace: workspaceName,
            activeAgentRaw: activeAgent.rawValue,
            activePercent: activePct,
            activeIsWarning: activeWarn,
            activeSecondaryPercent: activeSecPct,
            activeSecondaryIsWarning: activeSecWarn,
            showsRemaining: displayMode == .remaining,
            demoMode: demoMode,
            skyHour: (skyHour * 4.0).rounded() / 4.0,
            gauges: Array(gauges)
        )

        let encoded = try? JSONEncoder().encode(state)
        let existing = (activeActivityRef as? Activity<NotchRelayIslandAttributes>)
            ?? Activity<NotchRelayIslandAttributes>.activities.first

        if let existing, existing.activityState == .active {
            guard encoded != lastEncodedState else { return }
            lastEncodedState = encoded
            activeActivityRef = existing
            Task {
                await existing.update(ActivityContent(state: state, staleDate: nil))
            }
            return
        }

        // End any stale non-active instances before requesting a clean Live Activity.
        for stale in Activity<NotchRelayIslandAttributes>.activities {
            Task { await stale.end(nil, dismissalPolicy: .immediate) }
        }

        // macOS 27.3 `liveactivitiesd` requires the requesting app to be foreground (with a key
        // window) at the moment `Activity.request(...)` is called. Subsequent `.update(...)`
        // calls work purely in the background as an accessory menu bar app.
        guard !isRequestInFlight else { return }
        isRequestInFlight = true
        beginForegroundActivityRequest(state: state, encoded: encoded)
        #endif
    }

    #if NOTCHRELAY_NATIVE_ISLAND
    @available(macOS 27.3, *)
    private func beginForegroundActivityRequest(
        state: NotchRelayIslandAttributes.ContentState,
        encoded: Data?
    ) {
        let prevApp = NSWorkspace.shared.frontmostApplication
        let helper = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 2, height: 2),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        helper.isOpaque = false
        helper.backgroundColor = .clear
        helper.alphaValue = 0.0
        helper.level = .floating
        helper.ignoresMouseEvents = true
        helper.isReleasedWhenClosed = false
        self.bootstrapWindow = helper

        NSApp.setActivationPolicy(.regular)
        helper.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        attemptRequest(state: state, encoded: encoded, attempt: 0, previousApp: prevApp)
    }

    @available(macOS 27.3, *)
    private func attemptRequest(
        state: NotchRelayIslandAttributes.ContentState,
        encoded: Data?,
        attempt: Int,
        previousApp: NSRunningApplication?
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0.06 : 0.16)) { [weak self] in
            guard let self else { return }
            do {
                let activity = try Activity<NotchRelayIslandAttributes>.request(
                    attributes: NotchRelayIslandAttributes(appName: "NotchRelay"),
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil
                )
                self.activeActivityRef = activity
                self.lastEncodedState = encoded
                self.finishBootstrap(previousApp: previousApp)
            } catch {
                if attempt < 4 {
                    self.attemptRequest(state: state, encoded: encoded, attempt: attempt + 1, previousApp: previousApp)
                } else {
                    fputs("NotchRelay NativeDynamicIslandBridge request failed: \(error)\n", stderr)
                    self.finishBootstrap(previousApp: previousApp)
                }
            }
        }
    }

    private func finishBootstrap(previousApp: NSRunningApplication?) {
        let helper = bootstrapWindow
        helper?.orderOut(nil)
        helper?.close()
        bootstrapWindow = nil
        NSApp.setActivationPolicy(.accessory)
        let hasVisibleKeyWindow = NSApp.windows.contains { win in
            win !== helper && win.isVisible && win.canBecomeKey && !(win is NSPanel)
        }
        if !hasVisibleKeyWindow,
           let previousApp,
           previousApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp.activate()
        }
        isRequestInFlight = false
    }
    #endif

    var hasActiveActivity: Bool {
        #if NOTCHRELAY_NATIVE_ISLAND
        if #available(macOS 27.3, *) {
            return activeActivityRef != nil || !Activity<NotchRelayIslandAttributes>.activities.isEmpty
        }
        #endif
        return false
    }

    func end() {
        Task { await endAndWait() }
    }

    /// Ends all active NotchRelay Live Activities and awaits XPC delivery so quitting the app
    /// never leaves an orphaned Live Activity spinning in the Dynamic Island.
    func endAndWait() async {
        #if NOTCHRELAY_NATIVE_ISLAND
        guard #available(macOS 27.3, *) else { return }
        lastEncodedState = nil
        activeActivityRef = nil
        let activities = Activity<NotchRelayIslandAttributes>.activities
        for activity in activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        if !activities.isEmpty {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        #endif
    }
}
