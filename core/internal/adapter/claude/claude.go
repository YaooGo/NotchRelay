package claude

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// Adapter reads local Claude Code JSONL transcripts under ~/.claude/projects/<encoded-cwd>/<session-id>.jsonl.
type Adapter struct {
	Dir    string
	Budget func(window time.Duration) int64
	Now    func() time.Time
}

// New creates a Claude Code adapter rooted at dir (typically ~/.claude/projects).
func New(dir string, budgetFn func(time.Duration) int64) *Adapter {
	return &Adapter{
		Dir:    dir,
		Budget: budgetFn,
		Now:    time.Now,
	}
}

func (a *Adapter) Kind() model.AgentKind {
	return model.AgentClaude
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

func (a *Adapter) findCandidates() ([]candidate, bool) {
	if a.Dir == "" {
		return nil, false
	}
	info, err := os.Stat(a.Dir)
	if err != nil || !info.IsDir() {
		return nil, false
	}

	var out []candidate
	_ = filepath.WalkDir(a.Dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return nil
		}
		if !strings.HasSuffix(d.Name(), ".jsonl") {
			return nil
		}
		// Skip subagent transcripts nested deeper if desired, or keep only direct project/<id>.jsonl.
		fi, err := d.Info()
		if err != nil {
			return nil
		}
		id := strings.TrimSuffix(d.Name(), ".jsonl")
		out = append(out, candidate{
			id:      id,
			path:    path,
			modTime: fi.ModTime(),
		})
		return nil
	})

	sort.Slice(out, func(i, j int) bool {
		return out[i].modTime.After(out[j].modTime)
	})
	return out, true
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
	for _, c := range candidates {
		if c.id == sessionID || (len(sessionID) >= 6 && strings.HasPrefix(c.id, sessionID)) {
			return parseTranscript(c.id, c.path, c.modTime)
		}
	}
	return nil, fmt.Errorf("claude session %q not found", sessionID)
}

func (a *Adapter) Usage(window time.Duration) (*model.UsageSummary, error) {
	now := a.now()
	cutoff := now.Add(-window)
	candidates, available := a.findCandidates()

	summary := &model.UsageSummary{
		Agent:         model.AgentClaude,
		DisplayName:   model.AgentClaude.DisplayName(),
		Available:     available,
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
	Type         string          `json:"type"`
	SessionID    string          `json:"sessionId"`
	SessionIDAlt string          `json:"session_id"`
	Cwd          string          `json:"cwd"`
	Timestamp    string          `json:"timestamp"`
	LastPrompt   string          `json:"lastPrompt"`
	TotalCostUSD float64         `json:"totalCostUSD"`
	IsSidechain  bool            `json:"isSidechain"`
	Message      json.RawMessage `json:"message"`
}

type claudeMessage struct {
	Role    string          `json:"role"`
	Model   string          `json:"model"`
	Content json.RawMessage `json:"content"`
	Usage   *claudeUsage    `json:"usage"`
}

type claudeUsage struct {
	InputTokens              int64 `json:"input_tokens"`
	OutputTokens             int64 `json:"output_tokens"`
	CacheReadInputTokens     int64 `json:"cache_read_input_tokens"`
	CacheCreationInputTokens int64 `json:"cache_creation_input_tokens"`
	OutputTokensDetails      *struct {
		ThinkingTokens int64 `json:"thinking_tokens"`
	} `json:"output_tokens_details"`
}

type contentBlock struct {
	Type  string                 `json:"type"`
	Text  string                 `json:"text"`
	Name  string                 `json:"name"`
	Input map[string]interface{} `json:"input"`
}

func parseTranscript(id, path string, fallbackModTime time.Time) (*model.Session, error) {
	sess := &model.Session{
		Meta: model.SessionMeta{
			ID:         id,
			Agent:      model.AgentClaude,
			SourcePath: path,
			UpdatedAt:  fallbackModTime,
		},
	}

	var firstUserText string
	var lastPromptFallback string
	var latestCostUSD float64
	var touchedFiles []string

	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var rl rawLine
		if err := json.Unmarshal(line, &rl); err != nil {
			return nil
		}
		if rl.SessionID != "" {
			sess.Meta.ID = rl.SessionID
		} else if rl.SessionIDAlt != "" {
			sess.Meta.ID = rl.SessionIDAlt
		}
		if rl.Cwd != "" && sess.Meta.Workspace == "" {
			sess.Meta.Workspace = rl.Cwd
		}

		ts := adapter.ParseTimestamp(rl.Timestamp)
		if !ts.IsZero() {
			if sess.Meta.CreatedAt.IsZero() || ts.Before(sess.Meta.CreatedAt) {
				sess.Meta.CreatedAt = ts
			}
			if ts.After(sess.Meta.UpdatedAt) {
				sess.Meta.UpdatedAt = ts
			}
		}

		switch rl.Type {
		case "last-prompt":
			if strings.TrimSpace(rl.LastPrompt) != "" {
				lastPromptFallback = strings.TrimSpace(rl.LastPrompt)
			}

		case "cost-state":
			if rl.TotalCostUSD > latestCostUSD {
				latestCostUSD = rl.TotalCostUSD
			}

		case "user":
			if rl.IsSidechain || len(rl.Message) == 0 {
				return nil
			}
			var msg claudeMessage
			if json.Unmarshal(rl.Message, &msg) != nil {
				return nil
			}
			text := extractClaudeUserText(msg.Content)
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

		case "assistant":
			if rl.IsSidechain || len(rl.Message) == 0 {
				return nil
			}
			var msg claudeMessage
			if json.Unmarshal(rl.Message, &msg) != nil {
				return nil
			}
			if msg.Model != "" {
				sess.Meta.Model = msg.Model
			}
			var tu model.TokenUsage
			if msg.Usage != nil {
				tu = toTokenUsage(msg.Usage)
				sess.Meta.Tokens.Add(tu)
			}

			text, calls, files := extractClaudeAssistantContent(msg.Content)
			for _, fp := range files {
				touchedFiles = adapter.AppendUnique(touchedFiles, fp)
			}
			if text != "" || len(calls) > 0 {
				sess.Turns = append(sess.Turns, model.Turn{
					Role:      "assistant",
					Timestamp: ts,
					Text:      text,
					ToolCalls: calls,
					Model:     msg.Model,
					Tokens:    tu,
				})
				sess.Meta.TurnCount++
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}

	if latestCostUSD > 0 {
		sess.Meta.Tokens.CostUSD = latestCostUSD
	}
	if sess.Meta.CreatedAt.IsZero() {
		sess.Meta.CreatedAt = fallbackModTime
	}
	if firstUserText == "" {
		firstUserText = lastPromptFallback
	}
	sess.Meta.Title = adapter.CleanTitle(firstUserText, 80)
	sess.TouchedFiles = touchedFiles
	return sess, nil
}

func parseUsageWindow(path string, cutoff, now time.Time) (model.TokenUsage, bool, error) {
	var total model.TokenUsage
	var matched bool
	var latestCostUSD float64
	var allInWindow = true

	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var rl rawLine
		if err := json.Unmarshal(line, &rl); err != nil {
			return nil
		}
		if rl.Type == "cost-state" {
			if rl.TotalCostUSD > latestCostUSD {
				latestCostUSD = rl.TotalCostUSD
			}
			return nil
		}
		if rl.Type != "assistant" || len(rl.Message) == 0 {
			return nil
		}
		ts := adapter.ParseTimestamp(rl.Timestamp)
		if !ts.IsZero() && (ts.Before(cutoff) || ts.After(now.Add(time.Minute))) {
			allInWindow = false
			return nil
		}
		var msg claudeMessage
		if json.Unmarshal(rl.Message, &msg) != nil || msg.Usage == nil {
			return nil
		}
		tu := toTokenUsage(msg.Usage)
		total.Add(tu)
		matched = true
		return nil
	})
	if matched && allInWindow && latestCostUSD > 0 {
		total.CostUSD = latestCostUSD
	}
	return total, matched, err
}

