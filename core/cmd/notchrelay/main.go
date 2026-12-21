package main

import (
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"
	"text/tabwriter"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/adapter/agy"
	"github.com/YaooGo/NotchRelay/core/internal/adapter/claude"
	"github.com/YaooGo/NotchRelay/core/internal/adapter/codex"
	"github.com/YaooGo/NotchRelay/core/internal/config"
	"github.com/YaooGo/NotchRelay/core/internal/distill"
	"github.com/YaooGo/NotchRelay/core/internal/handoff"
	"github.com/YaooGo/NotchRelay/core/internal/model"
	"github.com/YaooGo/NotchRelay/core/internal/quota"
	"github.com/YaooGo/NotchRelay/core/internal/usage"
)

//go:embed VERSION
var rawVersion string

var version = strings.TrimSpace(rawVersion)

func main() {
	if err := run(os.Args[1:], os.Stdout, os.Stderr); err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func newRegistry(cfg *config.Config) *adapter.Registry {
	return adapter.NewRegistry(
		agy.New(cfg.AGYDirs, func(w time.Duration) int64 { return cfg.BudgetForWindow(model.AgentAGY, w) }),
		codex.New(cfg.CodexDir, func(w time.Duration) int64 { return cfg.BudgetForWindow(model.AgentCodex, w) }),
		claude.New(cfg.ClaudeDir, func(w time.Duration) int64 { return cfg.BudgetForWindow(model.AgentClaude, w) }),
	)
}

func run(args []string, stdout, stderr io.Writer) error {
	if len(args) == 0 {
		printHelp(stdout)
		return nil
	}

	cfg := config.Load()
	reg := newRegistry(cfg)

	switch args[0] {
	case "ls", "list":
		return runLS(reg, args[1:], stdout, stderr)
	case "usage":
		return runUsage(reg, args[1:], stdout, stderr)
	case "providers", "status":
		return runProviders(args[1:], stdout, stderr)
	case "handoff":
		return runHandoff(reg, args[1:], stdout, stderr)
	case "inspect":
		return runInspect(reg, args[1:], stdout, stderr)
	case "version", "--version", "-v":
		fmt.Fprintf(stdout, "notchrelay %s\n", version)
		return nil
	case "help", "--help", "-h":
		printHelp(stdout)
		return nil
	default:
		printHelp(stderr)
		return fmt.Errorf("unknown subcommand %q", args[0])
	}
}

func printHelp(w io.Writer) {
	fmt.Fprint(w, `notchrelay — Local AI coding agent context handoff & quota HUD engine

Usage:
  notchrelay <command> [flags]

Commands:
  ls         List recent local sessions across AGY, Codex CLI, and Claude Code
  usage      Show live quota & rolling-window token usage (--json for macOS HUD)
  providers  Probe local CLI install/login state & real-time quota balances
  handoff    Distill a session into a compact handoff bundle for another agent
  inspect    Inspect parsed turns and metadata for a single session
  version    Print CLI version

Examples:
  notchrelay providers
  notchrelay ls --limit 10
  notchrelay usage --window 5h --json
  notchrelay usage --refresh
  notchrelay handoff --from agy --to codex --stdout
  notchrelay handoff --from codex --to claude --write-file
`)
}

func runLS(reg *adapter.Registry, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("ls", flag.ContinueOnError)
	fs.SetOutput(stderr)
	agentFlag := fs.String("agent", "", "Filter by agent (agy, codex, claude)")
	limitFlag := fs.Int("limit", 12, "Maximum number of sessions to list")
	jsonFlag := fs.Bool("json", false, "Output JSON")
	demoFlag := fs.Bool("demo", false, "Use built-in demo data (no local logs required)")
	if err := fs.Parse(args); err != nil {
		return err
	}

	var filter model.AgentKind
	if strings.TrimSpace(*agentFlag) != "" {
		k, err := model.ParseAgentKind(*agentFlag)
		if err != nil {
			return err
		}
		filter = k
	}

	var sessions []model.SessionMeta
	var err error
	if *demoFlag {
		for _, s := range usage.DemoSessions(time.Now().UTC()) {
			if filter == "" || s.Agent == filter {
				sessions = append(sessions, s)
			}
		}
		if *limitFlag > 0 && len(sessions) > *limitFlag {
			sessions = sessions[:*limitFlag]
		}
	} else {
		sessions, err = reg.DiscoverAll(filter, *limitFlag)
		if err != nil {
			return err
		}
	}

	if *jsonFlag {
		return writeJSON(stdout, sessions)
	}

	if len(sessions) == 0 {
		fmt.Fprintln(stdout, "No local sessions found.")
		return nil
	}

	tw := tabwriter.NewWriter(stdout, 0, 2, 2, ' ', 0)
	fmt.Fprintln(tw, "AGENT\tSESSION\tUPDATED\tTOKENS\tWORKSPACE\tTITLE")
	for _, s := range sessions {
		ws := shortenPath(s.Workspace, 28)
		if ws == "" {
			ws = "-"
		}
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\t%s\n",
			s.Agent,
			shortID(s.ID),
			humanAge(s.UpdatedAt),
			formatTokens(s.Tokens.TotalTokens),
			ws,
			adapter.CleanTitle(s.Title, 44),
		)
	}
	return tw.Flush()
}

