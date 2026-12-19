package handoff

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// TerminalApp identifies which macOS terminal emulator to launch.
type TerminalApp string

const (
	TerminalAuto     TerminalApp = "auto"
	TerminalApple    TerminalApp = "terminal"
	TerminalITerm2   TerminalApp = "iterm2"
)

// ParseTerminalApp validates and normalizes a terminal preference string.
func ParseTerminalApp(raw string) (TerminalApp, error) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "", "auto":
		return TerminalAuto, nil
	case "terminal", "terminal.app", "apple":
		return TerminalApple, nil
	case "iterm", "iterm2", "iterm.app":
		return TerminalITerm2, nil
	default:
		return "", fmt.Errorf("unknown terminal %q (expected auto, terminal, or iterm2)", raw)
	}
}

// ShellQuote wraps s in POSIX single quotes so paths and arguments never suffer shell injection or escaping bugs.
func ShellQuote(s string) string {
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

// EscapeAppleScriptString escapes backslashes and double quotes for safe embedding in an AppleScript string literal.
func EscapeAppleScriptString(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `"`, `\"`)
	return s
}

// DetectTerminalApp chooses iTerm2 when installed (in auto mode), otherwise macOS Terminal.app.
func DetectTerminalApp(pref TerminalApp) TerminalApp {
	if pref == TerminalApple || pref == TerminalITerm2 {
		return pref
	}
	if _, err := os.Stat("/Applications/iTerm.app"); err == nil {
		return TerminalITerm2
	}
	if home, err := os.UserHomeDir(); err == nil {
		if _, err := os.Stat(filepath.Join(home, "Applications", "iTerm.app")); err == nil {
			return TerminalITerm2
		}
	}
	return TerminalApple
}

// BuildTerminalShellCommand builds a single-line POSIX command that cds into workspace
// and launches the target CLI reading the exact handoff Markdown from handoffFilePath.
// Reading from disk via $(cat ...) preserves multi-line Markdown, CJK characters, backticks, and quotes cleanly.
func BuildTerminalShellCommand(target model.AgentKind, workspace, handoffFilePath string) (string, string) {
	var bin string
	switch target {
	case model.AgentCodex:
		bin = "codex"
	case model.AgentClaude:
		bin = "claude"
	case model.AgentAGY:
		return "", "Antigravity is GUI/session-driven: paste the clipboard handoff prompt directly into your AGY conversation."
	default:
		return "", fmt.Sprintf("terminal launch not supported for target %q", target)
	}

	var parts []string
	if ws := strings.TrimSpace(workspace); ws != "" {
		parts = append(parts, "cd "+ShellQuote(ws))
	}
	parts = append(parts, fmt.Sprintf("%s \"$(cat %s)\"", bin, ShellQuote(handoffFilePath)))
	return strings.Join(parts, " && "), ""
}

// BuildAppleScript returns an AppleScript snippet that opens a new interactive window in
// macOS Terminal or iTerm2 and runs shellCmd (preserving the user's interactive login PATH/.zshrc).
func BuildAppleScript(app TerminalApp, shellCmd string) string {
	escaped := EscapeAppleScriptString(shellCmd)
	if app == TerminalITerm2 {
		return fmt.Sprintf(
			"tell application \"iTerm\"\n"+
				"  activate\n"+
				"  set newWin to (create window with default profile)\n"+
				"  tell current session of newWin\n"+
				"    write text \"%s\"\n"+
				"  end tell\n"+
				"end tell",
			escaped,
		)
	}
	return fmt.Sprintf(
		"tell application \"Terminal\"\n"+
			"  activate\n"+
			"  do script \"%s\"\n"+
			"end tell",
		escaped,
	)
}

func launchInMacOSTerminal(app TerminalApp, shellCmd string) error {
	if runtime.GOOS != "darwin" {
		return fmt.Errorf("--open-terminal is only supported on macOS (current OS: %s)", runtime.GOOS)
	}
	resolved := DetectTerminalApp(app)
	script := BuildAppleScript(resolved, shellCmd)
	cmd := exec.Command("osascript", "-e", script)
	if out, err := cmd.CombinedOutput(); err != nil {
		msg := strings.TrimSpace(string(out))
		if msg != "" {
			return fmt.Errorf("osascript (%s): %s: %w", resolved, msg, err)
		}
		return fmt.Errorf("osascript (%s): %w", resolved, err)
	}
	return nil
}

// ensureTempHandoffFilePath places temporary terminal handoff prompts inside NotchRelay's
// cache directory (never polluting the user's git working tree).
func ensureTempHandoffFilePath(bundle *model.HandoffBundle) (string, error) {
	baseDir := strings.TrimSpace(os.Getenv("NOTCHRELAY_CACHE_DIR"))
	if baseDir == "" {
		if xdg := strings.TrimSpace(os.Getenv("XDG_CACHE_HOME")); xdg != "" {
			baseDir = filepath.Join(xdg, "notchrelay")
		} else if home, err := os.UserHomeDir(); err == nil && home != "" {
			baseDir = filepath.Join(home, ".cache", "notchrelay")
		} else {
			baseDir = filepath.Join(os.TempDir(), "notchrelay")
		}
	}
	dir := filepath.Join(baseDir, "handoffs")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	short := strings.TrimSpace(bundle.SessionID)
	if len(short) > 8 {
		short = short[:8]
	}
	if short == "" {
		short = "latest"
	}
	return filepath.Join(dir, fmt.Sprintf("handoff-%s.md", short)), nil
}

// ensureHandoffFilePath resolves a writable path for the handoff Markdown file when explicitly requested.
func ensureHandoffFilePath(bundle *model.HandoffBundle, explicitPath string) (string, error) {
	if strings.TrimSpace(explicitPath) != "" {
		return explicitPath, nil
	}
	if ws := strings.TrimSpace(bundle.Workspace); ws != "" {
		if info, err := os.Stat(ws); err == nil && info.IsDir() {
			return filepath.Join(ws, DefaultHandoffFilename), nil
		}
	}
	cacheDir, err := os.UserCacheDir()
	if err != nil || cacheDir == "" {
		cacheDir = os.TempDir()
	}
	dir := filepath.Join(cacheDir, "notchrelay")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	return filepath.Join(dir, DefaultHandoffFilename), nil
}
