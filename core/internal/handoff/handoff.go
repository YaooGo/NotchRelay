package handoff

import (
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strings"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

const DefaultHandoffFilename = ".notchrelay-handoff.md"

// DeliveryOptions configures how a HandoffBundle is delivered to the target agent.
type DeliveryOptions struct {
	CopyClipboard bool
	WriteFile     bool
	FilePath      string
	LaunchTarget  bool
	OpenTerminal  bool
	Terminal      TerminalApp

	// ClipboardWriter overrides OS clipboard writing (useful for deterministic unit tests).
	ClipboardWriter func(text string) error
	// CommandRunner overrides launching target agent CLIs (useful for unit tests).
	CommandRunner func(dir string, name string, args ...string) error
	// TerminalLauncher overrides opening a macOS Terminal/iTerm2 window (useful for unit tests).
	TerminalLauncher func(app TerminalApp, shellCmd string) error
}

// DeliveryResult summarizes what actions were executed during delivery.
type DeliveryResult struct {
	CopiedToClipboard bool     `json:"copied_to_clipboard"`
	WrittenFilePath   string   `json:"written_file_path,omitempty"`
	LaunchedCommand   []string `json:"launched_command,omitempty"`
	OpenedTerminal    string   `json:"opened_terminal,omitempty"`
	TerminalCommand   string   `json:"terminal_command,omitempty"`
	Notes             []string `json:"notes,omitempty"`
}

// Deliver executes clipboard copy, optional handoff file writing, and optional target CLI launch.
func Deliver(bundle *model.HandoffBundle, opts DeliveryOptions) (*DeliveryResult, error) {
	res := &DeliveryResult{}

	if opts.CopyClipboard {
		writer := opts.ClipboardWriter
		if writer == nil {
			writer = writeSystemClipboard
		}
		if err := writer(bundle.Markdown); err != nil {
			return res, fmt.Errorf("copy to clipboard: %w", err)
		}
		res.CopiedToClipboard = true
	}

	var terminalPromptPath string
	if opts.WriteFile || opts.FilePath != "" {
		outPath, err := ensureHandoffFilePath(bundle, opts.FilePath)
		if err != nil {
			return res, fmt.Errorf("resolve handoff file path: %w", err)
		}
		if err := os.WriteFile(outPath, []byte(bundle.Markdown), 0o644); err != nil {
			return res, fmt.Errorf("write handoff file %s: %w", outPath, err)
		}
		res.WrittenFilePath = outPath
		terminalPromptPath = outPath
	} else if opts.OpenTerminal {
		// Write temporary prompt into NotchRelay's cache directory instead of the user's git
		// workspace so `git status` stays completely clean.
		tmpPath, err := ensureTempHandoffFilePath(bundle)
		if err != nil {
			return res, fmt.Errorf("resolve temp handoff file path: %w", err)
		}
		if err := os.WriteFile(tmpPath, []byte(bundle.Markdown), 0o600); err != nil {
			return res, fmt.Errorf("write temp handoff file %s: %w", tmpPath, err)
		}
		res.WrittenFilePath = tmpPath
		terminalPromptPath = tmpPath
	}

	if opts.OpenTerminal {
		shellCmd, note := BuildTerminalShellCommand(bundle.TargetAgent, bundle.Workspace, terminalPromptPath)
		if note != "" {
			res.Notes = append(res.Notes, note)
		}
		if shellCmd != "" {
			resolvedApp := DetectTerminalApp(opts.Terminal)
			launcher := opts.TerminalLauncher
			if launcher == nil {
				launcher = launchInMacOSTerminal
			}
			if err := launcher(resolvedApp, shellCmd); err != nil {
				return res, fmt.Errorf("open terminal (%s): %w", resolvedApp, err)
			}
			res.OpenedTerminal = string(resolvedApp)
			res.TerminalCommand = shellCmd
		}
	} else if opts.LaunchTarget {
		cmdName, cmdArgs, note := BuildLaunchCommand(bundle.TargetAgent, bundle.Markdown)
		if note != "" {
			res.Notes = append(res.Notes, note)
		}
		if cmdName != "" {
			runner := opts.CommandRunner
			if runner == nil {
				runner = runInteractiveCommand
			}
			if err := runner(bundle.Workspace, cmdName, cmdArgs...); err != nil {
				return res, fmt.Errorf("launch %s: %w", cmdName, err)
			}
			res.LaunchedCommand = append([]string{cmdName}, cmdArgs...)
		}
	}

	return res, nil
}

// BuildLaunchCommand constructs the CLI invocation for supported target agents.
func BuildLaunchCommand(target model.AgentKind, prompt string) (name string, args []string, note string) {
	switch target {
	case model.AgentCodex:
		return "codex", []string{prompt}, ""
	case model.AgentClaude:
		return "claude", []string{prompt}, ""
	case model.AgentAGY:
		return "", nil, "Antigravity is GUI/session-driven: paste the clipboard handoff prompt directly into your AGY conversation."
	default:
		return "", nil, fmt.Sprintf("automatic launch not configured for %q", target)
	}
}

func writeSystemClipboard(text string) error {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "darwin":
		cmd = exec.Command("pbcopy")
	case "linux":
		if _, err := exec.LookPath("wl-copy"); err == nil {
			cmd = exec.Command("wl-copy")
		} else if _, err := exec.LookPath("xclip"); err == nil {
			cmd = exec.Command("xclip", "-selection", "clipboard")
		} else {
			return fmt.Errorf("no clipboard binary found (tried wl-copy, xclip)")
		}
	default:
		return fmt.Errorf("clipboard copy unsupported on %s", runtime.GOOS)
	}
	cmd.Stdin = strings.NewReader(text)
	return cmd.Run()
}

func runInteractiveCommand(dir, name string, args ...string) error {
	cmd := exec.Command(name, args...)
	if dir != "" {
		cmd.Dir = dir
	}
	cmd.Stdin = os.Stdin
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}
