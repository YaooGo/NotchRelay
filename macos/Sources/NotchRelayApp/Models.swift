import Foundation
import SwiftUI

enum AgentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case agy
    case codex
    case claude

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .agy: return "AGY"
        case .codex: return "Codex"
        case .claude: return "Claude"
        }
    }

    var displayName: String {
        switch self {
        case .agy: return "Antigravity"
        case .codex: return "Codex CLI"
        case .claude: return "Claude Code"
        }
    }

    var accentColor: Color {
        switch self {
        case .agy: return ThemePalette.skyBlue
        case .codex: return Color(red: 0.07, green: 0.66, blue: 0.86)
        case .claude: return ThemePalette.hotPink
        }
    }
}

struct TokenUsage: Codable, Sendable {
    let inputTokens: Int64
    let outputTokens: Int64
    let cacheReadTokens: Int64
    let cacheWriteTokens: Int64?
    let reasoningTokens: Int64?
    let totalTokens: Int64
    let costUSD: Double?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case reasoningTokens = "reasoning_tokens"
        case totalTokens = "total_tokens"
        case costUSD = "cost_usd"
    }
}

struct SessionMeta: Codable, Sendable {
    let id: String
    let agent: AgentKind
    let title: String
    let workspace: String?
    let model: String?
    let sourcePath: String?
    let createdAt: Date
    let updatedAt: Date
    let turnCount: Int
    let tokens: TokenUsage

    enum CodingKeys: String, CodingKey {
        case id, agent, title, workspace, model, tokens
        case sourcePath = "source_path"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case turnCount = "turn_count"
    }
}

enum QuotaDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case remaining
    case used

    var id: String { rawValue }

    var title: String {
        switch self {
        case .remaining: return "Remaining %"
        case .used: return "Used %"
        }
    }

    var shortCaption: String {
        switch self {
        case .remaining: return "left"
        case .used: return "used"
        }
    }

    func displayPercent(usedPercent: Double) -> Double {
        let clampedUsed = min(max(usedPercent, 0), 100)
        switch self {
        case .remaining:
            return max(0, min(100, 100.0 - clampedUsed))
        case .used:
            return clampedUsed
        }
    }

    func isWarning(usedPercent: Double) -> Bool {
        usedPercent >= 85.0
    }
}

struct RateLimitWindow: Codable, Sendable {
    let usedPercent: Double
    let windowMinutes: Int
    let resetsAt: Date?
    let label: String?

    enum CodingKeys: String, CodingKey {
        case usedPercent = "used_percent"
        case windowMinutes = "window_minutes"
        case resetsAt = "resets_at"
        case label
    }
}

struct UsageSummary: Codable, Identifiable, Sendable {
    var id: String { agent.rawValue }

    let agent: AgentKind
    let displayName: String
    let available: Bool
    let installed: Bool?
    let authenticated: Bool?
    let quotaSource: String?
    let accountLabel: String?
    let windowSeconds: Int64
    let sessionCount: Int
    let tokens: TokenUsage
    let budgetTokens: Int64
    let budgetUsedPercent: Double
    let planType: String?
    let rateLimitPrimary: RateLimitWindow?
    let rateLimitSecondary: RateLimitWindow?
    let latestSession: SessionMeta?

    var isLiveQuota: Bool {
        switch quotaSource {
        case "live_cli", "live_rpc", "live_oauth":
            return true
        default:
            return false
        }
    }

    /// True only when this provider has a real subscription quota (live or demo)
    /// OR actual local session/token activity in the current rolling window.
    var hasActiveQuota: Bool {
        guard available else { return false }
        if rateLimitPrimary != nil { return true }
        return sessionCount > 0 || tokens.totalTokens > 0
    }

    var sourceBadgeLabel: String {
        switch quotaSource {
        case "live_cli", "live_rpc", "live_oauth":
            return "Live"
        case "demo":
            return "Demo"
        default:
            return "Local"
        }
    }

    enum CodingKeys: String, CodingKey {
        case agent, available, installed, authenticated, tokens
        case displayName = "display_name"
        case quotaSource = "quota_source"
        case accountLabel = "account_label"
        case windowSeconds = "window_seconds"
        case sessionCount = "session_count"
        case budgetTokens = "budget_tokens"
        case budgetUsedPercent = "budget_used_percent"
        case planType = "plan_type"
        case rateLimitPrimary = "rate_limit_primary"
        case rateLimitSecondary = "rate_limit_secondary"
        case latestSession = "latest_session"
    }
}

