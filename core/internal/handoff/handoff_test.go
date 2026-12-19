package handoff

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

func TestDeliverClipboardFileAndLaunch(t *testing.T) {
	ws := t.TempDir()
	bundle := &model.HandoffBundle{
		SourceAgent: model.AgentAGY,
		TargetAgent: model.AgentCodex,
		SessionID:   "abc12345",
		Workspace:   ws,
		Markdown:    "# Handoff\nContinue work.",
	}

	var copied string
	var launchedDir, launchedBin string
	var launchedArgs []string

	res, err := Deliver(bundle, DeliveryOptions{
		CopyClipboard: true,
		WriteFile:     true,
		LaunchTarget:  true,
		ClipboardWriter: func(text string) error {
			copied = text
			return nil
		},
		CommandRunner: func(dir, name string, args ...string) error {
			launchedDir = dir
			launchedBin = name
			launchedArgs = args
			return nil
		},
	})
	if err != nil {
		t.Fatalf("Deliver failed: %v", err)
	}
	if !res.CopiedToClipboard || copied != bundle.Markdown {
		t.Fatalf("clipboard mismatch: copied=%q", copied)
	}
	expectedFile := filepath.Join(ws, DefaultHandoffFilename)
	if res.WrittenFilePath != expectedFile {
		t.Fatalf("expected written file %q, got %q", expectedFile, res.WrittenFilePath)
	}
	data, err := os.ReadFile(expectedFile)
	if err != nil || string(data) != bundle.Markdown {
		t.Fatalf("handoff file content mismatch: err=%v content=%q", err, string(data))
	}
	if launchedDir != ws || launchedBin != "codex" || len(launchedArgs) != 1 || launchedArgs[0] != bundle.Markdown {
		t.Fatalf("unexpected launch: dir=%q bin=%q args=%v", launchedDir, launchedBin, launchedArgs)
	}

	// Verify AGY target emits helpful note without invoking a nonexistent binary.
	name, _, note := BuildLaunchCommand(model.AgentAGY, "hi")
	if name != "" || !strings.Contains(note, "paste") {
		t.Fatalf("unexpected AGY launch behavior: name=%q note=%q", name, note)
	}
}

func TestOpenTerminalCommandAndAppleScript(t *testing.T) {
	t.Setenv("NOTCHRELAY_CACHE_DIR", t.TempDir())
	ws := filepath.Join(t.TempDir(), "my 'quoted' project")
	if err := os.MkdirAll(ws, 0o755); err != nil {
		t.Fatal(err)
	}

	bundle := &model.HandoffBundle{
		SourceAgent: model.AgentAGY,
		TargetAgent: model.AgentClaude,
		SessionID:   "def67890",
		Workspace:   ws,
		Markdown:    "# Handoff\nContinue `claude` with 中文 & \"quotes\".",
	}

	var gotApp TerminalApp
	var gotCmd string
	res, err := Deliver(bundle, DeliveryOptions{
		CopyClipboard: true,
		OpenTerminal:  true,
		Terminal:      TerminalITerm2,
		ClipboardWriter: func(string) error {
			return nil
		},
		TerminalLauncher: func(app TerminalApp, shellCmd string) error {
			gotApp = app
			gotCmd = shellCmd
			return nil
		},
	})
	if err != nil {
		t.Fatalf("Deliver with OpenTerminal failed: %v", err)
	}
	if gotApp != TerminalITerm2 || res.OpenedTerminal != string(TerminalITerm2) {
		t.Fatalf("expected iterm2 terminal launch, got app=%q res=%+v", gotApp, res)
	}
	if !strings.Contains(gotCmd, `cd '`) || !strings.Contains(gotCmd, `'\''quoted'\''`) || !strings.Contains(gotCmd, `claude "$(cat `) {
		t.Fatalf("unexpected shell command: %s", gotCmd)
	}
	if _, err := os.Stat(res.WrittenFilePath); err != nil {
		t.Fatalf("expected handoff file to exist at %q: %v", res.WrittenFilePath, err)
	}
	// Ensure OpenTerminal without WriteFile did NOT pollute the git workspace.
	if _, err := os.Stat(filepath.Join(ws, DefaultHandoffFilename)); err == nil {
		t.Fatalf("OpenTerminal without WriteFile should not write %s into workspace", DefaultHandoffFilename)
	}

	// Verify AppleScript escaping for both Terminal.app and iTerm2
	itermScript := BuildAppleScript(TerminalITerm2, gotCmd)
	if !strings.Contains(itermScript, `tell application "iTerm"`) || !strings.Contains(itermScript, `write text "`) {
		t.Fatalf("unexpected iTerm AppleScript:\n%s", itermScript)
	}
	termScript := BuildAppleScript(TerminalApple, gotCmd)
	if !strings.Contains(termScript, `tell application "Terminal"`) || !strings.Contains(termScript, `do script "`) {
		t.Fatalf("unexpected Terminal AppleScript:\n%s", termScript)
	}

	// Verify AGY target falls back cleanly without failing or launching a terminal.
	agyBundle := &model.HandoffBundle{
		SourceAgent: model.AgentCodex,
		TargetAgent: model.AgentAGY,
		SessionID:   "agy11111",
		Workspace:   ws,
		Markdown:    "# Handoff",
	}
	called := false
	agyRes, err := Deliver(agyBundle, DeliveryOptions{
		CopyClipboard: true,
		OpenTerminal:  true,
		Terminal:      TerminalApple,
		ClipboardWriter: func(string) error {
			return nil
		},
		TerminalLauncher: func(TerminalApp, string) error {
			called = true
			return nil
		},
	})
	if err != nil {
		t.Fatalf("AGY OpenTerminal should gracefully fall back, got err: %v", err)
	}
	if called || agyRes.OpenedTerminal != "" || len(agyRes.Notes) == 0 {
		t.Fatalf("expected AGY fallback note with no terminal launch, got called=%v res=%+v", called, agyRes)
	}
}
