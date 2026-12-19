package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/config"
	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func setupFixtureEnv(t *testing.T) {
	t.Helper()
	root := t.TempDir()
	now := time.Now().UTC()
	ts := now.Add(-15 * time.Minute).Format(time.RFC3339)

	// AGY fixture
	agyDir := filepath.Join(root, "agy")
	agyLogDir := filepath.Join(agyDir, "aaaaaaaa-1111-2222-3333-444444444444", ".system_generated", "logs")
	if err := os.MkdirAll(agyLogDir, 0o755); err != nil {
		t.Fatal(err)
	}
	agyData := `{"type":"USER_INPUT","created_at":"` + ts + `","content":"<USER_REQUEST>\nBuild NotchRelay CLI\n</USER_REQUEST>"}
{"type":"PLANNER_RESPONSE","created_at":"` + ts + `","model":"gemini-4-neon-high","input_tokens":5000,"output_tokens":300,"cache_read_tokens":1000,"content":"Initialized Go module."}
`
	if err := os.WriteFile(filepath.Join(agyLogDir, "transcript.jsonl"), []byte(agyData), 0o644); err != nil {
		t.Fatal(err)
	}

	// Codex fixture
	codexDir := filepath.Join(root, "codex")
	codexDay := filepath.Join(codexDir, "2026", "12", "16")
	if err := os.MkdirAll(codexDay, 0o755); err != nil {
		t.Fatal(err)
	}
	codexData := `{"timestamp":"` + ts + `","type":"session_meta","payload":{"session_id":"bbbbbbbb-1111-2222-3333-444444444444","cwd":"/tmp/demo"}}
{"timestamp":"` + ts + `","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Review Go tests"}]}}
{"timestamp":"` + ts + `","type":"token_usage_record","payload":{"model":"gpt-6.3-astra","usage":{"input_tokens":8000,"cached_input_tokens":4000,"output_tokens":200,"total_tokens":8200}}}
`
	if err := os.WriteFile(filepath.Join(codexDay, "rollout-test-bbbbbbbb-1111-2222-3333-444444444444.jsonl"), []byte(codexData), 0o644); err != nil {
		t.Fatal(err)
	}

	// Claude fixture
	claudeDir := filepath.Join(root, "claude")
	claudeProj := filepath.Join(claudeDir, "-tmp-demo")
	if err := os.MkdirAll(claudeProj, 0o755); err != nil {
		t.Fatal(err)
	}
	claudeData := `{"type":"user","sessionId":"cccccccc-1111-2222-3333-444444444444","cwd":"/tmp/demo","timestamp":"` + ts + `","message":{"role":"user","content":"Polish SwiftUI notch animation"}}
{"type":"assistant","sessionId":"cccccccc-1111-2222-3333-444444444444","timestamp":"` + ts + `","message":{"role":"assistant","model":"claude-sonnet-5-5","content":[{"type":"text","text":"Added spring animation."}],"usage":{"input_tokens":100,"cache_creation_input_tokens":2000,"cache_read_input_tokens":500,"output_tokens":150}}}
`
	if err := os.WriteFile(filepath.Join(claudeProj, "cccccccc-1111-2222-3333-444444444444.jsonl"), []byte(claudeData), 0o644); err != nil {
		t.Fatal(err)
	}

	t.Setenv(config.EnvAGYDir, agyDir)
	t.Setenv(config.EnvCodexDir, codexDir)
	t.Setenv(config.EnvClaudeDir, claudeDir)
	t.Setenv(config.EnvConfig, filepath.Join(root, "nonexistent-config.json"))
	t.Setenv("NOTCHRELAY_DISABLE_LIVE", "1")
}

func TestCLI_LS_UsageJSON_Handoff(t *testing.T) {
	setupFixtureEnv(t)

	// 1. notchrelay ls
	var out, errBuf bytes.Buffer
	if err := run([]string{"ls", "--limit", "10"}, &out, &errBuf); err != nil {
		t.Fatalf("ls failed: %v (stderr: %s)", err, errBuf.String())
	}
	lsText := out.String()
	for _, want := range []string{"Build NotchRelay CLI", "Review Go tests", "Polish SwiftUI notch animation"} {
		if !strings.Contains(lsText, want) {
			t.Fatalf("ls output missing %q:\n%s", want, lsText)
		}
	}

	// 2. notchrelay usage --window 5h --json
	out.Reset()
	errBuf.Reset()
	if err := run([]string{"usage", "--window", "5h", "--json"}, &out, &errBuf); err != nil {
		t.Fatalf("usage --json failed: %v", err)
	}
	var report model.UsageReport
	if err := json.Unmarshal(out.Bytes(), &report); err != nil {
		t.Fatalf("failed to decode usage JSON: %v\nraw: %s", err, out.String())
	}
	if report.SchemaVersion != "v1" || len(report.Agents) != 3 {
		t.Fatalf("unexpected usage report: %+v", report)
	}
	if report.ActiveSession == nil {
		t.Fatal("expected ActiveSession to be populated")
	}

	// 3. notchrelay handoff --from agy --to codex --stdout --no-git
	out.Reset()
	errBuf.Reset()
	if err := run([]string{"handoff", "--from", "agy", "--to", "codex", "--stdout", "--no-git"}, &out, &errBuf); err != nil {
		t.Fatalf("handoff failed: %v (stderr: %s)", err, errBuf.String())
	}
	md := out.String()
	if !strings.Contains(md, "Antigravity -> Codex CLI") || !strings.Contains(md, "Build NotchRelay CLI") {
		t.Fatalf("unexpected handoff markdown:\n%s", md)
	}

	// 4. notchrelay usage --demo --json
	out.Reset()
	errBuf.Reset()
	if err := run([]string{"usage", "--demo", "--json"}, &out, &errBuf); err != nil {
		t.Fatalf("usage --demo --json failed: %v", err)
	}
	var demoReport model.UsageReport
	if err := json.Unmarshal(out.Bytes(), &demoReport); err != nil {
		t.Fatalf("failed to decode demo JSON: %v", err)
	}
	if len(demoReport.Agents) != 3 || demoReport.ActiveSession == nil {
		t.Fatalf("unexpected demo report: %+v", demoReport)
	}

	// 5. notchrelay providers --json
	out.Reset()
	errBuf.Reset()
	if err := run([]string{"providers", "--json"}, &out, &errBuf); err != nil {
		t.Fatalf("providers --json failed: %v", err)
	}
	var provReport model.ProvidersReport
	if err := json.Unmarshal(out.Bytes(), &provReport); err != nil {
		t.Fatalf("failed to decode providers JSON: %v", err)
	}
	if provReport.SchemaVersion != "v1" || len(provReport.Providers) != 3 {
		t.Fatalf("unexpected providers report: %+v", provReport)
	}
}
