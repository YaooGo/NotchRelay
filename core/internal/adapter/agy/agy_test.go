package agy

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestAGYAdapterDiscoverLoadUsage(t *testing.T) {
	tmp := t.TempDir()
	brainRoot := filepath.Join(tmp, "brain")
	orcaRoot := filepath.Join(tmp, "orca-sessions")

	fixedNow := time.Date(2026, 12, 16, 16, 0, 0, 0, time.UTC)

	// Session 1: standard ~/.gemini/antigravity/brain/<id> layout (within 5h window)
	sess1Dir := filepath.Join(brainRoot, "11111111-aaaa-bbbb-cccc-222222222222", ".system_generated", "logs")
	if err := os.MkdirAll(sess1Dir, 0o755); err != nil {
		t.Fatal(err)
	}
	sess1Path := filepath.Join(sess1Dir, "transcript.jsonl")
	sess1Lines := `{"step_index":0,"type":"USER_INPUT","created_at":"2026-12-16T15:00:00Z","content":"<USER_REQUEST>\nBuild NotchRelay Go core\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\ntime\n</ADDITIONAL_METADATA>"}
{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-16T15:01:00Z","model":"gemini-4-neon-high","input_tokens":10000,"cache_read_tokens":2000,"output_tokens":500,"content":"Starting Go module init.","tool_calls":[{"name":"write_file","args":{"Path":"\"/tmp/project/main.go\""}}]}
{"step_index":2,"type":"PLANNER_RESPONSE","created_at":"2026-12-16T15:05:00Z","model":"gemini-4-neon-high","input_tokens":12000,"cache_read_tokens":8000,"output_tokens":700,"content":"All tests passing."}
`
	if err := os.WriteFile(sess1Path, []byte(sess1Lines), 0o644); err != nil {
		t.Fatal(err)
	}
	t1 := fixedNow.Add(-30 * time.Minute)
	_ = os.Chtimes(sess1Path, t1, t1)

	// Session 2: Orca agy-sessions/<hash>/brain/<id> layout (outside 5h window)
	sess2Dir := filepath.Join(orcaRoot, "hash123", "brain", "33333333-dddd-eeee-ffff-444444444444", ".system_generated", "logs")
	if err := os.MkdirAll(sess2Dir, 0o755); err != nil {
		t.Fatal(err)
	}
	sess2Path := filepath.Join(sess2Dir, "transcript.jsonl")
	sess2Lines := `{"step_index":0,"type":"USER_INPUT","created_at":"2026-12-16T01:00:00Z","content":"Old session prompt"}
{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-16T01:01:00Z","model":"gemini-4-neon-high","input_tokens":50000,"cache_read_tokens":0,"output_tokens":1000,"content":"Done."}
`
	if err := os.WriteFile(sess2Path, []byte(sess2Lines), 0o644); err != nil {
		t.Fatal(err)
	}
	t2 := fixedNow.Add(-10 * time.Hour)
	_ = os.Chtimes(sess2Path, t2, t2)

	adp := New([]string{brainRoot, orcaRoot}, func(time.Duration) int64 { return 100_000 })
	adp.Now = func() time.Time { return fixedNow }

	if adp.Kind() != model.AgentAGY {
		t.Fatalf("expected kind agy, got %s", adp.Kind())
	}

	metas, err := adp.Discover(10)
	if err != nil {
		t.Fatalf("Discover failed: %v", err)
	}
	if len(metas) != 2 {
		t.Fatalf("expected 2 sessions, got %d", len(metas))
	}
	if metas[0].ID != "11111111-aaaa-bbbb-cccc-222222222222" {
		t.Fatalf("expected newest session first, got %s", metas[0].ID)
	}
	if metas[0].Title != "Build NotchRelay Go core" {
		t.Fatalf("unexpected title: %q", metas[0].Title)
	}
	if metas[0].Tokens.InputTokens != 22000 || metas[0].Tokens.OutputTokens != 1200 || metas[0].Tokens.CacheReadTokens != 10000 {
		t.Fatalf("unexpected token totals: %+v", metas[0].Tokens)
	}

	// Prefix load
	sess, err := adp.Load("11111111")
	if err != nil {
		t.Fatalf("Load by prefix failed: %v", err)
	}
	if len(sess.Turns) != 3 {
		t.Fatalf("expected 3 turns, got %d", len(sess.Turns))
	}
	if len(sess.TouchedFiles) != 1 || sess.TouchedFiles[0] != "/tmp/project/main.go" {
		t.Fatalf("unexpected touched files: %v", sess.TouchedFiles)
	}

	// Usage within 5h window should only include session 1
	usage, err := adp.Usage(5 * time.Hour)
	if err != nil {
		t.Fatalf("Usage failed: %v", err)
	}
	if !usage.Available {
		t.Fatal("expected usage.Available = true")
	}
	if usage.SessionCount != 1 {
		t.Fatalf("expected 1 session in 5h window, got %d", usage.SessionCount)
	}
	if usage.Tokens.TotalTokens != 23200 {
		t.Fatalf("expected 23200 total tokens in 5h window, got %d", usage.Tokens.TotalTokens)
	}
}
