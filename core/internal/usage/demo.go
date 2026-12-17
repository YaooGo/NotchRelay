package usage

import (
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// DemoSessions returns realistic sample sessions so users can preview NotchRelay without local logs.
func DemoSessions(now time.Time) []model.SessionMeta {
	if now.IsZero() {
		now = time.Now().UTC()
	}
	return []model.SessionMeta{
		{
			ID:        "demo-agy-2829bafc",
			Agent:     model.AgentAGY,
			Title:     "Build NotchRelay Dynamic Island HUD & Go Core CLI",
			Workspace: "~/projects/NotchRelay",
			Model:     "gemini-4-neon-high",
			CreatedAt: now.Add(-42 * time.Minute),
			UpdatedAt: now.Add(-2 * time.Minute),
			TurnCount: 16,
			Tokens: model.TokenUsage{
				InputTokens:     482_100,
				OutputTokens:    41_300,
				CacheReadTokens: 1_940_000,
				TotalTokens:     523_400,
			},
		},
		{
			ID:        "demo-codex-01a27771",
			Agent:     model.AgentCodex,
			Title:     "Fix streaming aggregation race condition in worker pool",
			Workspace: "~/projects/flow-engine",
			Model:     "gpt-6.3-astra",
			CreatedAt: now.Add(-2 * time.Hour),
			UpdatedAt: now.Add(-18 * time.Minute),
			TurnCount: 24,
			Tokens: model.TokenUsage{
				InputTokens:     1_180_000,
				OutputTokens:    52_400,
				CacheReadTokens: 1_040_000,
				ReasoningTokens: 14_200,
				TotalTokens:     1_232_400,
			},
		},
		{
			ID:        "demo-claude-ed09d6d9",
			Agent:     model.AgentClaude,
			Title:     "Refactor SwiftUI NSPanel spring geometry and hover tracking",
			Workspace: "~/projects/NotchRelay",
			Model:     "claude-sonnet-5-5",
			CreatedAt: now.Add(-3 * time.Hour),
			UpdatedAt: now.Add(-55 * time.Minute),
			TurnCount: 11,
			Tokens: model.TokenUsage{
				InputTokens:      142_000,
				OutputTokens:     28_600,
				CacheReadTokens:  310_000,
				CacheWriteTokens: 48_000,
				ReasoningTokens:  9_400,
				TotalTokens:      528_600,
				CostUSD:          0.84,
			},
		},
	}
}

// DemoReport returns a realistic UsageReport for zero-setup CLI & macOS Dynamic Island previews.
func DemoReport(window time.Duration, windowLabel string, now time.Time) *model.UsageReport {
	if now.IsZero() {
		now = time.Now().UTC()
	}
	if window <= 0 {
		window = 5 * time.Hour
	}
	if windowLabel == "" {
		windowLabel = "5h"
	}

	sessions := DemoSessions(now)
	agyMeta := sessions[0]
	codexMeta := sessions[1]
	claudeMeta := sessions[2]

	primaryReset := now.Add(2*time.Hour + 42*time.Minute).UTC()
	secondaryReset := now.Add(5 * 24 * time.Hour).UTC()

	return &model.UsageReport{
		SchemaVersion: SchemaVersion,
		GeneratedAt:   now.UTC(),
		Window:        windowLabel,
		ActiveSession: &agyMeta,
		Agents: []model.UsageSummary{
			{
				Agent:             model.AgentAGY,
				DisplayName:       model.AgentAGY.DisplayName(),
				Available:         true,
				WindowSeconds:     int64(window.Seconds()),
				SessionCount:      3,
				Tokens:            agyMeta.Tokens,
				BudgetTokens:      2_000_000,
				BudgetUsedPercent: 26.2,
				LatestSession:     &agyMeta,
			},
			{
				Agent:             model.AgentCodex,
				DisplayName:       model.AgentCodex.DisplayName(),
				Available:         true,
				WindowSeconds:     int64(window.Seconds()),
				SessionCount:      2,
				Tokens:            codexMeta.Tokens,
				BudgetTokens:      2_000_000,
				BudgetUsedPercent: 62.0,
				PlanType:          "team",
				RateLimitPrimary: &model.RateLimitWindow{
					UsedPercent:   62.0,
					WindowMinutes: 300,
					ResetsAt:      &primaryReset,
				},
				RateLimitSecondary: &model.RateLimitWindow{
					UsedPercent:   24.0,
					WindowMinutes: 10080,
					ResetsAt:      &secondaryReset,
				},
				LatestSession: &codexMeta,
			},
			{
				Agent:             model.AgentClaude,
				DisplayName:       model.AgentClaude.DisplayName(),
				Available:         true,
				WindowSeconds:     int64(window.Seconds()),
				SessionCount:      1,
				Tokens:            claudeMeta.Tokens,
				BudgetTokens:      2_000_000,
				BudgetUsedPercent: 26.4,
				LatestSession:     &claudeMeta,
			},
		},
	}
}
