package agy

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// Adapter reads local Antigravity (AGY) session transcripts.
type Adapter struct {
	Dirs   []string
	Budget func(window time.Duration) int64
	Now    func() time.Time
}

// New creates an AGY adapter scanning the provided root directories.
func New(dirs []string, budgetFn func(time.Duration) int64) *Adapter {
	return &Adapter{
		Dirs:   dirs,
		Budget: budgetFn,
		Now:    time.Now,
	}
}

func (a *Adapter) Kind() model.AgentKind {
	return model.AgentAGY
}

func (a *Adapter) now() time.Time {
	if a.Now != nil {
		return a.Now()
	}
	return time.Now()
}

type candidate struct {
	id      string
	path    string
	modTime time.Time
}

// findCandidates discovers transcript.jsonl files from both standard ~/.gemini/antigravity/brain/<id>/...
// and Orca-hosted ~/Library/Application Support/orca/agy-sessions/<hash>/brain/<id>/... layouts.
func (a *Adapter) findCandidates() ([]candidate, bool) {
	byID := make(map[string]candidate)
	dirExists := false

	for _, root := range a.Dirs {
		if root == "" {
			continue
		}
		info, err := os.Stat(root)
		if err != nil || !info.IsDir() {
			continue
		}
		dirExists = true

		// Pattern 1: <root>/<conv-id>/.system_generated/logs/transcript.jsonl
		matches1, _ := filepath.Glob(filepath.Join(root, "*", ".system_generated", "logs", "transcript.jsonl"))
		// Pattern 2: <root>/<session-hash>/brain/<conv-id>/.system_generated/logs/transcript.jsonl
		matches2, _ := filepath.Glob(filepath.Join(root, "*", "brain", "*", ".system_generated", "logs", "transcript.jsonl"))

		allMatches := append(matches1, matches2...)
		for _, p := range allMatches {
			fi, err := os.Stat(p)
			if err != nil || fi.IsDir() {
				continue
			}
			// .../<conv-id>/.system_generated/logs/transcript.jsonl
			convID := filepath.Base(filepath.Dir(filepath.Dir(filepath.Dir(p))))
			if convID == "" || convID == "." || convID == string(filepath.Separator) {
				continue
			}
			c := candidate{
				id:      convID,
				path:    p,
				modTime: fi.ModTime(),
			}
			if prev, ok := byID[convID]; !ok || c.modTime.After(prev.modTime) {
				byID[convID] = c
			}
		}
	}

	out := make([]candidate, 0, len(byID))
	for _, c := range byID {
		out = append(out, c)
	}
	sort.Slice(out, func(i, j int) bool {
		return out[i].modTime.After(out[j].modTime)
	})
	return out, dirExists
}

func (a *Adapter) Discover(limit int) ([]model.SessionMeta, error) {
	candidates, _ := a.findCandidates()
	if limit > 0 && len(candidates) > limit {
		candidates = candidates[:limit]
	}

	metas := make([]model.SessionMeta, 0, len(candidates))
	for _, c := range candidates {
		sess, err := parseTranscript(c.id, c.path, c.modTime)
		if err != nil {
			continue
		}
		metas = append(metas, sess.Meta)
	}
	return metas, nil
}

func (a *Adapter) Load(sessionID string) (*model.Session, error) {
	candidates, _ := a.findCandidates()
	var matched *candidate
	for i := range candidates {
		c := &candidates[i]
		if c.id == sessionID || (len(sessionID) >= 6 && strings.HasPrefix(c.id, sessionID)) {
			matched = c
			break
		}
	}
	if matched == nil {
		return nil, fmt.Errorf("agy session %q not found", sessionID)
	}
	return parseTranscript(matched.id, matched.path, matched.modTime)
}

