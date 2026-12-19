package quota

import (
	"math"
	"path/filepath"
	"testing"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestParseAGYUsageJSON(t *testing.T) {
	raw := []byte(`{
		"status": "SUCCESS",
		"command": {
			"name": "usage",
			"data": {
				"groups": [
					{
						"name": "Gemini Models",
						"buckets": [
							{"id": "gemini-weekly", "name": "Weekly", "window": "weekly", "remaining_fraction": 0.3984, "reset_time": "2026-12-23T12:00:00Z"},
							{"id": "gemini-5h", "name": "5h", "window": "5h", "remaining_fraction": 0.9212, "reset_time": "2026-12-19T18:00:00Z"}
						]
					},
					{
						"name": "Claude and GPT models",
						"buckets": [
							{"id": "third-party-5h", "name": "5h", "window": "5h", "remaining_fraction": 1.0, "reset_time": "2026-12-19T19:00:00Z"}
						]
					}
				]
			}
		}
	}`)

	st := &model.ProviderStatus{Agent: model.AgentAGY}
	if err := ParseAGYUsageJSON(raw, st); err != nil {
		t.Fatalf("ParseAGYUsageJSON failed: %v", err)
	}
	if !st.Authenticated || st.QuotaSource != SourceLiveCLI {
		t.Fatalf("unexpected auth/source: auth=%v source=%q", st.Authenticated, st.QuotaSource)
	}
	if st.AccountLabel != "Gemini Models" {
		t.Fatalf("expected AccountLabel 'Gemini Models', got %q", st.AccountLabel)
	}
	if st.RateLimitPrimary == nil || math.Abs(st.RateLimitPrimary.UsedPercent-7.88) > 0.05 {
		t.Fatalf("unexpected 5h primary window: %+v", st.RateLimitPrimary)
	}
	if st.RateLimitPrimary.WindowMinutes != 300 || st.RateLimitPrimary.ResetsAt == nil {
		t.Fatalf("unexpected 5h window metadata: %+v", st.RateLimitPrimary)
	}
	if st.RateLimitSecondary == nil || math.Abs(st.RateLimitSecondary.UsedPercent-60.16) > 0.05 {
		t.Fatalf("unexpected 7d secondary window: %+v", st.RateLimitSecondary)
	}
	if st.RateLimitSecondary.WindowMinutes != 10080 || st.RateLimitSecondary.ResetsAt == nil {
		t.Fatalf("unexpected 7d window metadata: %+v", st.RateLimitSecondary)
	}
}

func TestParseCodexRPCResults(t *testing.T) {
	rateRaw := []byte(`{
		"rateLimits": {
			"limitId": "codex",
			"planType": "team",
			"primary": {"usedPercent": 12.5, "windowDurationMins": 300, "resetsAt": 1797690000},
			"secondary": {"usedPercent": 87.0, "windowDurationMins": 10080, "resetsAt": 1798200000}
		}
	}`)
	acctRaw := []byte(`{
		"account": {
			"type": "chatgpt",
			"email": "dev@example.com",
			"planType": "team",
			"workspaceName": "HereHere"
		},
		"requiresOpenaiAuth": true
	}`)

	st := &model.ProviderStatus{Agent: model.AgentCodex}
	if err := ParseCodexRateLimitsResult(rateRaw, st); err != nil {
		t.Fatalf("ParseCodexRateLimitsResult failed: %v", err)
	}
	ParseCodexAccountResult(acctRaw, st)

	if !st.Authenticated || st.QuotaSource != SourceLiveRPC {
		t.Fatalf("unexpected codex auth/source: auth=%v source=%q", st.Authenticated, st.QuotaSource)
	}
	if st.PlanType != "team" {
		t.Fatalf("expected planType=team, got %q", st.PlanType)
	}
	if st.AccountLabel != "HereHere" {
		t.Fatalf("unexpected AccountLabel: %q", st.AccountLabel)
	}
	if st.RateLimitPrimary == nil || st.RateLimitPrimary.UsedPercent != 12.5 || st.RateLimitPrimary.ResetsAt == nil {
		t.Fatalf("unexpected codex primary: %+v", st.RateLimitPrimary)
	}
	if st.RateLimitSecondary == nil || st.RateLimitSecondary.UsedPercent != 87.0 || st.RateLimitSecondary.ResetsAt == nil {
		t.Fatalf("unexpected codex secondary: %+v", st.RateLimitSecondary)
	}
}

func TestParseClaudeOAuthUsageAndCredentials(t *testing.T) {
	credRaw := []byte(`{"claudeAiOauth":{"accessToken":"sk-ant-oat01-secret","subscriptionType":"max","rateLimitTier":"default_claude_max_5x"}}`)
	tok, sub := parseClaudeCredentials(credRaw)
	if tok != "sk-ant-oat01-secret" || sub != "max" {
		t.Fatalf("parseClaudeCredentials got tok=%q sub=%q", tok, sub)
	}

	usageRaw := []byte(`{
		"five_hour": {"utilization": 23.4, "resets_at": "2026-12-19T18:30:00.000Z"},
		"seven_day": {"utilization": 64.0, "resets_at": "2026-12-24T00:00:00Z"}
	}`)
	st := &model.ProviderStatus{Agent: model.AgentClaude}
	if err := ParseClaudeOAuthUsageJSON(usageRaw, st); err != nil {
		t.Fatalf("ParseClaudeOAuthUsageJSON failed: %v", err)
	}
	if !st.Authenticated || st.QuotaSource != SourceLiveOAuth {
		t.Fatalf("unexpected claude auth/source: auth=%v source=%q", st.Authenticated, st.QuotaSource)
	}
	if st.RateLimitPrimary == nil || st.RateLimitPrimary.UsedPercent != 23.4 || st.RateLimitPrimary.ResetsAt == nil {
		t.Fatalf("unexpected claude 5h: %+v", st.RateLimitPrimary)
	}
	if st.RateLimitSecondary == nil || st.RateLimitSecondary.UsedPercent != 64.0 || st.RateLimitSecondary.ResetsAt == nil {
		t.Fatalf("unexpected claude 7d: %+v", st.RateLimitSecondary)
	}
}

func TestDiskCacheAndFreshness(t *testing.T) {
	dir := t.TempDir()
	cachePath := filepath.Join(dir, "quota-cache.json")
	now := time.Date(2026, 12, 19, 14, 0, 0, 0, time.UTC)

	snap := &Snapshot{
		UpdatedAt: now,
		Providers: map[model.AgentKind]*model.ProviderStatus{
			model.AgentAGY: {
				Agent:         model.AgentAGY,
				Installed:     true,
				Authenticated: true,
				QuotaSource:   SourceLiveCLI,
				CheckedAt:     now,
			},
			model.AgentCodex: {
				Agent:       model.AgentCodex,
				Installed:   true,
				QuotaSource: SourceDisconnected,
				Error:       "timeout",
				CheckedAt:   now,
			},
		},
	}
	saveCache(cachePath, snap)

	loaded := loadCache(cachePath)
	if loaded == nil || len(loaded.Providers) != 2 {
		t.Fatalf("failed to reload cache: %+v", loaded)
	}

	if !isFresh(loaded.Providers[model.AgentAGY], now.Add(15*time.Second), DefaultCacheTTL) {
		t.Fatal("expected AGY cache entry to be fresh at +15s")
	}
	if isFresh(loaded.Providers[model.AgentAGY], now.Add(30*time.Second), DefaultCacheTTL) {
		t.Fatal("expected AGY cache entry to expire at +30s")
	}
	// Error entries expire after DefaultErrorTTL (15s), not DefaultCacheTTL
	if isFresh(loaded.Providers[model.AgentCodex], now.Add(16*time.Second), DefaultCacheTTL) {
		t.Fatal("expected errored Codex entry to expire after DefaultErrorTTL")
	}
	// Entries whose reset timestamp has elapsed must invalidate immediately even within TTL.
	resetAt := now.Add(5 * time.Second)
	resetting := &model.ProviderStatus{
		Agent:       model.AgentCodex,
		Installed:   true,
		QuotaSource: SourceLiveRPC,
		CheckedAt:   now,
		RateLimitPrimary: &model.RateLimitWindow{
			UsedPercent: 96,
			ResetsAt:    &resetAt,
		},
	}
	if !isFresh(resetting, now.Add(3*time.Second), DefaultCacheTTL) {
		t.Fatal("expected entry to stay fresh before ResetsAt")
	}
	if isFresh(resetting, now.Add(5*time.Second), DefaultCacheTTL) {
		t.Fatal("expected entry to invalidate immediately at ResetsAt")
	}
}
