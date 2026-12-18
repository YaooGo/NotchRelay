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

struct RateLimitWindow: Codable, Sendable {
    let usedPercent: Double
    let windowMinutes: Int
    let resetsAt: Date?

    enum CodingKeys: String, CodingKey {
        case usedPercent = "used_percent"
        case windowMinutes = "window_minutes"
        case resetsAt = "resets_at"
    }
}

struct UsageSummary: Codable, Identifiable, Sendable {
    var id: String { agent.rawValue }

    let agent: AgentKind
    let displayName: String
    let available: Bool
    let windowSeconds: Int64
    let sessionCount: Int
    let tokens: TokenUsage
    let budgetTokens: Int64
    let budgetUsedPercent: Double
    let planType: String?
    let rateLimitPrimary: RateLimitWindow?
    let rateLimitSecondary: RateLimitWindow?
    let latestSession: SessionMeta?

    enum CodingKeys: String, CodingKey {
        case agent, available, tokens
        case displayName = "display_name"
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
