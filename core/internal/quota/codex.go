package quota

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os/exec"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

type codexRPCEnvelope struct {
	ID     *int            `json:"id"`
	Result json.RawMessage `json:"result"`
	Error  *struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

type codexRateLimitsResult struct {
	RateLimits *struct {
		PlanType string `json:"planType"`
		Primary  *struct {
			UsedPercent        float64 `json:"usedPercent"`
			WindowDurationMins int     `json:"windowDurationMins"`
			ResetsAt           int64   `json:"resetsAt"`
		} `json:"primary"`
		Secondary *struct {
			UsedPercent        float64 `json:"usedPercent"`
			WindowDurationMins int     `json:"windowDurationMins"`
			ResetsAt           int64   `json:"resetsAt"`
		} `json:"secondary"`
	} `json:"rateLimits"`
}

type codexAccountResult struct {
	Account *struct {
		Type          string `json:"type"`
		Email         string `json:"email"`
		PlanType      string `json:"planType"`
		WorkspaceName string `json:"workspaceName"`
	} `json:"account"`
}

// ProbeCodex queries the official `codex app-server --listen stdio://` JSON-RPC protocol
// (`account/rateLimits/read` + `account/read`) for live 5h & 7d quota and account metadata.
func ProbeCodex(ctx context.Context, now time.Time) *model.ProviderStatus {
	st := &model.ProviderStatus{
		Agent:          model.AgentCodex,
		DisplayName:    model.AgentCodex.DisplayName(),
		LoginCommand:   LoginCommandFor(model.AgentCodex),
		InstallCommand: InstallCommandFor(model.AgentCodex),
		CheckedAt:      now,
	}

	bin := ResolveBinary("codex")
	if bin == "" {
		st.QuotaSource = SourceNotInstalled
		return st
	}
	st.Installed = true
	st.BinaryPath = bin

	cmd := exec.CommandContext(ctx, bin, "app-server", "--listen", "stdio://")
	stdin, err := cmd.StdinPipe()
	if err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = err.Error()
		return st
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = err.Error()
		return st
	}
	cmd.Stderr = io.Discard

	if err := cmd.Start(); err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = err.Error()
		return st
	}
	defer func() {
		_ = stdin.Close()
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		_ = cmd.Wait()
	}()

	// Send initialize first.
	initReq := `{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"notchrelay","version":"0.3.0"}}}` + "\n"
	if _, err := io.WriteString(stdin, initReq); err != nil {
		st.QuotaSource = SourceLocalOnly
		st.Error = err.Error()
		return st
	}

	type lineMsg struct {
		line string
		err  error
	}
	lines := make(chan lineMsg, 16)
	go func() {
		scanner := bufio.NewScanner(stdout)
		scanner.Buffer(make([]byte, 64*1024), 2*1024*1024)
		for scanner.Scan() {
			lines <- lineMsg{line: scanner.Text()}
		}
		lines <- lineMsg{err: scanner.Err()}
		close(lines)
	}()

	gotInit := false
	gotLimits := false
	gotAccount := false

	for !(gotLimits && gotAccount) {
		select {
		case <-ctx.Done():
			if !gotLimits {
				st.QuotaSource = SourceLocalOnly
				st.Error = "codex app-server timed out"
			}
			return st
		case msg, ok := <-lines:
			if !ok {
				if !gotLimits {
					st.QuotaSource = SourceLocalOnly
				}
				return st
			}
			if msg.err != nil {
				if !gotLimits {
					st.QuotaSource = SourceLocalOnly
					st.Error = msg.err.Error()
				}
				return st
			}
			if strings.TrimSpace(msg.line) == "" {
				continue
			}

			var env codexRPCEnvelope
			if json.Unmarshal([]byte(msg.line), &env) != nil || env.ID == nil {
				continue
			}
			switch *env.ID {
			case 1:
				if !gotInit {
					gotInit = true
					followUp := strings.Join([]string{
						`{"jsonrpc":"2.0","method":"initialized","params":{}}`,
						`{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}`,
						`{"jsonrpc":"2.0","id":3,"method":"account/read","params":{"refreshToken":false}}`,
					}, "\n") + "\n"
					_, _ = io.WriteString(stdin, followUp)
				}
			case 2:
				gotLimits = true
				if env.Error != nil {
					lower := strings.ToLower(env.Error.Message)
					if strings.Contains(lower, "auth") || strings.Contains(lower, "login") || strings.Contains(lower, "sign in") {
						st.Authenticated = false
						st.QuotaSource = SourceDisconnected
					} else {
						st.QuotaSource = SourceLocalOnly
					}
					st.Error = env.Error.Message
				} else if err := ParseCodexRateLimitsResult(env.Result, st); err != nil {
					st.QuotaSource = SourceLocalOnly
					st.Error = err.Error()
				}
			case 3:
				gotAccount = true
				if env.Error == nil {
					ParseCodexAccountResult(env.Result, st)
				}
			}
		}
	}
	return st
}

// ParseCodexRateLimitsResult decodes `account/rateLimits/read` result JSON (exported for tests).
func ParseCodexRateLimitsResult(raw json.RawMessage, st *model.ProviderStatus) error {
	var res codexRateLimitsResult
	if err := json.Unmarshal(raw, &res); err != nil {
		return fmt.Errorf("parse codex rate limits: %w", err)
	}
	if res.RateLimits == nil {
		st.QuotaSource = SourceLocalOnly
		return nil
	}
	rl := res.RateLimits
	st.Authenticated = true
	st.QuotaSource = SourceLiveRPC
	if rl.PlanType != "" {
		st.PlanType = rl.PlanType
	}
	if rl.Primary != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   clampPercent(rl.Primary.UsedPercent),
			WindowMinutes: rl.Primary.WindowDurationMins,
		}
		if rl.Primary.ResetsAt > 0 {
			t := time.Unix(rl.Primary.ResetsAt, 0).UTC()
			w.ResetsAt = &t
		}
		st.RateLimitPrimary = w
	}
	if rl.Secondary != nil {
		w := &model.RateLimitWindow{
			UsedPercent:   clampPercent(rl.Secondary.UsedPercent),
			WindowMinutes: rl.Secondary.WindowDurationMins,
		}
		if rl.Secondary.ResetsAt > 0 {
			t := time.Unix(rl.Secondary.ResetsAt, 0).UTC()
			w.ResetsAt = &t
		}
		st.RateLimitSecondary = w
	}
	return nil
}

// ParseCodexAccountResult decodes `account/read` result JSON (exported for tests).
func ParseCodexAccountResult(raw json.RawMessage, st *model.ProviderStatus) {
	var res codexAccountResult
	if json.Unmarshal(raw, &res) != nil {
		return
	}
	if res.Account == nil {
		if st.QuotaSource == "" {
			st.Authenticated = false
			st.QuotaSource = SourceDisconnected
		}
		return
	}
	st.Authenticated = true
	if res.Account.PlanType != "" && st.PlanType == "" {
		st.PlanType = res.Account.PlanType
	}
	switch {
	case res.Account.WorkspaceName != "" && res.Account.Email != "":
		st.AccountLabel = res.Account.WorkspaceName
	case res.Account.WorkspaceName != "":
		st.AccountLabel = res.Account.WorkspaceName
	case res.Account.Email != "":
		st.AccountLabel = res.Account.Email
	}
}
