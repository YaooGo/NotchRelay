package quota

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

type claudeAuthStatus struct {
	LoggedIn    bool   `json:"loggedIn"`
	AuthMethod  string `json:"authMethod"`
	APIProvider string `json:"apiProvider"`
	Email       string `json:"email"`
}

type claudeCredentialsBlob struct {
	ClaudeAiOauth *struct {
		AccessToken      string `json:"accessToken"`
		SubscriptionType string `json:"subscriptionType"`
		RateLimitTier    string `json:"rateLimitTier"`
	} `json:"claudeAiOauth"`
}

type claudeOAuthUsageResponse struct {
	FiveHour *struct {
		Utilization float64 `json:"utilization"`
		ResetsAt    string  `json:"resets_at"`
	} `json:"five_hour"`
	SevenDay *struct {
		Utilization float64 `json:"utilization"`
		ResetsAt    string  `json:"resets_at"`
	} `json:"seven_day"`
}

// ProbeClaude checks `claude auth status` and (when OAuth credentials exist) fetches
// live 5h & 7d utilization from Anthropic's OAuth usage endpoint, falling back cleanly
// to local JSONL session stats when unavailable.
func ProbeClaude(ctx context.Context, now time.Time) *model.ProviderStatus {
	st := &model.ProviderStatus{
		Agent:          model.AgentClaude,
		DisplayName:    model.AgentClaude.DisplayName(),
		LoginCommand:   LoginCommandFor(model.AgentClaude),
		InstallCommand: InstallCommandFor(model.AgentClaude),
		CheckedAt:      now,
	}

	bin := ResolveBinary("claude")
	if bin == "" {
		st.QuotaSource = SourceNotInstalled
		return st
	}
	st.Installed = true
	st.BinaryPath = bin

	// 1. Official `claude auth status`
	cmd := exec.CommandContext(ctx, bin, "auth", "status")
	var stdout bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = io.Discard
	if err := cmd.Run(); err != nil && stdout.Len() == 0 {
		st.Authenticated = false
		st.QuotaSource = SourceDisconnected
		st.Error = err.Error()
		return st
	}

	var auth claudeAuthStatus
	if err := json.Unmarshal(stdout.Bytes(), &auth); err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = "could not parse claude auth status"
		return st
	}
	if !auth.LoggedIn {
		st.Authenticated = false
		st.QuotaSource = SourceDisconnected
		return st
	}

	st.Authenticated = true
	st.QuotaSource = SourceLocalOnly
	if auth.Email != "" {
		st.AccountLabel = auth.Email
	} else if auth.AuthMethod != "" {
		st.AccountLabel = strings.ReplaceAll(auth.AuthMethod, "_", " ")
	}

	// 2. If signed in via OAuth, attempt live quota fetch from Anthropic OAuth usage API.
	token, subType := readClaudeOAuthToken(ctx)
	if subType != "" {
		st.PlanType = subType
	}
	if token == "" {
		return st
	}

	if err := fetchClaudeOAuthUsage(ctx, token, st); err != nil {
		// Keep Authenticated=true & SourceLocalOnly so HUD still renders local JSONL gracefully.
		st.Error = err.Error()
	}
	return st
}

func readClaudeOAuthToken(ctx context.Context) (token string, subscriptionType string) {
	// 1. Explicit env token (e.g., from `claude setup-token`)
	if envTok := strings.TrimSpace(os.Getenv("NOTCHRELAY_CLAUDE_OAUTH_TOKEN")); envTok != "" {
		return envTok, ""
	}
	// 2. Check ~/.claude/.credentials.json (cross-platform, non-interactive)
	if home, err := os.UserHomeDir(); err == nil && home != "" {
		credPath := filepath.Join(home, ".claude", ".credentials.json")
		if raw, err := os.ReadFile(credPath); err == nil {
			if tok, sub := parseClaudeCredentials(raw); tok != "" {
				return tok, sub
			}
		}
	}
	// 3. Opt-in macOS Keychain ("Claude Code-credentials") so background polling never
	// triggers unexpected Keychain password modals for ad-hoc signed local builds.
	if runtime.GOOS == "darwin" && isTruthyEnv(os.Getenv("NOTCHRELAY_CLAUDE_KEYCHAIN")) {
		kcCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		cmd := exec.CommandContext(kcCtx, "/usr/bin/security", "find-generic-password", "-s", "Claude Code-credentials", "-w")
		var out bytes.Buffer
		cmd.Stdout = &out
		cmd.Stderr = io.Discard
		if err := cmd.Run(); err == nil {
			if tok, sub := parseClaudeCredentials(out.Bytes()); tok != "" {
				return tok, sub
			}
		}
	}
	return "", ""
}

func isTruthyEnv(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "1", "true", "yes", "on":
		return true
	default:
		return false
	}
}

func parseClaudeCredentials(raw []byte) (string, string) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 {
		return "", ""
	}
	var blob claudeCredentialsBlob
	if json.Unmarshal(trimmed, &blob) != nil || blob.ClaudeAiOauth == nil {
		return "", ""
	}
	return strings.TrimSpace(blob.ClaudeAiOauth.AccessToken), strings.TrimSpace(blob.ClaudeAiOauth.SubscriptionType)
}

func fetchClaudeOAuthUsage(ctx context.Context, token string, st *model.ProviderStatus) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://api.anthropic.com/api/oauth/usage", nil)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("anthropic-beta", "oauth-2025-04-20")
	req.Header.Set("User-Agent", "claude-code/latest")
	req.Header.Set("Accept", "application/json")

	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if err != nil {
		return err
	}
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("claude oauth usage HTTP %d", resp.StatusCode)
	}
	return ParseClaudeOAuthUsageJSON(body, st)
}

// ParseClaudeOAuthUsageJSON decodes Anthropic's `/api/oauth/usage` payload (exported for unit tests).
func ParseClaudeOAuthUsageJSON(raw []byte, st *model.ProviderStatus) error {
	var resp claudeOAuthUsageResponse
	if err := json.Unmarshal(raw, &resp); err != nil {
		return fmt.Errorf("parse claude oauth usage: %w", err)
	}
	st.Authenticated = true
	st.QuotaSource = SourceLiveOAuth

	if resp.FiveHour != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   clampPercent(resp.FiveHour.Utilization),
			WindowMinutes: 300,
			Label:         "5h",
		}
		if resp.FiveHour.ResetsAt != "" {
			if t, err := time.Parse(time.RFC3339Nano, resp.FiveHour.ResetsAt); err == nil {
				utc := t.UTC()
				w.ResetsAt = &utc
			} else if t, err := time.Parse(time.RFC3339, resp.FiveHour.ResetsAt); err == nil {
				utc := t.UTC()
				w.ResetsAt = &utc
			}
		}
		st.RateLimitPrimary = w
	}

	if resp.SevenDay != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   clampPercent(resp.SevenDay.Utilization),
			WindowMinutes: 10080,
			Label:         "7d",
		}
		if resp.SevenDay.ResetsAt != "" {
			if t, err := time.Parse(time.RFC3339Nano, resp.SevenDay.ResetsAt); err == nil {
				utc := t.UTC()
				w.ResetsAt = &utc
			} else if t, err := time.Parse(time.RFC3339, resp.SevenDay.ResetsAt); err == nil {
				utc := t.UTC()
				w.ResetsAt = &utc
			}
		}
		st.RateLimitSecondary = w
	}
	return nil
}