func runUsage(reg *adapter.Registry, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("usage", flag.ContinueOnError)
	fs.SetOutput(stderr)
	windowFlag := fs.String("window", "5h", "Rolling window duration (e.g., 5h, 24h, 168h)")
	jsonFlag := fs.Bool("json", false, "Output versioned JSON schema for macOS Notch app")
	demoFlag := fs.Bool("demo", false, "Use built-in demo data (no local logs required)")
	refreshFlag := fs.Bool("refresh", false, "Bypass quota cache and probe live agent CLIs now")
	noLiveFlag := fs.Bool("no-live", false, "Disable live CLI/RPC quota probes (local logs only)")
	if err := fs.Parse(args); err != nil {
		return err
	}

	win, err := time.ParseDuration(*windowFlag)
	if err != nil || win <= 0 {
		return fmt.Errorf("invalid --window duration %q", *windowFlag)
	}

	var report *model.UsageReport
	if *demoFlag {
		report = usage.DemoReport(win, *windowFlag, time.Now().UTC())
	} else {
		report, err = usage.AggregateWithOptions(context.Background(), reg, win, *windowFlag, time.Now, usage.AggregateOptions{
			LiveQuota:    !*noLiveFlag,
			ForceRefresh: *refreshFlag,
		})
		if err != nil {
			return err
		}
	}

	if *jsonFlag {
		return writeJSON(stdout, report)
	}

	fmt.Fprintf(stdout, "NotchRelay Usage (rolling window: %s)\n\n", report.Window)
	tw := tabwriter.NewWriter(stdout, 0, 2, 2, ' ', 0)
	fmt.Fprintln(tw, "AGENT\tSESSIONS\tTOKENS (IN / OUT / CACHE)\tQUOTA BAR\tDETAILS")
	for _, a := range report.Agents {
		if !a.Available {
			fmt.Fprintf(tw, "%s\t-\t-\t[not connected]\t-\n", a.DisplayName)
			continue
		}
		tokStr := fmt.Sprintf("%s (%s / %s / %s)",
			formatTokens(a.Tokens.TotalTokens),
			formatTokens(a.Tokens.InputTokens),
			formatTokens(a.Tokens.OutputTokens),
			formatTokens(a.Tokens.CacheReadTokens),
		)
		detail := fmt.Sprintf("budget %s", formatTokens(a.BudgetTokens))
		if a.RateLimitPrimary != nil {
			rem5h := 100 - a.RateLimitPrimary.UsedPercent
			if rem5h < 0 {
				rem5h = 0
			}
			parts := []string{fmt.Sprintf("5h left=%.0f%%", rem5h)}
			if a.RateLimitPrimary.ResetsAt != nil {
				if rem := time.Until(*a.RateLimitPrimary.ResetsAt); rem > 0 {
					parts = append(parts, fmt.Sprintf("resets %s", shortDuration(rem)))
				}
			}
			if a.RateLimitSecondary != nil {
				rem7d := 100 - a.RateLimitSecondary.UsedPercent
				if rem7d < 0 {
					rem7d = 0
				}
				parts = append(parts, fmt.Sprintf("7d left=%.0f%%", rem7d))
			}
			if a.PlanType != "" {
				parts = append(parts, "plan="+a.PlanType)
			}
			if a.QuotaSource != "" {
				parts = append(parts, "["+a.QuotaSource+"]")
			}
			detail = strings.Join(parts, " · ")
		} else if a.Tokens.CostUSD > 0 {
			detail = fmt.Sprintf("$%.4f | %s", a.Tokens.CostUSD, detail)
		}
		fmt.Fprintf(tw, "%s\t%d\t%s\t%s\t%s\n",
			a.DisplayName,
			a.SessionCount,
			tokStr,
			renderBar(a.BudgetUsedPercent, 14),
			detail,
		)
	}
	if err := tw.Flush(); err != nil {
		return err
	}

	if report.ActiveSession != nil {
		fmt.Fprintf(stdout, "\nActive Session: [%s] %s (%s)\n",
			report.ActiveSession.Agent,
			adapter.CleanTitle(report.ActiveSession.Title, 60),
			humanAge(report.ActiveSession.UpdatedAt),
		)
	}
	return nil
}

