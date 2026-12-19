package quota

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

const (
	SourceLiveCLI       = "live_cli"
	SourceLiveRPC       = "live_rpc"
	SourceLiveOAuth     = "live_oauth"
	SourceLocalOnly     = "local_only"
	SourceDisconnected  = "disconnected"
	SourceNotInstalled  = "not_installed"
	DefaultCacheTTL     = 25 * time.Second
	DefaultErrorTTL     = 15 * time.Second
	DefaultFetchTimeout = 15 * time.Second
)

// Options controls live provider probing and disk caching.
type Options struct {
	ForceRefresh bool
	DisableLive  bool
	CachePath    string
	CacheTTL     time.Duration
	Timeout      time.Duration
	Now          func() time.Time
}

// Snapshot stores cached/fresh provider statuses keyed by agent.
type Snapshot struct {
	UpdatedAt time.Time                             `json:"updated_at"`
	Providers map[model.AgentKind]*model.ProviderStatus `json:"providers"`
}

// DefaultCachePath resolves ~/.cache/notchrelay/quota-cache.json (respecting XDG_CACHE_HOME).
func DefaultCachePath() string {
	if env := strings.TrimSpace(os.Getenv("NOTCHRELAY_CACHE_DIR")); env != "" {
		return filepath.Join(env, "quota-cache.json")
	}
	if xdg := strings.TrimSpace(os.Getenv("XDG_CACHE_HOME")); xdg != "" {
		return filepath.Join(xdg, "notchrelay", "quota-cache.json")
	}
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return ""
	}
	return filepath.Join(home, ".cache", "notchrelay", "quota-cache.json")
}

// ResolveBinary finds a coding-agent CLI binary both in PATH and in common macOS/Linux
// installation directories (essential when invoked from a GUI .app with minimal PATH).
func ResolveBinary(name string) string {
	if p, err := exec.LookPath(name); err == nil && p != "" {
		return p
	}
	home, _ := os.UserHomeDir()
	candidates := []string{
		filepath.Join(home, ".local", "bin", name),
		filepath.Join("/opt/homebrew/bin", name),
		filepath.Join("/usr/local/bin", name),
		filepath.Join(home, ".npm-global", "bin", name),
		filepath.Join(home, "go", "bin", name),
		filepath.Join(home, ".cargo", "bin", name),
	}
	for _, c := range candidates {
		if c == "" {
			continue
		}
		if fi, err := os.Stat(c); err == nil && !fi.IsDir() && fi.Mode()&0o111 != 0 {
			return c
		}
	}
	return ""
}

// LoginCommandFor returns the official interactive login command for each agent.
func LoginCommandFor(kind model.AgentKind) string {
	switch kind {
	case model.AgentAGY:
		return "agy login"
	case model.AgentCodex:
		return "codex login"
	case model.AgentClaude:
		return "claude auth login"
	default:
		return ""
	}
}

// InstallCommandFor returns a concise official install hint for each agent.
func InstallCommandFor(kind model.AgentKind) string {
	switch kind {
	case model.AgentAGY:
		return "https://antigravity.google/docs/getting-started"
	case model.AgentCodex:
		return "npm install -g @openai/codex"
	case model.AgentClaude:
		return "npm install -g @anthropic-ai/claude-code"
	default:
		return ""
	}
}

func loadCache(path string) *Snapshot {
	if path == "" {
		return nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	var snap Snapshot
	if err := json.Unmarshal(data, &snap); err != nil || snap.Providers == nil {
		return nil
	}
	return &snap
}

func saveCache(path string, snap *Snapshot) {
	if path == "" || snap == nil {
		return
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return
	}
	data, err := json.MarshalIndent(snap, "", "  ")
	if err != nil {
		return
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return
	}
	_ = os.Rename(tmp, path)
}

func isFresh(st *model.ProviderStatus, now time.Time, ttl time.Duration) bool {
	if st == nil || st.CheckedAt.IsZero() {
		return false
	}
	// If any quota window's reset timestamp has just elapsed, immediately invalidate cache
	// so the newly reset 100% balance shows up without waiting for TTL expiry.
	if st.RateLimitPrimary != nil && st.RateLimitPrimary.ResetsAt != nil && !now.Before(*st.RateLimitPrimary.ResetsAt) {
		return false
	}
	if st.RateLimitSecondary != nil && st.RateLimitSecondary.ResetsAt != nil && !now.Before(*st.RateLimitSecondary.ResetsAt) {
		return false
	}
	age := now.Sub(st.CheckedAt)
	if age < 0 {
		return true
	}
	effectiveTTL := ttl
	if st.Error != "" && effectiveTTL > DefaultErrorTTL {
		effectiveTTL = DefaultErrorTTL
	}
	return age < effectiveTTL
}

// FetchAll probes AGY, Codex, and Claude concurrently (reusing fresh disk cache unless ForceRefresh).
func FetchAll(ctx context.Context, opts Options) *Snapshot {
	nowFn := opts.Now
	if nowFn == nil {
		nowFn = time.Now
	}
	now := nowFn().UTC()

	if opts.DisableLive || isTruthyEnv(os.Getenv("NOTCHRELAY_DISABLE_LIVE")) {
		return &Snapshot{
			UpdatedAt: now,
			Providers: map[model.AgentKind]*model.ProviderStatus{},
		}
	}

	ttl := opts.CacheTTL
	if ttl <= 0 {
		ttl = DefaultCacheTTL
	}
	timeout := opts.Timeout
	if timeout <= 0 {
		timeout = DefaultFetchTimeout
	}
	cachePath := opts.CachePath
	if cachePath == "" {
		cachePath = DefaultCachePath()
	}

	cached := loadCache(cachePath)
	out := &Snapshot{
		UpdatedAt: now,
		Providers: make(map[model.AgentKind]*model.ProviderStatus, 3),
	}

	var mu sync.Mutex
	var wg sync.WaitGroup
	dirty := false

	for _, kind := range model.AllAgents() {
		if !opts.ForceRefresh && cached != nil {
			if st, ok := cached.Providers[kind]; ok && isFresh(st, now, ttl) {
				cp := *st
				out.Providers[kind] = &cp
				continue
			}
		}

		dirty = true
		wg.Add(1)
		go func(k model.AgentKind) {
			defer wg.Done()
			pCtx, cancel := context.WithTimeout(ctx, timeout)
			defer cancel()

			var st *model.ProviderStatus
			switch k {
			case model.AgentAGY:
				st = ProbeAGY(pCtx, now)
			case model.AgentCodex:
				st = ProbeCodex(pCtx, now)
			case model.AgentClaude:
				st = ProbeClaude(pCtx, now)
			}
			if st != nil {
				// Preserve last-known-good live quota across transient timeouts/network hiccups
				// so the HUD never flickers back to local token estimates.
				if st.Error != "" && st.QuotaSource == SourceLocalOnly && cached != nil {
					if prev, ok := cached.Providers[k]; ok && prev != nil && prev.RateLimitPrimary != nil {
						preserved := *prev
						preserved.Error = st.Error
						preserved.CheckedAt = now
						st = &preserved
					}
				}
				mu.Lock()
				out.Providers[k] = st
				mu.Unlock()
			}
		}(kind)
	}

	wg.Wait()
	if dirty {
		saveCache(cachePath, out)
	}
	return out
}

func clampPercent(v float64) float64 {
	if v < 0 {
		return 0
	}
	if v > 100 {
		return 100
	}
	return v
}
