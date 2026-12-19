package distill

import (
	"bytes"
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// Options controls how a Session is distilled into a compact HandoffBundle.
type Options struct {
	TargetAgent       model.AgentKind
	MaxTurns          int
	MaxBytes          int
	IncludeGit        bool
	WorkspaceOverride string
	UserNote          string
	Now               func() time.Time
}

// Distill converts a parsed Session into a compact, noise-free HandoffBundle.
func Distill(sess *model.Session, opts Options) *model.HandoffBundle {
	if opts.MaxTurns <= 0 {
		opts.MaxTurns = 8
	}
	if opts.MaxBytes <= 0 {
		opts.MaxBytes = 6144
	}
	nowFn := opts.Now
	if nowFn == nil {
		nowFn = time.Now
	}

	workspace := strings.TrimSpace(opts.WorkspaceOverride)
	if workspace == "" {
		workspace = sess.Meta.Workspace
	}

	bundle := &model.HandoffBundle{
		SourceAgent:  sess.Meta.Agent,
		TargetAgent:  opts.TargetAgent,
		SessionID:    sess.Meta.ID,
		Workspace:    workspace,
		UserNote:     strings.TrimSpace(opts.UserNote),
		TouchedFiles: cleanTouchedFiles(sess.TouchedFiles, workspace, 12),
		GeneratedAt:  nowFn().UTC(),
	}

	// Extract primary goal (first prompt), current focus (latest substantive prompt),
	// and recent follow-up instructions.
	var userPrompts []string
	for _, t := range sess.Turns {
		if t.Role == "user" {
			if txt := cleanPromptText(t.Text); txt != "" {
				userPrompts = append(userPrompts, txt)
			}
		}
	}
	if len(userPrompts) > 0 {
		bundle.Goal = truncateRunes(userPrompts[0], 260)
		// Pick latest substantive prompt (>4 chars) as CurrentFocus if distinct from Goal.
		for i := len(userPrompts) - 1; i >= 1; i-- {
			if len([]rune(userPrompts[i])) >= 4 {
				bundle.CurrentFocus = truncateRunes(userPrompts[i], 280)
				break
			}
		}
		// Collect up to 5 most recent follow-up requests (excluding goal).
		start := len(userPrompts) - 5
		if start < 1 {
			start = 1
		}
		for i := start; i < len(userPrompts); i++ {
			bundle.RecentRequests = append(bundle.RecentRequests, truncateRunes(userPrompts[i], 200))
		}
	}

	// Capture recent high-signal turns (filtering out pure read/search noise without conclusions).
	var highSignal []model.Turn
	for _, t := range sess.Turns {
		if isHighSignalTurn(t) {
			highSignal = append(highSignal, t)
		}
	}
	if len(highSignal) > opts.MaxTurns {
		highSignal = highSignal[len(highSignal)-opts.MaxTurns:]
	}
	bundle.RecentTurns = highSignal

	// Enrich with live local git workspace state if available.
	if opts.IncludeGit && workspace != "" {
		bundle.GitBranch = runGit(workspace, "rev-parse", "--abbrev-ref", "HEAD")
		bundle.GitRecentCommits = runGit(workspace, "log", "-n", "5", "--oneline")
		bundle.GitStatus = runGit(workspace, "status", "--short")
		bundle.GitDiffStat = runGit(workspace, "diff", "--stat")
	}

	bundle.Markdown = renderMarkdown(bundle, opts.MaxBytes)
	return bundle
}

func renderMarkdown(b *model.HandoffBundle, maxBytes int) string {
	var sb strings.Builder

	targetLabel := string(b.TargetAgent)
	if b.TargetAgent != "" {
		targetLabel = b.TargetAgent.DisplayName()
	} else {
		targetLabel = "Next Agent"
	}

	sb.WriteString(fmt.Sprintf("# NotchRelay Context Handoff (%s -> %s)\n\n", b.SourceAgent.DisplayName(), targetLabel))

	sb.WriteString("## 1. Session Metadata\n")
	sb.WriteString(fmt.Sprintf("- **Source Agent**: %s (`%s`)\n", b.SourceAgent.DisplayName(), b.SourceAgent))
	sb.WriteString(fmt.Sprintf("- **Session ID**: `%s`\n", b.SessionID))
	if b.Workspace != "" {
		sb.WriteString(fmt.Sprintf("- **Workspace**: `%s`\n", b.Workspace))
	}
	if b.GitBranch != "" {
		sb.WriteString(fmt.Sprintf("- **Git Branch**: `%s`\n", b.GitBranch))
	}
	sb.WriteString(fmt.Sprintf("- **Generated At**: %s\n\n", b.GeneratedAt.Format(time.RFC3339)))

	if b.UserNote != "" {
		sb.WriteString("## Priority Handoff Note from User\n")
		sb.WriteString(fmt.Sprintf("> %s\n\n", singleLine(b.UserNote)))
	}

	if b.CurrentFocus != "" || b.Goal != "" || len(b.RecentRequests) > 0 {
		sb.WriteString("## 2. Active Task & Recent Requests\n")
		if b.CurrentFocus != "" {
			sb.WriteString(fmt.Sprintf("- **Current Focus**: %s\n", singleLine(b.CurrentFocus)))
		}
		if b.Goal != "" && b.Goal != b.CurrentFocus {
			sb.WriteString(fmt.Sprintf("- **Original Thread Goal**: %s\n", singleLine(b.Goal)))
		}
		if len(b.RecentRequests) > 0 {
			sb.WriteString("- **Recent User Requests**:\n")
			for _, req := range b.RecentRequests {
				sb.WriteString(fmt.Sprintf("  - %s\n", singleLine(req)))
			}
		}
		sb.WriteString("\n")
	}

	if b.GitRecentCommits != "" || b.GitStatus != "" || b.GitDiffStat != "" || len(b.TouchedFiles) > 0 {
		sb.WriteString("## 3. Workspace & Git State\n")
		if b.GitRecentCommits != "" {
			sb.WriteString("- **Recent Commits**:\n```text\n")
			sb.WriteString(truncateRunes(b.GitRecentCommits, 420))
			sb.WriteString("\n```\n")
		}
		if b.GitStatus != "" {
			sb.WriteString("- **Uncommitted Changes (`git status --short`)**:\n```text\n")
			sb.WriteString(truncateRunes(b.GitStatus, 600))
			sb.WriteString("\n```\n")
		}
		if b.GitDiffStat != "" {
			sb.WriteString("- **Diff Summary (`git diff --stat`)**:\n```text\n")
			sb.WriteString(truncateRunes(b.GitDiffStat, 600))
			sb.WriteString("\n```\n")
		}
		if len(b.TouchedFiles) > 0 {
			sb.WriteString("- **Recently Touched Project Files**:\n")
			for _, f := range b.TouchedFiles {
				sb.WriteString(fmt.Sprintf("  - `%s`\n", f))
			}
		}
		sb.WriteString("\n")
	}

	if len(b.RecentTurns) > 0 {
		sb.WriteString("## 4. Latest Progress & Decisions\n")
		for _, t := range b.RecentTurns {
			role := strings.ToUpper(t.Role)
			var parts []string
			if txt := cleanPromptText(t.Text); txt != "" {
				parts = append(parts, truncateRunes(singleLine(txt), 280))
			}
			if len(t.ToolCalls) > 0 {
				var calls []string
				for _, tc := range t.ToolCalls {
					if isNoiseTool(tc.Name) {
						continue
					}
					if tc.Summary != "" {
						calls = append(calls, fmt.Sprintf("%s(%s)", tc.Name, adapter.CleanTitle(tc.Summary, 48)))
					} else {
						calls = append(calls, tc.Name)
					}
					if len(calls) >= 3 {
						break
					}
				}
				if len(calls) > 0 {
					parts = append(parts, "actions: "+strings.Join(calls, ", "))
				}
			}
			if len(parts) > 0 {
				sb.WriteString(fmt.Sprintf("- **[%s]** %s\n", role, strings.Join(parts, " | ")))
			}
		}
		sb.WriteString("\n")
	}

	footer := "## 5. Handoff Instruction\nContinue directly from the current focus and workspace state above without re-doing completed commits or steps. Briefly confirm your next step before editing.\n"
	marker := "\n...(trimmed to fit handoff budget)\n\n"

	body := sb.String()
	if maxBytes > 0 && len(body)+len(footer) > maxBytes {
		budget := maxBytes - len(footer) - len(marker)
		if budget < 0 {
			budget = 0
		}
		body = truncateUTF8Bytes(body, budget) + marker
	}
	return body + footer
}

func isHighSignalTurn(t model.Turn) bool {
	if strings.TrimSpace(cleanPromptText(t.Text)) != "" {
		return true
	}
	for _, tc := range t.ToolCalls {
		if !isNoiseTool(tc.Name) {
			return true
		}
	}
	return false
}

func isNoiseTool(name string) bool {
	switch strings.ToLower(strings.TrimSpace(name)) {
	case "read_file", "view_file", "list_dir", "find_by_name", "grep_search", "update_steps", "manage_task":
		return true
	default:
		return false
	}
}

func cleanPromptText(s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return ""
	}
	// Strip inline attachment placeholder tags like [Image #1] when accompanied by text.
	trimmed := s
	for strings.HasPrefix(trimmed, "[Image #") {
		idx := strings.Index(trimmed, "]")
		if idx < 0 {
			break
		}
		trimmed = strings.TrimSpace(trimmed[idx+1:])
	}
	if trimmed != "" {
		return trimmed
	}
	return s
}