func runProviders(args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("providers", flag.ContinueOnError)
	fs.SetOutput(stderr)
	jsonFlag := fs.Bool("json", false, "Output structured JSON provider status")
	refreshFlag := fs.Bool("refresh", false, "Bypass cache and probe all providers now")
	if err := fs.Parse(args); err != nil {
		return err
	}

	now := time.Now().UTC()
	snap := quota.FetchAll(context.Background(), quota.Options{
		ForceRefresh: *refreshFlag,
		Now:          func() time.Time { return now },
	})

	report := &model.ProvidersReport{
		SchemaVersion: usage.SchemaVersion,
		GeneratedAt:   now,
		Providers:     make([]model.ProviderStatus, 0, len(model.AllAgents())),
	}
	for _, kind := range model.AllAgents() {
		if st, ok := snap.Providers[kind]; ok && st != nil {
			report.Providers = append(report.Providers, *st)
		} else {
			report.Providers = append(report.Providers, model.ProviderStatus{
				Agent:          kind,
				DisplayName:    kind.DisplayName(),
				QuotaSource:    quota.SourceDisconnected,
				LoginCommand:   quota.LoginCommandFor(kind),
				InstallCommand: quota.InstallCommandFor(kind),
				CheckedAt:      now,
			})
		}
	}

	if *jsonFlag {
		return writeJSON(stdout, report)
	}

	fmt.Fprintln(stdout, "NotchRelay Providers")
	fmt.Fprintln(stdout)
	tw := tabwriter.NewWriter(stdout, 0, 2, 2, ' ', 0)
	fmt.Fprintln(tw, "AGENT\tSTATUS\tACCOUNT\t5H LEFT\t7D LEFT\tSOURCE")
	for _, p := range report.Providers {
		status := "Not installed"
		if p.Installed && p.Authenticated {
			status = "Connected"
		} else if p.Installed {
			status = "Not signed in"
		}
		acct := p.AccountLabel
		if acct == "" {
			acct = p.PlanType
		}
		if acct == "" {
			acct = "-"
		}
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\t%s\n",
			p.DisplayName,
			status,
			acct,
			formatWindowLeft(p.RateLimitPrimary),
			formatWindowLeft(p.RateLimitSecondary),
			p.QuotaSource,
		)
	}
	return tw.Flush()
}

func formatWindowLeft(w *model.RateLimitWindow) string {
	if w == nil {
		return "-"
	}
	left := 100 - w.UsedPercent
	if left < 0 {
		left = 0
	}
	if left > 100 {
		left = 100
	}
	if w.ResetsAt != nil {
		if rem := time.Until(*w.ResetsAt); rem > 0 {
			return fmt.Sprintf("%.0f%% (%s)", left, shortDuration(rem))
		}
	}
	return fmt.Sprintf("%.0f%%", left)
}

func shortDuration(d time.Duration) string {
	if d < time.Minute {
		return "<1m"
	}
	hours := int(d.Hours())
	mins := int(d.Minutes()) % 60
	if hours >= 24 {
		days := hours / 24
		remH := hours % 24
		return fmt.Sprintf("%dd%dh", days, remH)
	}
	if hours > 0 {
		return fmt.Sprintf("%dh%dm", hours, mins)
	}
	return fmt.Sprintf("%dm", mins)
}