struct ProviderStatus: Codable, Identifiable, Sendable {
    var id: String { agent.rawValue }

    let agent: AgentKind
    let displayName: String
    let installed: Bool
    let binaryPath: String?
    let authenticated: Bool
    let accountLabel: String?
    let planType: String?
    let quotaSource: String
    let rateLimitPrimary: RateLimitWindow?
    let rateLimitSecondary: RateLimitWindow?
    let loginCommand: String?
    let installCommand: String?
    let error: String?
    let checkedAt: Date

    var isLiveQuota: Bool {
        switch quotaSource {
        case "live_cli", "live_rpc", "live_oauth":
            return true
        default:
            return false
        }
    }

    enum CodingKeys: String, CodingKey {
        case agent, installed, authenticated, error
        case displayName = "display_name"
        case binaryPath = "binary_path"
        case accountLabel = "account_label"
        case planType = "plan_type"
        case quotaSource = "quota_source"
        case rateLimitPrimary = "rate_limit_primary"
        case rateLimitSecondary = "rate_limit_secondary"
        case loginCommand = "login_command"
        case installCommand = "install_command"
        case checkedAt = "checked_at"
    }
}

struct ProvidersReport: Codable, Sendable {
    let schemaVersion: String
    let generatedAt: Date
    let providers: [ProviderStatus]

    enum CodingKeys: String, CodingKey {
        case providers
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
    }
}

struct HandoffBundle: Codable, Sendable {
    let sourceAgent: AgentKind
    let targetAgent: AgentKind?
    let sessionID: String
    let workspace: String?
    let gitBranch: String?
    let gitRecentCommits: String?
    let gitStatus: String?
    let gitDiffStat: String?
    let goal: String?
    let currentFocus: String?
    let userNote: String?
    let touchedFiles: [String]?
    let markdown: String
    let generatedAt: Date

    enum CodingKeys: String, CodingKey {
        case workspace, goal, markdown
        case sourceAgent = "source_agent"
        case targetAgent = "target_agent"
        case sessionID = "session_id"
        case gitBranch = "git_branch"
        case gitRecentCommits = "git_recent_commits"
        case gitStatus = "git_status"
        case gitDiffStat = "git_diff_stat"
        case currentFocus = "current_focus"
        case userNote = "user_note"
        case touchedFiles = "touched_files"
        case generatedAt = "generated_at"
    }
}

struct HandoffJSONResponse: Codable, Sendable {
    let bundle: HandoffBundle
}

struct UsageReport: Codable, Sendable {
    let schemaVersion: String
    let generatedAt: Date
    let window: String
    let activeSession: SessionMeta?
    let agents: [UsageSummary]

    enum CodingKeys: String, CodingKey {
        case window, agents
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
        case activeSession = "active_session"
    }
}

enum Formatters {
    static func tokens(_ n: Int64) -> String {
        if n >= 1_000_000 {
            return String(format: "%.2fM", Double(n) / 1_000_000.0)
        } else if n >= 1_000 {
            return String(format: "%.1fk", Double(n) / 1_000.0)
        }
        return "\(n)"
    }

    static func countdown(until date: Date?) -> String? {
        guard let date else { return nil }
        let seconds = Int(date.timeIntervalSinceNow)
        if seconds <= 0 { return "resetting" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let mins = (seconds % 3600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(max(1, mins))m"
    }

    static func windowLabel(minutes: Int, fallback: String) -> String {
        guard minutes > 0 else { return fallback }
        if minutes % 1440 == 0 {
            return "\(minutes / 1440)d"
        }
        if minutes % 60 == 0 {
            return "\(minutes / 60)h"
        }
        return "\(minutes)m"
    }

    static func shortWorkspace(_ path: String?) -> String {
        guard let path, !path.isEmpty else { return "No workspace" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let shortened = path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        let components = shortened.split(separator: "/")
        if components.count >= 2 {
            return components.suffix(2).joined(separator: "/")
        }
        return shortened
    }

    static func relativeAge(_ date: Date) -> String {
        let secs = max(0, Int(-date.timeIntervalSinceNow))
        if secs < 60 { return "just now" }
        if secs < 3600 { return "\(secs / 60)m ago" }
        if secs < 86400 { return "\(secs / 3600)h ago" }
        return "\(secs / 86400)d ago"
    }

    static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)

            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFrac.date(from: str) {
                return date
            }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let date = iso.date(from: str) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(str)")
        }
        return decoder
    }
}
