package usage

import (
	"context"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/model"
	"github.com/YaooGo/NotchRelay/core/internal/quota"
)

const SchemaVersion = "v1"

// AggregateOptions configures live provider quota enrichment on top of local session logs.
type AggregateOptions struct {
	LiveQuota    bool
	ForceRefresh bool
	CachePath    string
}

// Aggregate computes a unified rolling-window UsageReport across all registered adapters (local logs only).
func Aggregate(reg *adapter.Registry, window time.Duration, windowLabel string, nowFn func() time.Time) (*model.UsageReport, error) {
	return AggregateWithOptions(context.Background(), reg, window, windowLabel, nowFn, AggregateOptions{})
}

// AggregateWithOptions computes a unified UsageReport, optionally enriching it with live provider
// quota balances from official agent CLIs/RPCs (AGY, Codex, Claude Code).
func AggregateWithOptions(
	ctx context.Context,
	reg *adapter.Registry,
	window time.Duration,
	windowLabel string,
	nowFn func() time.Time,
	opts AggregateOptions,
) (*model.UsageReport, error) {
	if nowFn == nil {
		nowFn = time.Now
	}
	if window <= 0 {
		window = 5 * time.Hour
	}
	if windowLabel == "" {
		windowLabel = window.String()
	}

	var liveSnap *quota.Snapshot
	if opts.LiveQuota {
		liveSnap = quota.FetchAll(ctx, quota.Options{
			ForceRefresh: opts.ForceRefresh,
			CachePath:    opts.CachePath,
			Now:          nowFn,
		})
	}

	report := &model.UsageReport{
		SchemaVersion: SchemaVersion,
		GeneratedAt:   nowFn().UTC(),
		Window:        windowLabel,
		Agents:        make([]model.UsageSummary, 0, len(reg.All())),
	}

	var active *model.SessionMeta
	for _, a := range reg.All() {
		sum, err := a.Usage(window)
		if err != nil {
			sum = &model.UsageSummary{
				Agent:         a.Kind(),
				DisplayName:   a.Kind().DisplayName(),
				Available:     false,
				WindowSeconds: int64(window.Seconds()),
			}
		}

		if liveSnap != nil {
			if st, ok := liveSnap.Providers[a.Kind()]; ok && st != nil {
				overlayProviderStatus(sum, st)
			}
			// Hide providers that have neither a verified live subscription quota nor
			// any active local session/token usage in the current window (prevents phantom 100% rings).
			if sum.RateLimitPrimary == nil && sum.SessionCount == 0 && sum.Tokens.TotalTokens == 0 {
				sum.Available = false
			}
		}
		if sum.QuotaSource == "" {
			if sum.Available {
				sum.QuotaSource = quota.SourceLocalOnly
			} else {
				sum.QuotaSource = quota.SourceDisconnected
			}
		}

		report.Agents = append(report.Agents, *sum)
		if sum.LatestSession != nil {
			if active == nil || sum.LatestSession.UpdatedAt.After(active.UpdatedAt) {
				copyMeta := *sum.LatestSession
				active = &copyMeta
			}
		}
	}
	report.ActiveSession = active
	return report, nil
}

func overlayProviderStatus(sum *model.UsageSummary, st *model.ProviderStatus) {
	sum.Installed = st.Installed
	sum.Authenticated = st.Authenticated
	if st.QuotaSource != "" {
		sum.QuotaSource = st.QuotaSource
	}
	if st.AccountLabel != "" {
		sum.AccountLabel = st.AccountLabel
	}
	if st.PlanType != "" {
		sum.PlanType = st.PlanType
	}
	if st.RateLimitPrimary != nil {
		cp := *st.RateLimitPrimary
		sum.RateLimitPrimary = &cp
		sum.BudgetUsedPercent = cp.UsedPercent
		sum.Available = true
	}
	if st.RateLimitSecondary != nil {
		cp := *st.RateLimitSecondary
		sum.RateLimitSecondary = &cp
	}
}