func runHandoff(reg *adapter.Registry, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("handoff", flag.ContinueOnError)
	fs.SetOutput(stderr)
	fromFlag := fs.String("from", "", "Source agent (agy, codex, claude); defaults to most recently active agent")
	toFlag := fs.String("to", "", "Target agent (agy, codex, claude)")
	sessionFlag := fs.String("session", "", "Source session ID or prefix; defaults to latest session")
	workspaceFlag := fs.String("workspace", "", "Override workspace path for git status/diff enrichment")
	noteFlag := fs.String("note", "", "Optional high-priority instruction note appended for the next agent")
	maxTurnsFlag := fs.Int("max-turns", 8, "Max recent high-signal turns to include")
	maxBytesFlag := fs.Int("max-bytes", 6144, "Max markdown payload bytes")
	noGitFlag := fs.Bool("no-git", false, "Skip git status and git diff enrichment")
	clipboardFlag := fs.Bool("clipboard", true, "Copy handoff markdown to system clipboard")
	writeFileFlag := fs.Bool("write-file", false, "Write .notchrelay-handoff.md into workspace")
	fileFlag := fs.String("file", "", "Explicit file path to write handoff markdown")
	stdoutFlag := fs.Bool("stdout", false, "Print handoff markdown to stdout")
	launchFlag := fs.Bool("launch", false, "Launch target agent CLI directly in current terminal")
	openTerminalFlag := fs.Bool("open-terminal", false, "Open a new macOS Terminal/iTerm2 window in workspace and launch target CLI")
	terminalFlag := fs.String("terminal", "auto", "Terminal app for --open-terminal (auto, terminal, iterm2)")
	jsonFlag := fs.Bool("json", false, "Output structured JSON bundle and delivery result")
	if err := fs.Parse(args); err != nil {
		return err
	}

	termApp, err := handoff.ParseTerminalApp(*terminalFlag)
	if err != nil {
		return err
	}

	var srcKind model.AgentKind
	if strings.TrimSpace(*fromFlag) != "" {
		k, err := model.ParseAgentKind(*fromFlag)
		if err != nil {
			return err
		}
		srcKind = k
	} else {
		recent, err := reg.DiscoverAll("", 1)
		if err != nil || len(recent) == 0 {
			return errors.New("no local sessions found; specify --from <agent>")
		}
		srcKind = recent[0].Agent
	}

	var dstKind model.AgentKind
	if strings.TrimSpace(*toFlag) != "" {
		k, err := model.ParseAgentKind(*toFlag)
		if err != nil {
			return err
		}
		dstKind = k
	}

	srcAdapter, err := reg.Get(srcKind)
	if err != nil {
		return err
	}

	var sess *model.Session
	if strings.TrimSpace(*sessionFlag) != "" {
		sess, err = srcAdapter.Load(strings.TrimSpace(*sessionFlag))
		if err != nil {
			return err
		}
	} else {
		metas, err := srcAdapter.Discover(1)
		if err != nil || len(metas) == 0 {
			return fmt.Errorf("no %s sessions found", srcKind)
		}
		sess, err = srcAdapter.Load(metas[0].ID)
		if err != nil {
			return err
		}
	}

	bundle := distill.Distill(sess, distill.Options{
		TargetAgent:       dstKind,
		MaxTurns:          *maxTurnsFlag,
		MaxBytes:          *maxBytesFlag,
		IncludeGit:        !*noGitFlag,
		WorkspaceOverride: *workspaceFlag,
		UserNote:          *noteFlag,
	})

	deliveryRes, err := handoff.Deliver(bundle, handoff.DeliveryOptions{
		CopyClipboard: *clipboardFlag && !*stdoutFlag && !*jsonFlag || (*clipboardFlag && isFlagPassed(fs, "clipboard")),
		WriteFile:     *writeFileFlag,
		FilePath:      *fileFlag,
		LaunchTarget:  *launchFlag,
		OpenTerminal:  *openTerminalFlag,
		Terminal:      termApp,
	})
	if err != nil {
		return err
	}

	if *jsonFlag {
		return writeJSON(stdout, map[string]interface{}{
			"bundle":   bundle,
			"delivery": deliveryRes,
		})
	}

	if *stdoutFlag {
		fmt.Fprint(stdout, bundle.Markdown)
		return nil
	}

	fmt.Fprintf(stdout, "Handoff prepared: %s (%s) -> %s\n",
		bundle.SourceAgent.DisplayName(),
		shortID(bundle.SessionID),
		targetName(bundle.TargetAgent),
	)
	if bundle.Workspace != "" {
		fmt.Fprintf(stdout, "Workspace: %s\n", bundle.Workspace)
	}
	fmt.Fprintf(stdout, "Payload size: %d bytes\n", len(bundle.Markdown))
	if deliveryRes.CopiedToClipboard {
		fmt.Fprintln(stdout, "Clipboard: copied")
	}
	if deliveryRes.WrittenFilePath != "" {
		fmt.Fprintf(stdout, "File written: %s\n", deliveryRes.WrittenFilePath)
	}
	if deliveryRes.OpenedTerminal != "" {
		fmt.Fprintf(stdout, "Terminal launched: %s\n", deliveryRes.OpenedTerminal)
	}
	for _, n := range deliveryRes.Notes {
		fmt.Fprintf(stdout, "Note: %s\n", n)
	}
	return nil
}