func (a *Adapter) Usage(window time.Duration) (*model.UsageSummary, error) {
	now := a.now()
	cutoff := now.Add(-window)
	candidates, available := a.findCandidates()

	summary := &model.UsageSummary{
		Agent:         model.AgentAGY,
		DisplayName:   model.AgentAGY.DisplayName(),
		Available:     available || len(candidates) > 0,
		WindowSeconds: int64(window.Seconds()),
	}
	if a.Budget != nil {
		summary.BudgetTokens = a.Budget(window)
	}

	if len(candidates) > 0 {
		if latest, err := parseTranscript(candidates[0].id, candidates[0].path, candidates[0].modTime); err == nil {
			metaCopy := latest.Meta
			summary.LatestSession = &metaCopy
		}
	}

	for _, c := range candidates {
		// Fast mtime filter: skip files untouched before the window began.
		if c.modTime.Before(cutoff) {
			break
		}
		toks, hasEvents, err := parseUsageWindow(c.path, cutoff, now)
		if err != nil || !hasEvents {
			continue
		}
		summary.SessionCount++
		summary.Tokens.Add(toks)
	}

	if summary.BudgetTokens > 0 {
		pct := float64(summary.Tokens.TotalTokens) / float64(summary.BudgetTokens) * 100
		if pct > 100 {
			pct = 100
		}
		summary.BudgetUsedPercent = pct
	}
	return summary, nil
}

type rawLine struct {
	Type            string        `json:"type"`
	CreatedAt       string        `json:"created_at"`
	Content         string        `json:"content"`
	Model           string        `json:"model"`
	InputTokens     int64         `json:"input_tokens"`
	OutputTokens    int64         `json:"output_tokens"`
	CacheReadTokens int64         `json:"cache_read_tokens"`
	ToolCalls       []rawToolCall `json:"tool_calls"`
}

type rawToolCall struct {
	Name string                 `json:"name"`
	Args map[string]interface{} `json:"args"`
}

func parseTranscript(id, path string, fallbackModTime time.Time) (*model.Session, error) {
	sess := &model.Session{
		Meta: model.SessionMeta{
			ID:         id,
			Agent:      model.AgentAGY,
			SourcePath: path,
			UpdatedAt:  fallbackModTime,
		},
	}

	var firstUserText string
	var filePaths []string

	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var rl rawLine
		if err := json.Unmarshal(line, &rl); err != nil {
			return nil
		}
		ts := adapter.ParseTimestamp(rl.CreatedAt)
		if !ts.IsZero() {
			if sess.Meta.CreatedAt.IsZero() || ts.Before(sess.Meta.CreatedAt) {
				sess.Meta.CreatedAt = ts
			}
			if ts.After(sess.Meta.UpdatedAt) {
				sess.Meta.UpdatedAt = ts
			}
		}

		switch rl.Type {
		case "USER_INPUT":
			text := extractUserRequest(rl.Content)
			if text == "" {
				return nil
			}
			if firstUserText == "" {
				firstUserText = text
			}
			sess.Turns = append(sess.Turns, model.Turn{
				Role:      "user",
				Timestamp: ts,
				Text:      text,
			})
			sess.Meta.TurnCount++

		case "PLANNER_RESPONSE":
			tu := model.TokenUsage{
				InputTokens:     rl.InputTokens,
				OutputTokens:    rl.OutputTokens,
				CacheReadTokens: rl.CacheReadTokens,
			}
			tu.RecomputeTotal()
			sess.Meta.Tokens.Add(tu)
			if rl.Model != "" {
				sess.Meta.Model = rl.Model
			}

			var calls []model.ToolCall
			for _, tc := range rl.ToolCalls {
				summary, touched := summarizeToolCall(tc)
				calls = append(calls, model.ToolCall{
					Name:    tc.Name,
					Summary: summary,
				})
				if touched != "" {
					filePaths = adapter.AppendUnique(filePaths, touched)
				}
			}

			content := strings.TrimSpace(rl.Content)
			if content != "" || len(calls) > 0 {
				sess.Turns = append(sess.Turns, model.Turn{
					Role:      "assistant",
					Timestamp: ts,
					Text:      content,
					ToolCalls: calls,
					Model:     rl.Model,
					Tokens:    tu,
				})
				sess.Meta.TurnCount++
			}

		case "CHECKPOINT":
			tu := model.TokenUsage{
				InputTokens:     rl.InputTokens,
				OutputTokens:    rl.OutputTokens,
				CacheReadTokens: rl.CacheReadTokens,
			}
			tu.RecomputeTotal()
			sess.Meta.Tokens.Add(tu)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}

	if sess.Meta.CreatedAt.IsZero() {
		sess.Meta.CreatedAt = fallbackModTime
	}
	sess.Meta.Title = adapter.CleanTitle(firstUserText, 80)
	sess.TouchedFiles = filePaths
	sess.Meta.Workspace = inferWorkspace(filePaths)
	return sess, nil
}

