package distill

import (
	"bytes"
	"context"
	"fmt"
	"os/exec"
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
	Now               func() time.Time
}

// Distill converts a parsed Session into a compact, token-efficient HandoffBundle.
func Distill(sess *model.Session, opts Options) *model.HandoffBundle {
	if opts.MaxTurns <= 0 {
		opts.MaxTurns = 6
	}
	if opts.MaxBytes <= 0 {
		opts.MaxBytes = 4096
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
		TouchedFiles: limitSlice(sess.TouchedFiles, 15),
		GeneratedAt:  nowFn().UTC(),
	}

	// Extract goal (first user prompt) and latest user requests.
	var userPrompts []string
	for _, t := range sess.Turns {
		if t.Role == "user" && strings.TrimSpace(t.Text) != "" {
			userPrompts = append(userPrompts, strings.TrimSpace(t.Text))
		}
	}
	if len(userPrompts) > 0 {
		bundle.Goal = truncateRunes(userPrompts[0], 320)
		// Collect up to 4 most recent follow-up requests (excluding goal if identical).
		start := len(userPrompts) - 4
		if start < 1 {
			start = 1
		}
		for i := start; i < len(userPrompts); i++ {
			bundle.RecentRequests = append(bundle.RecentRequests, truncateRunes(userPrompts[i], 220))
		}
	}

	// Capture recent turns (user + assistant messages/tool calls).
	if len(sess.Turns) > 0 {
		start := len(sess.Turns) - opts.MaxTurns
		if start < 0 {
			start = 0
		}
		bundle.RecentTurns = append([]model.Turn(nil), sess.Turns[start:]...)
	}

	// Enrich with local git workspace state if available.
	if opts.IncludeGit && workspace != "" {
		bundle.GitBranch = runGit(workspace, "rev-parse", "--abbrev-ref", "HEAD")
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

	if b.Goal != "" || len(b.RecentRequests) > 0 {
		sb.WriteString("## 2. Goal & User Requests\n")
		if b.Goal != "" {
			sb.WriteString(fmt.Sprintf("- **Primary Goal**: %s\n", singleLine(b.Goal)))
		}
		if len(b.RecentRequests) > 0 {
			sb.WriteString("- **Recent Instructions**:\n")
			for _, req := range b.RecentRequests {
				sb.WriteString(fmt.Sprintf("  - %s\n", singleLine(req)))
			}
		}
		sb.WriteString("\n")
	}

	if b.GitStatus != "" || b.GitDiffStat != "" || len(b.TouchedFiles) > 0 {
		sb.WriteString("## 3. Current Workspace State\n")
		if len(b.TouchedFiles) > 0 {
			sb.WriteString("- **Touched Files**:\n")
			for _, f := range b.TouchedFiles {
				sb.WriteString(fmt.Sprintf("  - `%s`\n", f))
			}
		}
		if b.GitStatus != "" {
			sb.WriteString("- **Git Status (`git status --short`)**:\n```text\n")
			sb.WriteString(truncateRunes(b.GitStatus, 600))
			sb.WriteString("\n```\n")
		}
		if b.GitDiffStat != "" {
			sb.WriteString("- **Git Diff (`git diff --stat`)**:\n```text\n")
			sb.WriteString(truncateRunes(b.GitDiffStat, 600))
			sb.WriteString("\n```\n")
		}
		sb.WriteString("\n")
	}

	if len(b.RecentTurns) > 0 {
		sb.WriteString("## 4. Recent Decisions & Tool Actions\n")
		for _, t := range b.RecentTurns {
			role := strings.ToUpper(t.Role)
			var parts []string
			if txt := strings.TrimSpace(t.Text); txt != "" {
				parts = append(parts, truncateRunes(singleLine(txt), 240))
			}
			if len(t.ToolCalls) > 0 {
				var calls []string
				for _, tc := range t.ToolCalls {
					if tc.Summary != "" {
						calls = append(calls, fmt.Sprintf("%s(%s)", tc.Name, adapter.CleanTitle(tc.Summary, 48)))
					} else {
						calls = append(calls, tc.Name)
					}
				}
				parts = append(parts, "tools: "+strings.Join(calls, ", "))
			}
			if len(parts) > 0 {
				sb.WriteString(fmt.Sprintf("- **[%s]** %s\n", role, strings.Join(parts, " | ")))
			}
		}
		sb.WriteString("\n")
	}

	footer := "## 5. Handoff Instruction\nContinue directly from the state above without re-doing completed steps.\n"
	marker := "\n...(truncated to fit handoff budget)\n\n"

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

func limitSlice(in []string, max int) []string {
	if len(in) <= max {
		return append([]string(nil), in...)
	}
	return append([]string(nil), in[:max]...)
}
