package codex

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestCodexAdapterDiscoverLoadUsage(t *testing.T) {
	tmp := t.TempDir()
	dayDir := filepath.Join(tmp, "2026", "12", "16")
	if err := os.MkdirAll(dayDir, 0o755); err != nil {
		t.Fatal(err)
	}

	fixedNow := time.Date(2026, 12, 16, 16, 0, 0, 0, time.UTC)
	resetsUnix := fixedNow.Add(3 * time.Hour).Unix()

	rolloutPath := filepath.Join(dayDir, "rollout-2026-12-16T15-00-00-01a27771-ed9e-74a2-8cc5-5323ba714496.jsonl")
	lines := `{"timestamp":"2026-12-16T15:00:00Z","type":"session_meta","payload":{"session_id":"01a27771-ed9e-74a2-8cc5-5323ba714496","timestamp":"2026-12-16T15:00:00Z","cwd":"/Users/yao/orca/projects/NotchRelay"}}
{"timestamp":"2026-12-16T15:00:01Z","type":"turn_context","payload":{"cwd":"/Users/yao/orca/projects/NotchRelay","model":"gpt-6.3-astra"}}
{"timestamp":"2026-12-16T15:00:02Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions for /Users/yao/repo\nignore me"}]}}
{"timestamp":"2026-12-16T15:00:03Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Fix anomaly flow direction bug"}]}}
{"timestamp":"2026-12-16T15:00:05Z","type":"response_item","payload":{"type":"custom_tool_call","name":"apply_patch","input":"*** Begin Patch\n*** Update File: crons/cronsprocess.go\n@@\n*** End Patch"}}
{"timestamp":"2026-12-16T15:00:06Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Fixed direction mapping in cronsprocess.go."}]}}
{"timestamp":"2026-12-16T15:00:07Z","type":"token_usage_record","payload":{"model":"gpt-6.3-astra","usage":{"input_tokens":16000,"cached_input_tokens":11000,"cache_write_input_tokens":0,"output_tokens":400,"reasoning_output_tokens":100,"total_tokens":16400}}}
{"timestamp":"2026-12-16T15:00:08Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":16000,"cached_input_tokens":11000,"output_tokens":400,"total_tokens":16400}},"rate_limits":{"plan_type":"team","primary":{"used_percent":18.5,"window_minutes":300,"resets_at":` + formatInt64(resetsUnix) + `},"secondary":{"used_percent":4.0,"window_minutes":10080,"resets_at":` + formatInt64(resetsUnix+86400) + `}}}}
`
	if err := os.WriteFile(rolloutPath, []byte(lines), 0o644); err != nil {
		t.Fatal(err)
	}
	modTime := fixedNow.Add(-20 * time.Minute)
	_ = os.Chtimes(rolloutPath, modTime, modTime)

	adp := New(tmp, func(time.Duration) int64 { return 2_000_000 })
	adp.Now = func() time.Time { return fixedNow }

	if adp.Kind() != model.AgentCodex {
		t.Fatalf("expected codex kind, got %s", adp.Kind())
	}

	metas, err := adp.Discover(10)
	if err != nil {
		t.Fatalf("Discover failed: %v", err)
	}
	if len(metas) != 1 {
		t.Fatalf("expected 1 session, got %d", len(metas))
	}
	if metas[0].Title != "Fix anomaly flow direction bug" {
		t.Fatalf("expected injected AGENTS.md prompt skipped, got title %q", metas[0].Title)
	}
	if metas[0].Workspace != "/Users/yao/orca/projects/NotchRelay" {
		t.Fatalf("unexpected workspace: %q", metas[0].Workspace)
	}
	if metas[0].Model != "gpt-6.3-astra" {
		t.Fatalf("unexpected model: %q", metas[0].Model)
	}

	sess, err := adp.Load("01a27771")
	if err != nil {
		t.Fatalf("Load failed: %v", err)
	}
	if len(sess.TouchedFiles) != 1 || sess.TouchedFiles[0] != "crons/cronsprocess.go" {
		t.Fatalf("unexpected touched files: %v", sess.TouchedFiles)
	}

	usage, err := adp.Usage(5 * time.Hour)
	if err != nil {
		t.Fatalf("Usage failed: %v", err)
	}
	if usage.SessionCount != 1 || usage.Tokens.TotalTokens != 16400 {
		t.Fatalf("unexpected usage: %+v", usage)
	}
	if usage.PlanType != "team" || usage.RateLimitPrimary == nil || usage.RateLimitPrimary.UsedPercent != 18.5 {
		t.Fatalf("expected rate limits parsed, got %+v", usage)
	}
	if usage.BudgetUsedPercent != 18.5 {
		t.Fatalf("expected BudgetUsedPercent to prefer live rate limit 18.5, got %v", usage.BudgetUsedPercent)
	}
}

func formatInt64(v int64) string {
	// Tiny helper without extra imports
	if v == 0 {
		return "0"
	}
	neg := v < 0
	if neg {
		v = -v
	}
	var buf [32]byte
	i := len(buf)
	for v > 0 {
		i--
		buf[i] = byte('0' + v%10)
		v /= 10
	}
	if neg {
		i--
		buf[i] = '-'
	}
	return string(buf[i:])
}