func parseUsageWindow(path string, cutoff, now time.Time) (model.TokenUsage, bool, error) {
	var total model.TokenUsage
	var matched bool
	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var rl rawLine
		if err := json.Unmarshal(line, &rl); err != nil {
			return nil
		}
		if rl.Type != "PLANNER_RESPONSE" && rl.Type != "CHECKPOINT" {
			return nil
		}
		if rl.InputTokens == 0 && rl.OutputTokens == 0 && rl.CacheReadTokens == 0 {
			return nil
		}
		ts := adapter.ParseTimestamp(rl.CreatedAt)
		if !ts.IsZero() && (ts.Before(cutoff) || ts.After(now.Add(time.Minute))) {
			return nil
		}
		tu := model.TokenUsage{
			InputTokens:     rl.InputTokens,
			OutputTokens:    rl.OutputTokens,
			CacheReadTokens: rl.CacheReadTokens,
		}
		tu.RecomputeTotal()
		total.Add(tu)
		matched = true
		return nil
	})
	return total, matched, err
}

func extractUserRequest(raw string) string {
	const startTag = "<USER_REQUEST>"
	const endTag = "</USER_REQUEST>"
	if i := strings.Index(raw, startTag); i >= 0 {
		rest := raw[i+len(startTag):]
		if j := strings.Index(rest, endTag); j >= 0 {
			return strings.TrimSpace(rest[:j])
		}
		return strings.TrimSpace(rest)
	}
	return strings.TrimSpace(raw)
}

func summarizeToolCall(tc rawToolCall) (summary string, touchedPath string) {
	if len(tc.Args) == 0 {
		return "", ""
	}
	pathKeys := []string{"Path", "TargetFile", "AbsolutePath", "FilePath", "path", "file_path"}
	for _, k := range pathKeys {
		if v, ok := tc.Args[k].(string); ok && strings.TrimSpace(v) != "" {
			v = strings.Trim(strings.TrimSpace(v), "\"'")
			if strings.HasPrefix(v, "/") {
				touchedPath = v
			}
			return v, touchedPath
		}
	}
	cmdKeys := []string{"CommandLine", "command", "query", "SearchPath", "DirectoryPath"}
	for _, k := range cmdKeys {
		if v, ok := tc.Args[k].(string); ok && strings.TrimSpace(v) != "" {
			v = strings.Trim(strings.TrimSpace(v), "\"'")
			return adapter.CleanTitle(v, 70), ""
		}
	}
	return "", ""
}

// inferWorkspace tries to find the closest git repository root (preferring git repos
// over scratch folders) among absolute file paths touched during the AGY session.
func inferWorkspace(paths []string) string {
	var fallback string
	for _, p := range paths {
		if !strings.HasPrefix(p, "/") {
			continue
		}
		// Skip Antigravity internal brain/artifact paths when looking for user project workspace.
		if strings.Contains(p, "/.gemini/antigravity/brain/") || strings.Contains(p, "/agy-sessions/") {
			continue
		}
		dir := p
		if info, err := os.Stat(p); err == nil && !info.IsDir() {
			dir = filepath.Dir(p)
		} else if err != nil {
			dir = filepath.Dir(p)
		}
		if root := findGitRoot(dir); root != "" {
			return root
		}
		if fallback == "" {
			fallback = dir
		}
	}
	return fallback
}

func findGitRoot(dir string) string {
	cur := dir
	for i := 0; i < 8; i++ {
		if _, err := os.Stat(filepath.Join(cur, ".git")); err == nil {
			return cur
		}
		parent := filepath.Dir(cur)
		if parent == cur {
			break
		}
		cur = parent
	}
	return ""
}
