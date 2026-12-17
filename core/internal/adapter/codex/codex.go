package codex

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

// Adapter reads local OpenAI Codex CLI rollout JSONL sessions.
type Adapter struct {
	Dir    string
	Budget func(window time.Duration) int64
	Now    func() time.Time
}

// New creates a Codex CLI adapter rooted at dir (typically ~/.codex/sessions).
func New(dir string, budgetFn func(time.Duration) int64) *Adapter {
	return &Adapter{
		Dir:    dir,
		Budget: budgetFn,
		Now:    time.Now,
	}
}

func (a *Adapter) Kind() model.AgentKind {
	return model.AgentCodex
}

func (a *Adapter) now() time.Time {
	if a.Now != nil {
		return a.Now()
	}
	return time.Now()
}

type candidate struct {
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
		fi, err := d.Info()
		if err != nil {
			return nil
		}
		out = append(out, candidate{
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
		parsed, err := parseRollout(c.path, c.modTime)
		if err != nil {
			continue
		}
		metas = append(metas, parsed.session.Meta)
	}
	return metas, nil
}

func (a *Adapter) Load(sessionID string) (*model.Session, error) {
	candidates, _ := a.findCandidates()
	for _, c := range candidates {
		// Quick filename check first (rollout-YYYY-...-<sessionID>.jsonl)
		base := filepath.Base(c.path)
		if strings.Contains(base, sessionID) {
			parsed, err := parseRollout(c.path, c.modTime)
			if err == nil {
				return parsed.session, nil
			}
		}
	}
	// Fallback: inspect metadata IDs
	for _, c := range candidates {
		parsed, err := parseRollout(c.path, c.modTime)
		if err != nil {
			continue
		}
		if parsed.session.Meta.ID == sessionID || (len(sessionID) >= 6 && strings.HasPrefix(parsed.session.Meta.ID, sessionID)) {
			return parsed.session, nil
		}
	}
	return nil, fmt.Errorf("codex session %q not found", sessionID)
}

func (a *Adapter) Usage(window time.Duration) (*model.UsageSummary, error) {
	now := a.now()
	cutoff := now.Add(-window)
	candidates, available := a.findCandidates()

	summary := &model.UsageSummary{
		Agent:         model.AgentCodex,
		DisplayName:   model.AgentCodex.DisplayName(),
		Available:     available,
		WindowSeconds: int64(window.Seconds()),
	}
	if a.Budget != nil {
		summary.BudgetTokens = a.Budget(window)
	}

	// Capture latest session + latest provider-reported rate limits.
	if len(candidates) > 0 {
		if latest, err := parseRollout(candidates[0].path, candidates[0].modTime); err == nil {
			metaCopy := latest.session.Meta
			summary.LatestSession = &metaCopy
			if latest.rateLimits != nil {
				applyRateLimits(summary, latest.rateLimits)
			}
		}
	}

	for _, c := range candidates {
		if c.modTime.Before(cutoff) {
			break
		}
		toks, rl, hasEvents, err := parseUsageWindow(c.path, cutoff, now)
		if err != nil {
			continue
		}
		if summary.RateLimitPrimary == nil && rl != nil {
			applyRateLimits(summary, rl)
		}
		if !hasEvents {
			continue
		}
		summary.SessionCount++
		summary.Tokens.Add(toks)
	}

	// Prefer provider-reported primary window usage percent when available and not yet expired.
	if summary.RateLimitPrimary != nil && (summary.RateLimitPrimary.ResetsAt == nil || summary.RateLimitPrimary.ResetsAt.After(now)) {
		summary.BudgetUsedPercent = summary.RateLimitPrimary.UsedPercent
	} else if summary.BudgetTokens > 0 {
		pct := float64(summary.Tokens.TotalTokens) / float64(summary.BudgetTokens) * 100
		if pct > 100 {
			pct = 100
		}
		summary.BudgetUsedPercent = pct
	}

	return summary, nil
}

type rawEnvelope struct {
	Timestamp string          `json:"timestamp"`
	Type      string          `json:"type"`
	Payload   json.RawMessage `json:"payload"`
}

type sessionMetaPayload struct {
	ID        string `json:"id"`
	SessionID string `json:"session_id"`
	Timestamp string `json:"timestamp"`
	Cwd       string `json:"cwd"`
}

type turnContextPayload struct {
	Cwd   string `json:"cwd"`
	Model string `json:"model"`
}

type responseItemPayload struct {
	Type    string `json:"type"`
	Role    string `json:"role"`
	Name    string `json:"name"`
	Input   string `json:"input"`
	Content []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	} `json:"content"`
}

