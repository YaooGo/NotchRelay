import ActivityKit
import Foundation

/// Single subscription / rate-limit window gauge rendered inside the native macOS 27.3 Dynamic Island.
public struct NotchRelayIslandGauge: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var agentRaw: String
    public var title: String
    public var subtitle: String
    public var percent: Int
    public var isSecondary: Bool
    public var isWarning: Bool

    public init(
        id: String,
        agentRaw: String,
        title: String,
        subtitle: String,
        percent: Int,
        isSecondary: Bool = false,
        isWarning: Bool = false
    ) {
        self.id = id
        self.agentRaw = agentRaw
        self.title = title
        self.subtitle = subtitle
        self.percent = percent
        self.isSecondary = isSecondary
        self.isWarning = isWarning
    }
}

/// Shared ActivityKit attributes exchanged between NotchRelay.app and NotchRelayLiveExtension.appex.
@available(macOS 27.3, *)
public struct NotchRelayIslandAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var windowLabel: String
        public var workspace: String
        public var activeAgentRaw: String
        public var activePercent: Int
        public var activeIsWarning: Bool
        public var showsRemaining: Bool
        public var demoMode: Bool
        public var gauges: [NotchRelayIslandGauge]

        public init(
            windowLabel: String,
            workspace: String,
            activeAgentRaw: String,
            activePercent: Int,
            activeIsWarning: Bool = false,
            showsRemaining: Bool = true,
            demoMode: Bool,
            gauges: [NotchRelayIslandGauge]
        ) {
            self.windowLabel = windowLabel
            self.workspace = workspace
            self.activeAgentRaw = activeAgentRaw
            self.activePercent = activePercent
            self.activeIsWarning = activeIsWarning
            self.showsRemaining = showsRemaining
            self.demoMode = demoMode
            self.gauges = gauges
        }
    }

    public var appName: String

    public init(appName: String = "NotchRelay") {
        self.appName = appName
    }
}
