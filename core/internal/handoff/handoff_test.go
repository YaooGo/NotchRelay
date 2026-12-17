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
