package config

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

const (
	EnvAGYDir    = "NOTCHRELAY_AGY_DIR"
	EnvCodexDir  = "NOTCHRELAY_CODEX_DIR"
	EnvClaudeDir = "NOTCHRELAY_CLAUDE_DIR"
	EnvConfig    = "NOTCHRELAY_CONFIG"
)

// Config holds local storage directories and rolling-window soft budgets.
type Config struct {
	AGYDirs   []string `json:"agy_dirs"`
	CodexDir  string   `json:"codex_dir"`
	ClaudeDir string   `json:"claude_dir"`

	// Budgets5h defines soft token budgets per 5-hour rolling window for each agent.
	Budgets5h map[model.AgentKind]int64 `json:"budgets_5h"`
}

// Default returns a Config populated with standard local paths and sensible defaults.
func Default() *Config {
	home, _ := os.UserHomeDir()

	agyDirs := []string{
		filepath.Join(home, ".gemini", "antigravity", "brain"),
		filepath.Join(home, "Library", "Application Support", "orca", "agy-sessions"),
	}

	return &Config{
		AGYDirs:   agyDirs,
		CodexDir:  filepath.Join(home, ".codex", "sessions"),
		ClaudeDir: filepath.Join(home, ".claude", "projects"),
		Budgets5h: map[model.AgentKind]int64{
			model.AgentAGY:    2_000_000,
			model.AgentCodex:  2_000_000,
			model.AgentClaude: 2_000_000,
		},
	}
}

// Load merges defaults, optional ~/.config/notchrelay/config.json, and environment overrides.
func Load() *Config {
	cfg := Default()

	cfgPath := os.Getenv(EnvConfig)
	if cfgPath == "" {
		if home, err := os.UserHomeDir(); err == nil {
			cfgPath = filepath.Join(home, ".config", "notchrelay", "config.json")
		}
	}
	if cfgPath != "" {
		if data, err := os.ReadFile(cfgPath); err == nil {
			var fileCfg Config
			if json.Unmarshal(data, &fileCfg) == nil {
				if len(fileCfg.AGYDirs) > 0 {
					cfg.AGYDirs = fileCfg.AGYDirs
				}
				if fileCfg.CodexDir != "" {
					cfg.CodexDir = fileCfg.CodexDir
				}
				if fileCfg.ClaudeDir != "" {
					cfg.ClaudeDir = fileCfg.ClaudeDir
				}
				for k, v := range fileCfg.Budgets5h {
					if v > 0 {
						cfg.Budgets5h[k] = v
					}
				}
			}
		}
	}

	if v := strings.TrimSpace(os.Getenv(EnvAGYDir)); v != "" {
		parts := filepath.SplitList(v)
		cleaned := make([]string, 0, len(parts))
		for _, p := range parts {
			if p = strings.TrimSpace(p); p != "" {
				cleaned = append(cleaned, p)
			}
		}
		if len(cleaned) > 0 {
			cfg.AGYDirs = cleaned
		}
	}
	if v := strings.TrimSpace(os.Getenv(EnvCodexDir)); v != "" {
		cfg.CodexDir = v
	}
	if v := strings.TrimSpace(os.Getenv(EnvClaudeDir)); v != "" {
		cfg.ClaudeDir = v
	}

	return cfg
}

// BudgetForWindow scales the configured 5-hour token budget proportionally to the requested window.
func (c *Config) BudgetForWindow(agent model.AgentKind, window time.Duration) int64 {
	base := c.Budgets5h[agent]
	if base <= 0 {
		base = 2_000_000
	}
	if window <= 0 {
		return base
	}
	scale := float64(window) / float64(5*time.Hour)
	if scale <= 0 {
		scale = 1
	}
	scaled := int64(float64(base) * scale)
	if scaled < 1 {
		scaled = 1
	}
	return scaled
}
