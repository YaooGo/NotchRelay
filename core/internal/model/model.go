package model

import (
	"fmt"
	"strings"
	"time"
)

// AgentKind identifies one of the supported local AI coding agents.
type AgentKind string

const (
	AgentAGY    AgentKind = "agy"
	AgentCodex  AgentKind = "codex"
	AgentClaude AgentKind = "claude"
)

// AllAgents returns the canonical ordering of supported agents.
func AllAgents() []AgentKind {
	return []AgentKind{AgentAGY, AgentCodex, AgentClaude}
}

// DisplayName returns a human-readable label for UI & CLI display.
func (a AgentKind) DisplayName() string {
	switch a {
	case AgentAGY:
		return "Antigravity"
	case AgentCodex:
		return "Codex CLI"
	case AgentClaude:
		return "Claude Code"
	default:
		return string(a)
	}
}

// ParseAgentKind normalizes common aliases into a canonical AgentKind.
func ParseAgentKind(raw string) (AgentKind, error) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "agy", "antigravity":
		return AgentAGY, nil
	case "codex", "codex-cli", "openai":
		return AgentCodex, nil
	case "claude", "claude-code", "cc":
		return AgentClaude, nil
	default:
		return "", fmt.Errorf("unknown agent %q (expected agy, codex, or claude)", raw)
	}
}

// TokenUsage aggregates token accounting across turns or sessions.
type TokenUsage struct {
	InputTokens      int64   `json:"input_tokens"`
	OutputTokens     int64   `json:"output_tokens"`
	CacheReadTokens  int64   `json:"cache_read_tokens"`
	CacheWriteTokens int64   `json:"cache_write_tokens,omitempty"`
	ReasoningTokens  int64   `json:"reasoning_tokens,omitempty"`
	TotalTokens      int64   `json:"total_tokens"`
	CostUSD          float64 `json:"cost_usd,omitempty"`
}

// Add merges another TokenUsage into u and refreshes TotalTokens.
func (u *TokenUsage) Add(other TokenUsage) {
	u.InputTokens += other.InputTokens
	u.OutputTokens += other.OutputTokens
	u.CacheReadTokens += other.CacheReadTokens
	u.CacheWriteTokens += other.CacheWriteTokens
	u.ReasoningTokens += other.ReasoningTokens
	u.CostUSD += other.CostUSD
	otherTotal := other.TotalTokens
	if otherTotal == 0 {
		otherTotal = other.InputTokens + other.OutputTokens
	}
	u.TotalTokens += otherTotal
	u.RecomputeTotal()
}

// RecomputeTotal ensures TotalTokens reflects Input + Output when not explicitly larger.
func (u *TokenUsage) RecomputeTotal() {
	sum := u.InputTokens + u.OutputTokens
	if sum > u.TotalTokens {
		u.TotalTokens = sum
	}
}

// SessionMeta captures lightweight summary info for listing and HUD display.
type SessionMeta struct {
	ID         string     `json:"id"`
	Agent      AgentKind  `json:"agent"`
	Title      string     `json:"title"`
	Workspace  string     `json:"workspace,omitempty"`
	Model      string     `json:"model,omitempty"`
	SourcePath string     `json:"source_path"`
	CreatedAt  time.Time  `json:"created_at"`
	UpdatedAt  time.Time  `json:"updated_at"`
	TurnCount  int        `json:"turn_count"`
	Tokens     TokenUsage `json:"tokens"`
}

// ToolCall summarizes a single tool invocation made by an assistant turn.
type ToolCall struct {
	Name    string `json:"name"`
	Summary string `json:"summary,omitempty"`
}

// Turn represents a single normalized conversation turn.
type Turn struct {
	Role      string     `json:"role"` // "user", "assistant", "tool"
	Timestamp time.Time  `json:"timestamp"`
	Text      string     `json:"text,omitempty"`
	ToolCalls []ToolCall `json:"tool_calls,omitempty"`
	Model     string     `json:"model,omitempty"`
	Tokens    TokenUsage `json:"tokens,omitempty"`
}

// Session contains the full parsed transcript and metadata for one agent session.
type Session struct {
	Meta         SessionMeta `json:"meta"`
	Turns        []Turn      `json:"turns"`
	TouchedFiles []string    `json:"touched_files,omitempty"`
}

