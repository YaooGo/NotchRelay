package claude

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestClaudeAdapterDiscoverLoadUsage(t *testing.T) {
	tmp := t.TempDir()
	projDir := filepath.Join(tmp, "-Users-yao-go-src-common")
	if err := os.MkdirAll(projDir, 0o755); err != nil {
		t.Fatal(err)
	}

	fixedNow := time.Date(2026, 12, 16, 16, 0, 0, 0, time.UTC)

	sessPath := filepath.Join(projDir, "ed09d6d9-c477-427d-8a66-d76648b796fd.jsonl")
	lines := `{"type":"user","sessionId":"ed09d6d9-c477-427d-8a66-d76648b796fd","cwd":"/Users/yao/go/src/common","timestamp":"2026-12-16T14:30:00Z","message":{"role":"user","content":"Refactor HTTP middleware retry logic"}}
{"type":"assistant","sessionId":"ed09d6d9-c477-427d-8a66-d76648b796fd","timestamp":"2026-12-16T14:30:10Z","message":{"role":"assistant","model":"claude-sonnet-5-5","content":[{"type":"thinking","thinking":"checking file"},{"type":"tool_use","name":"Edit","input":{"file_path":"/Users/yao/go/src/common/retry.go"}},{"type":"text","text":"Updated retry backoff in retry.go."}],"usage":{"input_tokens":120,"cache_creation_input_tokens":15000,"cache_read_input_tokens":4000,"output_tokens":380,"output_tokens_details":{"thinking_tokens":140}}}}
{"type":"user","sessionId":"ed09d6d9-c477-427d-8a66-d76648b796fd","cwd":"/Users/yao/go/src/common","timestamp":"2026-12-16T14:32:00Z","message":{"role":"user","content":[{"type":"text","text":"Add unit tests for jitter"}]}}
{"type":"cost-state","sessionId":"ed09d6d9-c477-427d-8a66-d76648b796fd","totalCostUSD":0.052}
`
	if err := os.WriteFile(sessPath, []byte(lines), 0o644); err != nil {
		t.Fatal(err)
	}
	modTime := fixedNow.Add(-1 * time.Hour)
	_ = os.Chtimes(sessPath, modTime, modTime)

	adp := New(tmp, func(time.Duration) int64 { return 200_000 })
	adp.Now = func() time.Time { return fixedNow }

	if adp.Kind() != model.AgentClaude {
		t.Fatalf("expected claude kind, got %s", adp.Kind())
	}

	metas, err := adp.Discover(5)
	if err != nil {
		t.Fatalf("Discover failed: %v", err)
	}
	if len(metas) != 1 {
		t.Fatalf("expected 1 session, got %d", len(metas))
	}
	if metas[0].Title != "Refactor HTTP middleware retry logic" {
		t.Fatalf("unexpected title: %q", metas[0].Title)
	}
	if metas[0].Workspace != "/Users/yao/go/src/common" {
		t.Fatalf("unexpected workspace: %q", metas[0].Workspace)
	}
	if metas[0].Tokens.TotalTokens != 19500 || metas[0].Tokens.CostUSD != 0.052 {
		t.Fatalf("unexpected tokens/cost: %+v", metas[0].Tokens)
	}

	sess, err := adp.Load("ed09d6d9")
	if err != nil {
		t.Fatalf("Load failed: %v", err)
	}
	if len(sess.Turns) != 3 {
		t.Fatalf("expected 3 turns (2 user + 1 assistant), got %d", len(sess.Turns))
	}
	if len(sess.TouchedFiles) != 1 || sess.TouchedFiles[0] != "/Users/yao/go/src/common/retry.go" {
		t.Fatalf("unexpected touched files: %v", sess.TouchedFiles)
	}

	usage, err := adp.Usage(5 * time.Hour)
	if err != nil {
		t.Fatalf("Usage failed: %v", err)
	}
	if usage.SessionCount != 1 || usage.Tokens.TotalTokens != 19500 || usage.Tokens.CostUSD != 0.052 {
		t.Fatalf("unexpected usage summary: %+v", usage)
	}
}
