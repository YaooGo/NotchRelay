package usage

import (
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/adapter"
	"github.com/YaooGo/NotchRelay/core/internal/model"
)

const SchemaVersion = "v1"

// Aggregate computes a unified rolling-window UsageReport across all registered adapters.
func Aggregate(reg *adapter.Registry, window time.Duration, windowLabel string, nowFn func() time.Time) (*model.UsageReport, error) {
	if nowFn == nil {
		nowFn = time.Now
	}
	if window <= 0 {
		window = 5 * time.Hour
	}
	if windowLabel == "" {
		windowLabel = window.String()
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
			report.Agents = append(report.Agents, model.UsageSummary{
				Agent:         a.Kind(),
				DisplayName:   a.Kind().DisplayName(),
				Available:     false,
				WindowSeconds: int64(window.Seconds()),
			})
			continue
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
