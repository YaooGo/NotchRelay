package quota

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

type agyUsageResponse struct {
	Status  string `json:"status"`
	Error   string `json:"error"`
	Command *struct {
		Name string `json:"name"`
		Data *struct {
			Groups []agyQuotaGroup `json:"groups"`
		} `json:"data"`
	} `json:"command"`
}

type agyQuotaGroup struct {
	Name    string           `json:"name"`
	Buckets []agyQuotaBucket `json:"buckets"`
}

type agyQuotaBucket struct {
	ID                string  `json:"id"`
	Name              string  `json:"name"`
	Window            string  `json:"window"`
	RemainingFraction float64 `json:"remaining_fraction"`
	ResetTime         string  `json:"reset_time"`
}

// ProbeAGY queries the official `agy usage --json` CLI for exact server-side 5h & weekly quota.
func ProbeAGY(ctx context.Context, now time.Time) *model.ProviderStatus {
	st := &model.ProviderStatus{
		Agent:          model.AgentAGY,
		DisplayName:    model.AgentAGY.DisplayName(),
		LoginCommand:   LoginCommandFor(model.AgentAGY),
		InstallCommand: InstallCommandFor(model.AgentAGY),
		CheckedAt:      now,
	}

	bin := ResolveBinary("agy")
	if bin == "" {
		st.QuotaSource = SourceNotInstalled
		return st
	}
	st.Installed = true
	st.BinaryPath = bin

	cmd := exec.CommandContext(ctx, bin, "usage", "--json")
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()

	if err != nil && stdout.Len() == 0 {
		errMsg := strings.TrimSpace(stderr.String())
		if errMsg == "" {
			errMsg = err.Error()
		}
		lower := strings.ToLower(errMsg)
		if strings.Contains(lower, "login") || strings.Contains(lower, "auth") || strings.Contains(lower, "sign in") || strings.Contains(lower, "credential") {
			st.Authenticated = false
			st.QuotaSource = SourceDisconnected
		} else {
			st.QuotaSource = SourceLocalOnly
		}
		st.Error = errMsg
		return st
	}

	if err := ParseAGYUsageJSON(stdout.Bytes(), st); err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = err.Error()
		return st
	}
	return st
}

// ParseAGYUsageJSON decodes `agy usage --json` output into a ProviderStatus (exported for unit tests).
func ParseAGYUsageJSON(raw []byte, st *model.ProviderStatus) error {
	// Trim any spinner prefix before the opening JSON brace.
	idx := bytes.IndexByte(raw, '{')
	if idx < 0 {
		return fmt.Errorf("agy usage returned no JSON payload")
	}
	var resp agyUsageResponse
	if err := json.Unmarshal(raw[idx:], &resp); err != nil {
		return fmt.Errorf("parse agy usage json: %w", err)
	}
	if strings.EqualFold(resp.Status, "ERROR") || resp.Command == nil || resp.Command.Data == nil {
		if resp.Error != "" {
			lower := strings.ToLower(resp.Error)
			if strings.Contains(lower, "login") || strings.Contains(lower, "auth") || strings.Contains(lower, "unauthenticated") {
				st.Authenticated = false
				st.QuotaSource = SourceDisconnected
			}
			return fmt.Errorf("agy usage: %s", resp.Error)
		}
		return fmt.Errorf("agy usage returned incomplete response")
	}

	groups := resp.Command.Data.Groups
	if len(groups) == 0 {
		st.Authenticated = true
		st.QuotaSource = SourceLiveCLI
		return nil
	}

	// Prefer the primary "Gemini Models" group; fall back to the first group with buckets.
	chosen := groups[0]
	for _, g := range groups {
		if strings.Contains(strings.ToLower(g.Name), "gemini") && len(g.Buckets) > 0 {
			chosen = g
			break
		}
	}

	st.Authenticated = true
	st.QuotaSource = SourceLiveCLI
	st.AccountLabel = chosen.Name

	for _, b := range chosen.Buckets {
		usedPct := clampPercent((1.0 - b.RemainingFraction) * 100.0)
		w := &model.RateLimitWindow{
			UsedPercent: usedPct,
		}
		if b.ResetTime != "" {
			if t, err := time.Parse(time.RFC3339, b.ResetTime); err == nil {
				utc := t.UTC()
				w.ResetsAt = &utc
			}
		}
		winLower := strings.ToLower(b.Window)
		switch {
		case winLower == "5h" || strings.Contains(strings.ToLower(b.ID), "5h"):
			w.WindowMinutes = 300
			w.Label = "5h"
			st.RateLimitPrimary = w
		case winLower == "weekly" || strings.Contains(strings.ToLower(b.ID), "weekly"):
			w.WindowMinutes = 10080
			w.Label = "7d"
			st.RateLimitSecondary = w
		default:
			if st.RateLimitPrimary == nil {
				w.WindowMinutes = 300
				w.Label = b.Window
				st.RateLimitPrimary = w
			} else if st.RateLimitSecondary == nil {
				w.WindowMinutes = 10080
				w.Label = b.Window
				st.RateLimitSecondary = w
			}
		}
	}

	// If only weekly was returned, promote it to primary so the HUD always renders a ring.
	if st.RateLimitPrimary == nil && st.RateLimitSecondary != nil {
		st.RateLimitPrimary = st.RateLimitSecondary
		st.RateLimitSecondary = nil
	}
	return nil
}