func toTokenUsage(u *claudeUsage) model.TokenUsage {
	tu := model.TokenUsage{
		InputTokens:      u.InputTokens,
		OutputTokens:     u.OutputTokens,
		CacheReadTokens:  u.CacheReadInputTokens,
		CacheWriteTokens: u.CacheCreationInputTokens,
	}
	if u.OutputTokensDetails != nil {
		tu.ReasoningTokens = u.OutputTokensDetails.ThinkingTokens
	}
	// Claude reports input_tokens excluding cache_read & cache_creation; keep TotalTokens representative.
	tu.TotalTokens = tu.InputTokens + tu.OutputTokens + tu.CacheReadTokens + tu.CacheWriteTokens
	return tu
}

func extractClaudeUserText(raw json.RawMessage) string {
	if len(raw) == 0 {
		return ""
	}
	var plain string
	if json.Unmarshal(raw, &plain) == nil {
		return strings.TrimSpace(plain)
	}
	var blocks []contentBlock
	if json.Unmarshal(raw, &blocks) == nil {
		var parts []string
		for _, b := range blocks {
			if b.Type == "text" && strings.TrimSpace(b.Text) != "" {
				parts = append(parts, strings.TrimSpace(b.Text))
			}
		}
		return strings.Join(parts, "\n")
	}
	return ""
}

func extractClaudeAssistantContent(raw json.RawMessage) (string, []model.ToolCall, []string) {
	if len(raw) == 0 {
		return "", nil, nil
	}
	var plain string
	if json.Unmarshal(raw, &plain) == nil {
		return strings.TrimSpace(plain), nil, nil
	}
	var blocks []contentBlock
	if json.Unmarshal(raw, &blocks) != nil {
		return "", nil, nil
	}

	var texts []string
	var calls []model.ToolCall
	var files []string
	for _, b := range blocks {
		switch b.Type {
		case "text":
			if t := strings.TrimSpace(b.Text); t != "" {
				texts = append(texts, t)
			}
		case "tool_use":
			summary, touched := summarizeClaudeTool(b.Input)
			calls = append(calls, model.ToolCall{
				Name:    b.Name,
				Summary: summary,
			})
			if touched != "" {
				files = adapter.AppendUnique(files, touched)
			}
		}
	}
	return strings.Join(texts, "\n"), calls, files
}

func summarizeClaudeTool(input map[string]interface{}) (summary, touched string) {
	if len(input) == 0 {
		return "", ""
	}
	for _, k := range []string{"file_path", "path", "notebook_path"} {
		if v, ok := input[k].(string); ok && strings.TrimSpace(v) != "" {
			v = strings.TrimSpace(v)
			if strings.HasPrefix(v, "/") {
				touched = v
			}
			return v, touched
		}
	}
	for _, k := range []string{"command", "pattern", "query"} {
		if v, ok := input[k].(string); ok && strings.TrimSpace(v) != "" {
			return adapter.CleanTitle(v, 70), ""
		}
	}
	return "", ""
}
