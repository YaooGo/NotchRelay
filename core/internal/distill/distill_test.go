package distill

import (
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestDistillAndTruncation(t *testing.T) {
	sess := &model.Session{
		Meta: model.SessionMeta{
			ID:        "conv-123456",
			Agent:     model.AgentAGY,
			Workspace: "/Users/yao/orca/projects/NotchRelay",
			Model:     "gemini-4-neon-high",
		},
		TouchedFiles: []string{
			"/Users/yao/orca/projects/NotchRelay/core/cmd/notchrelay/main.go",
			"/Applications/Orca.app/Contents/Resources/SKILL.md",
			"/Users/yao/Library/Application Support/orca/chat-scratch/123/preview.html",
			"/Users/yao/orca/projects/NotchRelay/core/internal/model/model.go",
		},
		Turns: []model.Turn{
			{Role: "user", Text: "初始化 NotchRelay 的 Go Core 引擎和 Adapter 接口"},
			{Role: "assistant", Text: "已经创建了 model 和 adapter 包。", ToolCalls: []model.ToolCall{{Name: "write_file", Summary: "core/internal/model/model.go"}}},
			{Role: "user", Text: "[Image #1] 现在补齐 handoff 和单元测试"},
		},
	}

	fixedNow := time.Date(2026, 12, 16, 16, 0, 0, 0, time.UTC)
	bundle := Distill(sess, Options{
		TargetAgent: model.AgentCodex,
		MaxTurns:    4,
		MaxBytes:    4096,
		IncludeGit:  false,
		UserNote:    "AGY 5h quota hit, continue directly with Codex",
		Now:         func() time.Time { return fixedNow },
	})

	if !strings.Contains(bundle.Markdown, "Antigravity -> Codex CLI") {
		t.Fatalf("missing header in markdown:\n%s", bundle.Markdown)
	}
	if !strings.Contains(bundle.Markdown, "AGY 5h quota hit, continue directly with Codex") {
		t.Fatalf("missing user priority note in markdown:\n%s", bundle.Markdown)
	}
	if bundle.CurrentFocus != "现在补齐 handoff 和单元测试" {
		t.Fatalf("expected CurrentFocus to strip [Image #1], got %q", bundle.CurrentFocus)
	}
	if len(bundle.TouchedFiles) != 2 || bundle.TouchedFiles[0] != "core/cmd/notchrelay/main.go" || bundle.TouchedFiles[1] != "core/internal/model/model.go" {
		t.Fatalf("expected filtered relative workspace files, got %v", bundle.TouchedFiles)
	}
	if !strings.Contains(bundle.Markdown, "初始化 NotchRelay") {
		t.Fatalf("missing goal in markdown:\n%s", bundle.Markdown)
	}
	if !strings.Contains(bundle.Markdown, "Continue directly from the current focus") {
		t.Fatalf("missing handoff instruction footer")
	}

	// Verify strict max-bytes truncation preserves valid UTF-8 even with CJK text.
	small := Distill(sess, Options{
		TargetAgent: model.AgentClaude,
		MaxTurns:    4,
		MaxBytes:    420,
		IncludeGit:  false,
		Now:         func() time.Time { return fixedNow },
	})
	if len(small.Markdown) > 420 {
		t.Fatalf("expected truncated markdown <= 420 bytes, got %d", len(small.Markdown))
	}
	if !utf8.ValidString(small.Markdown) {
		t.Fatalf("truncated markdown is not valid UTF-8")
	}
	if !strings.Contains(small.Markdown, "Continue directly from the current focus") {
		t.Fatalf("footer should be preserved even when truncated")
	}
}