type tokenUsagePayload struct {
	Model string `json:"model"`
	Usage struct {
		InputTokens           int64 `json:"input_tokens"`
		CachedInputTokens     int64 `json:"cached_input_tokens"`
		CacheWriteInputTokens int64 `json:"cache_write_input_tokens"`
		OutputTokens          int64 `json:"output_tokens"`
		ReasoningOutputTokens int64 `json:"reasoning_output_tokens"`
		TotalTokens           int64 `json:"total_tokens"`
	} `json:"usage"`
}

type rawRateLimitWindow struct {
	UsedPercent   float64 `json:"used_percent"`
	WindowMinutes int     `json:"window_minutes"`
	ResetsAt      int64   `json:"resets_at"`
}

type rawRateLimits struct {
	PlanType  string              `json:"plan_type"`
	Primary   *rawRateLimitWindow `json:"primary"`
	Secondary *rawRateLimitWindow `json:"secondary"`
}

type eventMsgPayload struct {
	Type string `json:"type"`
	Info *struct {
		TotalTokenUsage *struct {
			InputTokens           int64 `json:"input_tokens"`
			CachedInputTokens     int64 `json:"cached_input_tokens"`
			CacheWriteInputTokens int64 `json:"cache_write_input_tokens"`
			OutputTokens          int64 `json:"output_tokens"`
			ReasoningOutputTokens int64 `json:"reasoning_output_tokens"`
			TotalTokens           int64 `json:"total_tokens"`
		} `json:"total_token_usage"`
		LastTokenUsage *struct {
			InputTokens           int64 `json:"input_tokens"`
			CachedInputTokens     int64 `json:"cached_input_tokens"`
			CacheWriteInputTokens int64 `json:"cache_write_input_tokens"`
			OutputTokens          int64 `json:"output_tokens"`
			ReasoningOutputTokens int64 `json:"reasoning_output_tokens"`
			TotalTokens           int64 `json:"total_tokens"`
		} `json:"last_token_usage"`
	} `json:"info"`
	RateLimits *rawRateLimits `json:"rate_limits"`
}

type parsedRollout struct {
	session    *model.Session
	rateLimits *rawRateLimits
}