// RateLimitWindow captures provider-reported rate limit window details (e.g., Codex/AGY/Claude).
type RateLimitWindow struct {
	UsedPercent   float64    `json:"used_percent"`
	WindowMinutes int        `json:"window_minutes"`
	ResetsAt      *time.Time `json:"resets_at,omitempty"`
	Label         string     `json:"label,omitempty"`
}

// UsageSummary reports rolling-window token usage and quota state for one agent.
type UsageSummary struct {
	Agent              AgentKind        `json:"agent"`
	DisplayName        string           `json:"display_name"`
	Available          bool             `json:"available"`
	Installed          bool             `json:"installed,omitempty"`
	Authenticated      bool             `json:"authenticated,omitempty"`
	QuotaSource        string           `json:"quota_source,omitempty"`
	AccountLabel       string           `json:"account_label,omitempty"`
	WindowSeconds      int64            `json:"window_seconds"`
	SessionCount       int              `json:"session_count"`
	Tokens             TokenUsage       `json:"tokens"`
	BudgetTokens       int64            `json:"budget_tokens"`
	BudgetUsedPercent  float64          `json:"budget_used_percent"`
	PlanType           string           `json:"plan_type,omitempty"`
	RateLimitPrimary   *RateLimitWindow `json:"rate_limit_primary,omitempty"`
	RateLimitSecondary *RateLimitWindow `json:"rate_limit_secondary,omitempty"`
	LatestSession      *SessionMeta     `json:"latest_session,omitempty"`
}

// ProviderStatus captures installation, authentication, and live quota connectivity
// for one coding agent (returned by `notchrelay providers --json`).
type ProviderStatus struct {
	Agent              AgentKind        `json:"agent"`
	DisplayName        string           `json:"display_name"`
	Installed          bool             `json:"installed"`
	BinaryPath         string           `json:"binary_path,omitempty"`
	Authenticated      bool             `json:"authenticated"`
	AccountLabel       string           `json:"account_label,omitempty"`
	PlanType           string           `json:"plan_type,omitempty"`
	QuotaSource        string           `json:"quota_source"`
	LoginCommand       string           `json:"login_command"`
	InstallCommand     string           `json:"install_command"`
	RateLimitPrimary   *RateLimitWindow `json:"rate_limit_primary,omitempty"`
	RateLimitSecondary *RateLimitWindow `json:"rate_limit_secondary,omitempty"`
	Error              string           `json:"error,omitempty"`
	CheckedAt          time.Time        `json:"checked_at"`
}

// ProvidersReport is the JSON payload returned by `notchrelay providers --json`.
type ProvidersReport struct {
	SchemaVersion string           `json:"schema_version"`
	GeneratedAt   time.Time        `json:"generated_at"`
	Providers     []ProviderStatus `json:"providers"`
}

// UsageReport is the versioned JSON payload returned by `notchrelay usage --json`
// and consumed by the macOS Notch Dynamic Island app.
type UsageReport struct {
	SchemaVersion string         `json:"schema_version"`
	GeneratedAt   time.Time      `json:"generated_at"`
	Window        string         `json:"window"`
	ActiveSession *SessionMeta   `json:"active_session,omitempty"`
	Agents        []UsageSummary `json:"agents"`
}

// HandoffBundle represents a distilled context transfer package between two agents.
type HandoffBundle struct {
	SourceAgent      AgentKind `json:"source_agent"`
	TargetAgent      AgentKind `json:"target_agent"`
	SessionID        string    `json:"session_id"`
	Workspace        string    `json:"workspace,omitempty"`
	GitBranch        string    `json:"git_branch,omitempty"`
	GitRecentCommits string    `json:"git_recent_commits,omitempty"`
	GitStatus        string    `json:"git_status,omitempty"`
	GitDiffStat      string    `json:"git_diff_stat,omitempty"`
	Goal             string    `json:"goal,omitempty"`
	CurrentFocus     string    `json:"current_focus,omitempty"`
	UserNote         string    `json:"user_note,omitempty"`
	RecentRequests   []string  `json:"recent_requests,omitempty"`
	TouchedFiles     []string  `json:"touched_files,omitempty"`
	RecentTurns      []Turn    `json:"recent_turns,omitempty"`
	Markdown         string    `json:"markdown"`
	GeneratedAt      time.Time `json:"generated_at"`
}