// cleanTouchedFiles filters out non-project scratch/system paths, converts workspace paths
// to crisp relative paths, deduplicates, and keeps the MOST RECENTLY touched files.
func cleanTouchedFiles(raw []string, workspace string, max int) []string {
	if len(raw) == 0 {
		return nil
	}
	cleanWS := ""
	if strings.TrimSpace(workspace) != "" {
		cleanWS = filepath.Clean(workspace)
	}

	var filtered []string
	seen := make(map[string]struct{}, len(raw))

	// Walk in reverse so most recently touched files win when capping at max.
	for i := len(raw) - 1; i >= 0; i-- {
		p := strings.TrimSpace(raw[i])
		if p == "" {
			continue
		}
		p = filepath.Clean(p)
		lower := strings.ToLower(p)
		if strings.Contains(lower, "chat-scratch") ||
			strings.Contains(lower, ".system_generated") ||
			strings.Contains(lower, "/applications/") ||
			strings.Contains(lower, "/library/application support/") ||
			strings.HasPrefix(lower, "/tmp/") ||
			strings.HasPrefix(lower, "/private/tmp/") ||
			strings.HasSuffix(lower, "skill.md") {
			continue
		}

		display := p
		if cleanWS != "" {
			if rel, err := filepath.Rel(cleanWS, p); err == nil && rel != "." && !strings.HasPrefix(rel, "..") {
				display = rel
			} else if filepath.IsAbs(p) {
				// Skip absolute paths outside the active workspace to avoid cross-project noise.
				continue
			}
		}

		if _, exists := seen[display]; exists {
			continue
		}
		seen[display] = struct{}{}
		filtered = append(filtered, display)
		if max > 0 && len(filtered) >= max {
			break
		}
	}

	// Reverse back to chronological order (oldest -> most recent).
	for i, j := 0, len(filtered)-1; i < j; i, j = i+1, j-1 {
		filtered[i], filtered[j] = filtered[j], filtered[i]
	}
	return filtered
}

func runGit(dir string, args ...string) string {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "git", args...)
	cmd.Dir = dir
	var out bytes.Buffer
	cmd.Stdout = &out
	if err := cmd.Run(); err != nil {
		return ""
	}
	return strings.TrimSpace(out.String())
}

func singleLine(s string) string {
	return strings.Join(strings.Fields(s), " ")
}

func truncateRunes(s string, max int) string {
	r := []rune(strings.TrimSpace(s))
	if max <= 0 || len(r) <= max {
		return string(r)
	}
	return string(r[:max-1]) + "…"
}

func truncateUTF8Bytes(s string, maxBytes int) string {
	if len(s) <= maxBytes {
		return s
	}
	// Back off to a valid UTF-8 rune boundary.
	b := []byte(s[:maxBytes])
	for len(b) > 0 && (b[len(b)-1]&0xC0) == 0x80 {
		b = b[:len(b)-1]
	}
	if len(b) > 0 && (b[len(b)-1]&0x80) != 0 {
		b = b[:len(b)-1]
	}
	return string(b)
}