func parseRollout(path string, fallbackModTime time.Time) (*parsedRollout, error) {
	sess := &model.Session{
		Meta: model.SessionMeta{
			ID:         extractIDFromFilename(path),
			Agent:      model.AgentCodex,
			SourcePath: path,
			UpdatedAt:  fallbackModTime,
		},
	}

	var firstUserText string
	var hasTokenUsageRecord bool
	var fallbackTotal model.TokenUsage
	var latestRateLimits *rawRateLimits
	var touchedFiles []string

	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var env rawEnvelope
		if err := json.Unmarshal(line, &env); err != nil {
			return nil
		}
		ts := adapter.ParseTimestamp(env.Timestamp)
		if !ts.IsZero() {
			if sess.Meta.CreatedAt.IsZero() || ts.Before(sess.Meta.CreatedAt) {
				sess.Meta.CreatedAt = ts
			}
			if ts.After(sess.Meta.UpdatedAt) {
				sess.Meta.UpdatedAt = ts
			}
		}

		switch env.Type {
		case "session_meta":
			var p sessionMetaPayload
			if json.Unmarshal(env.Payload, &p) == nil {
				if p.SessionID != "" {
					sess.Meta.ID = p.SessionID
				} else if p.ID != "" {
					sess.Meta.ID = p.ID
				}
				if p.Cwd != "" {
					sess.Meta.Workspace = p.Cwd
				}
				if metaTS := adapter.ParseTimestamp(p.Timestamp); !metaTS.IsZero() && (sess.Meta.CreatedAt.IsZero() || metaTS.Before(sess.Meta.CreatedAt)) {
					sess.Meta.CreatedAt = metaTS
				}
			}

		case "turn_context":
			var p turnContextPayload
			if json.Unmarshal(env.Payload, &p) == nil {
				if p.Cwd != "" && sess.Meta.Workspace == "" {
					sess.Meta.Workspace = p.Cwd
				}
				if p.Model != "" {
					sess.Meta.Model = p.Model
				}
			}

		case "response_item":
			var p responseItemPayload
			if json.Unmarshal(env.Payload, &p) != nil {
				return nil
			}
			switch p.Type {
			case "message":
				if p.Role != "user" && p.Role != "assistant" {
					return nil
				}
				var sb strings.Builder
				for _, c := range p.Content {
					if c.Text != "" {
						if sb.Len() > 0 {
							sb.WriteString("\n")
						}
						sb.WriteString(c.Text)
					}
				}
				text := strings.TrimSpace(sb.String())
				if text == "" {
					return nil
				}
				if p.Role == "user" && isInjectedSystemPrompt(text) {
					return nil
				}
				if p.Role == "user" && firstUserText == "" {
					firstUserText = text
				}
				sess.Turns = append(sess.Turns, model.Turn{
					Role:      p.Role,
					Timestamp: ts,
					Text:      text,
				})
				sess.Meta.TurnCount++

			case "custom_tool_call", "function_call":
				if p.Name == "" {
					return nil
				}
				summary := adapter.CleanTitle(p.Input, 70)
				if p.Name == "apply_patch" {
					for _, fp := range extractPatchedFiles(p.Input) {
						touchedFiles = adapter.AppendUnique(touchedFiles, fp)
					}
				}
				sess.Turns = append(sess.Turns, model.Turn{
					Role:      "assistant",
					Timestamp: ts,
					ToolCalls: []model.ToolCall{{Name: p.Name, Summary: summary}},
				})
			}

		case "token_usage_record":
			var p tokenUsagePayload
			if json.Unmarshal(env.Payload, &p) == nil {
				hasTokenUsageRecord = true
				if p.Model != "" {
					sess.Meta.Model = p.Model
				}
				tu := model.TokenUsage{
					InputTokens:      p.Usage.InputTokens,
					OutputTokens:     p.Usage.OutputTokens,
					CacheReadTokens:  p.Usage.CachedInputTokens,
					CacheWriteTokens: p.Usage.CacheWriteInputTokens,
					ReasoningTokens:  p.Usage.ReasoningOutputTokens,
					TotalTokens:      p.Usage.TotalTokens,
				}
				tu.RecomputeTotal()
				sess.Meta.Tokens.Add(tu)
			}

		case "event_msg":
			var p eventMsgPayload
			if json.Unmarshal(env.Payload, &p) != nil || p.Type != "token_count" {
				return nil
			}
			if p.RateLimits != nil {
				latestRateLimits = p.RateLimits
			}
			if p.Info != nil && p.Info.TotalTokenUsage != nil {
				t := p.Info.TotalTokenUsage
				fallbackTotal = model.TokenUsage{
					InputTokens:      t.InputTokens,
					OutputTokens:     t.OutputTokens,
					CacheReadTokens:  t.CachedInputTokens,
					CacheWriteTokens: t.CacheWriteInputTokens,
					ReasoningTokens:  t.ReasoningOutputTokens,
					TotalTokens:      t.TotalTokens,
				}
				fallbackTotal.RecomputeTotal()
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}

	if !hasTokenUsageRecord && fallbackTotal.TotalTokens > 0 {
		sess.Meta.Tokens = fallbackTotal
	}
	if sess.Meta.CreatedAt.IsZero() {
		sess.Meta.CreatedAt = fallbackModTime
	}
	sess.Meta.Title = adapter.CleanTitle(firstUserText, 80)
	sess.TouchedFiles = touchedFiles

	return &parsedRollout{
		session:    sess,
		rateLimits: latestRateLimits,
	}, nil
}

func parseUsageWindow(path string, cutoff, now time.Time) (model.TokenUsage, *rawRateLimits, bool, error) {
	var recordUsage model.TokenUsage
	var hasRecord bool
	var fallbackUsage model.TokenUsage
	var hasFallback bool
	var latestRL *rawRateLimits

	err := adapter.ForEachJSONLLine(path, func(line []byte) error {
		var env rawEnvelope
		if err := json.Unmarshal(line, &env); err != nil {
			return nil
		}
		ts := adapter.ParseTimestamp(env.Timestamp)
		inWindow := ts.IsZero() || (!ts.Before(cutoff) && !ts.After(now.Add(time.Minute)))

		switch env.Type {
		case "token_usage_record":
			if !inWindow {
				return nil
			}
			var p tokenUsagePayload
			if json.Unmarshal(env.Payload, &p) == nil {
				tu := model.TokenUsage{
					InputTokens:      p.Usage.InputTokens,
					OutputTokens:     p.Usage.OutputTokens,
					CacheReadTokens:  p.Usage.CachedInputTokens,
					CacheWriteTokens: p.Usage.CacheWriteInputTokens,
					ReasoningTokens:  p.Usage.ReasoningOutputTokens,
					TotalTokens:      p.Usage.TotalTokens,
				}
				tu.RecomputeTotal()
				recordUsage.Add(tu)
				hasRecord = true
			}

		case "event_msg":
			var p eventMsgPayload
			if json.Unmarshal(env.Payload, &p) != nil || p.Type != "token_count" {
				return nil
			}
			if p.RateLimits != nil {
				latestRL = p.RateLimits
			}
			if inWindow && p.Info != nil && p.Info.LastTokenUsage != nil {
				t := p.Info.LastTokenUsage
				tu := model.TokenUsage{
					InputTokens:      t.InputTokens,
					OutputTokens:     t.OutputTokens,
					CacheReadTokens:  t.CachedInputTokens,
					CacheWriteTokens: t.CacheWriteInputTokens,
					ReasoningTokens:  t.ReasoningOutputTokens,
					TotalTokens:      t.TotalTokens,
				}
				tu.RecomputeTotal()
				fallbackUsage.Add(tu)
				hasFallback = true
			}
		}
		return nil
	})
	if err != nil {
		return model.TokenUsage{}, nil, false, err
	}
	if hasRecord {
		return recordUsage, latestRL, true, nil
	}
	return fallbackUsage, latestRL, hasFallback, nil
}

func applyRateLimits(summary *model.UsageSummary, rl *rawRateLimits) {
	if rl == nil {
		return
	}
	if rl.PlanType != "" {
		summary.PlanType = rl.PlanType
	}
	if rl.Primary != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   rl.Primary.UsedPercent,
			WindowMinutes: rl.Primary.WindowMinutes,
		}
		if rl.Primary.ResetsAt > 0 {
			t := time.Unix(rl.Primary.ResetsAt, 0).UTC()
			w.ResetsAt = &t
		}
		summary.RateLimitPrimary = w
	}
	if rl.Secondary != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   rl.Secondary.UsedPercent,
			WindowMinutes: rl.Secondary.WindowMinutes,
		}
		if rl.Secondary.ResetsAt > 0 {
			t := time.Unix(rl.Secondary.ResetsAt, 0).UTC()
			w.ResetsAt = &t
		}
		summary.RateLimitSecondary = w
	}
}

func isInjectedSystemPrompt(text string) bool {
	prefixes := []string{
		"# AGENTS.md instructions",
		"<environment_context>",
		"<INSTRUCTIONS>",
		"<permissions instructions>",
		"<collaboration_mode>",
		"<turn_aborted>",
	}
	for _, p := range prefixes {
		if strings.HasPrefix(text, p) {
			return true
		}
	}
	return false
}

func extractPatchedFiles(patch string) []string {
	var files []string
	for _, line := range strings.Split(patch, "\n") {
		for _, prefix := range []string{"*** Update File: ", "*** Add File: ", "*** Delete File: "} {
			if strings.HasPrefix(line, prefix) {
				fp := strings.TrimSpace(strings.TrimPrefix(line, prefix))
				files = adapter.AppendUnique(files, fp)
			}
		}
	}
	return files
}

func extractIDFromFilename(path string) string {
	base := strings.TrimSuffix(filepath.Base(path), ".jsonl")
	// Typical name: rollout-2026-12-15T10-04-44-01a27771-ed9e-74a2-8cc5-5323ba714496
	if len(base) > 36 {
		return base[len(base)-36:]
	}
	return base
}