func runInspect(reg *adapter.Registry, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("inspect", flag.ContinueOnError)
	fs.SetOutput(stderr)
	agentFlag := fs.String("agent", "", "Agent to inspect (agy, codex, claude)")
	sessionFlag := fs.String("session", "", "Session ID or prefix (defaults to latest)")
	jsonFlag := fs.Bool("json", false, "Output full session JSON")
	if err := fs.Parse(args); err != nil {
		return err
	}

	var kind model.AgentKind
	if strings.TrimSpace(*agentFlag) != "" {
		k, err := model.ParseAgentKind(*agentFlag)
		if err != nil {
			return err
		}
		kind = k
	} else {
		recent, err := reg.DiscoverAll("", 1)
		if err != nil || len(recent) == 0 {
			return errors.New("no local sessions found")
		}
		kind = recent[0].Agent
	}

	a, err := reg.Get(kind)
	if err != nil {
		return err
	}

	var sess *model.Session
	if strings.TrimSpace(*sessionFlag) != "" {
		sess, err = a.Load(strings.TrimSpace(*sessionFlag))
	} else {
		metas, dErr := a.Discover(1)
		if dErr != nil || len(metas) == 0 {
			return fmt.Errorf("no %s sessions found", kind)
		}
		sess, err = a.Load(metas[0].ID)
	}
	if err != nil {
		return err
	}

	if *jsonFlag {
		return writeJSON(stdout, sess)
	}

	fmt.Fprintf(stdout, "Agent:     %s\n", sess.Meta.Agent.DisplayName())
	fmt.Fprintf(stdout, "Session:   %s\n", sess.Meta.ID)
	fmt.Fprintf(stdout, "Title:     %s\n", sess.Meta.Title)
	fmt.Fprintf(stdout, "Model:     %s\n", sess.Meta.Model)
	fmt.Fprintf(stdout, "Workspace: %s\n", sess.Meta.Workspace)
	fmt.Fprintf(stdout, "Updated:   %s\n", sess.Meta.UpdatedAt.Format(time.RFC3339))
	fmt.Fprintf(stdout, "Turns:     %d\n", len(sess.Turns))
	fmt.Fprintf(stdout, "Tokens:    total=%s in=%s out=%s cache=%s\n",
		formatTokens(sess.Meta.Tokens.TotalTokens),
		formatTokens(sess.Meta.Tokens.InputTokens),
		formatTokens(sess.Meta.Tokens.OutputTokens),
		formatTokens(sess.Meta.Tokens.CacheReadTokens),
	)
	return nil
}

func isFlagPassed(fs *flag.FlagSet, name string) bool {
	passed := false
	fs.Visit(func(f *flag.Flag) {
		if f.Name == name {
			passed = true
		}
	})
	return passed
}

func writeJSON(w io.Writer, v interface{}) error {
	enc := json.NewEncoder(w)
	enc.SetIndent("", "  ")
	return enc.Encode(v)
}

func shortID(id string) string {
	if len(id) <= 8 {
		return id
	}
	return id[:8]
}

func targetName(k model.AgentKind) string {
	if k == "" {
		return "Universal"
	}
	return k.DisplayName()
}

func shortenPath(p string, max int) string {
	if p == "" {
		return ""
	}
	home, _ := os.UserHomeDir()
	if home != "" && strings.HasPrefix(p, home) {
		p = "~" + strings.TrimPrefix(p, home)
	}
	runes := []rune(p)
	if len(runes) <= max {
		return p
	}
	return "…" + string(runes[len(runes)-(max-1):])
}

func humanAge(t time.Time) string {
	if t.IsZero() {
		return "-"
	}
	d := time.Since(t)
	if d < 0 {
		d = 0
	}
	switch {
	case d < time.Minute:
		return "just now"
	case d < time.Hour:
		return fmt.Sprintf("%dm ago", int(d.Minutes()))
	case d < 24*time.Hour:
		return fmt.Sprintf("%dh ago", int(d.Hours()))
	default:
		return fmt.Sprintf("%dd ago", int(d.Hours()/24))
	}
}

func formatTokens(n int64) string {
	switch {
	case n >= 1_000_000:
		return fmt.Sprintf("%.2fM", float64(n)/1_000_000)
	case n >= 1_000:
		return fmt.Sprintf("%.1fk", float64(n)/1_000)
	default:
		return fmt.Sprintf("%d", n)
	}
}

func renderBar(pct float64, width int) string {
	if pct < 0 {
		pct = 0
	}
	if pct > 100 {
		pct = 100
	}
	filled := int(pct / 100 * float64(width))
	if filled > width {
		filled = width
	}
	return fmt.Sprintf("[%s%s] %3.0f%%",
		strings.Repeat("#", filled),
		strings.Repeat("-", width-filled),
		pct,
	)
}
