# NotchRelay — Technical Design & Execution Blueprint

> **One-liner**: Seamless context handoff across AI coding agents (**Antigravity / Codex CLI / Claude Code**) paired with a sleek **macOS Notch "Dynamic Island"** widget for live quota monitoring and 1-click agent switching.

---

## 1. Product Positioning & Core Value

1. **Zero-Friction Context Handoff (CLI + One-Click)**
   - Automatically discovers recent local sessions from **Antigravity (AGY)**, **Codex CLI**, and **Claude Code**.
   - Distills a session into a clean, compact **Universal Handoff Bundle** (user goal, key decisions, touched files, current `git status`/`git diff --stat`, recent turns, pending next steps).
   - Hands off directly to the target agent (`notchrelay handoff --from agy --to codex`) via clipboard, `.notchrelay-handoff.md`, or launching the target CLI in the exact same workspace directory.
2. **macOS Notch "Dynamic Island" HUD (Visual Viral Hook)**
   - **Collapsed pill** hugging the MacBook notch: active agent dot + subtle quota bar (`AGY · Codex · CC`).
   - **Expanded panel** on hover/click (spring animation):
     - Per-agent token/quota usage bars & window reset countdown
     - Current detected workspace & active conversation title
     - 1-click handoff triggers: `AGY → Codex`, `Codex → Claude`, `Claude → AGY`, `Copy Context`
   - Graceful fallback to a top-center pill + menu-bar popover on non-notch displays.
3. **100% Local & Privacy-First**
   - Reads only local session transcripts and local CLI/config data. Zero cloud telemetry, zero API key exfiltration, zero brittle cookie scraping.

---

## 2. System Architecture (Go Core + SwiftUI Notch App)

```text
NotchRelay/
├── core/                          # Go module: github.com/YaooGo/NotchRelay
│   ├── cmd/notchrelay/            # Single-binary CLI entry point
│   │   └── main.go                # ls | inspect | handoff | usage | serve
│   ├── internal/
│   │   ├── model/                 # Unified Session, Turn, Usage, HandoffBundle structs
│   │   ├── adapter/
│   │   │   ├── adapter.go         # Common Adapter interface
│   │   │   ├── agy/               # Antigravity (~/.gemini/antigravity/brain/<id>/.system_generated/logs/transcript.jsonl)
│   │   │   ├── codex/             # Codex CLI (~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl)
│   │   │   └── claude/            # Claude Code (~/.claude/projects/<project>/<id>.jsonl)
│   │   ├── distill/               # Rule-based fast context distiller + git diff enricher + optional LLM summarizer
│   │   ├── handoff/               # Clipboard writer, handoff prompt renderer, target CLI launcher
│   │   ├── usage/                 # Rolling 5h/daily token & cost aggregator + optional CLI quota parser
│   │   └── ipc/                   # Local Unix domain socket / JSON stdout bridge for macOS app
│   ├── go.mod
│   └── go.sum
├── macos/                         # SwiftUI + AppKit Notch App (macOS 14+)
│   ├── NotchRelayApp/
│   │   ├── NotchRelayApp.swift    # MenuBarExtra + NotchPanel lifecycle
│   │   ├── NotchWindow.swift      # Borderless NSPanel (.statusBar + 1, canJoinAllSpaces)
│   │   ├── NotchView.swift        # Collapsed pill ↔ Expanded Dynamic Island spring UI
│   │   ├── QuotaRowView.swift     # Per-agent progress bars & reset timers
│   │   ├── HandoffActionsView.swift
│   │   └── CoreBridge.swift       # Invokes bundled `notchrelay usage --json` & `notchrelay handoff`
│   └── project.yml                # XcodeGen spec (clean Git diffs, CI-friendly)
├── .github/workflows/
│   ├── ci.yml                     # Go test -race + go vet + Swift build check
│   └── release.yml                # GoReleaser + macOS universal .dmg packaging
├── docs/                          # Demo GIFs (vhs + macOS screen capture), architecture diagram
├── README.md                      # English primary README (first-screen Demo GIF!)
├── README_CN.md                   # Chinese README
└── LICENSE                        # MIT
```

### Why Go Core + SwiftUI Shell?
- **Dual audience**: Linux & terminal-first devs get a zero-dependency Go CLI (`go install` / `brew install`); macOS users get a gorgeous Dynamic Island `.dmg` app.
- **Clean 2-person parallel split**: Go backend/adapters and SwiftUI notch UI communicate strictly through versioned JSON schemas (`--json` / Unix socket), so two maintainers never block each other.

---

## 3. Core Technical Details

### 3.1 Session Adapter Interface (Go)
```go
type AgentKind string

const (
    AgentAGY    AgentKind = "agy"
    AgentCodex  AgentKind = "codex"
    AgentClaude AgentKind = "claude"
)

type Adapter interface {
    Kind() AgentKind
    Discover(limit int) ([]model.SessionMeta, error)
    Load(sessionID string) (*model.Session, error)
    Usage(window time.Duration) (*model.UsageSummary, error)
}
```

### 3.2 Local Transcript Sources
| Agent | Typical Local Storage | Notes |
| --- | --- | --- |
| **Antigravity (AGY)** | `~/.gemini/antigravity/brain/<conv-id>/.system_generated/logs/transcript.jsonl` | Compact JSONL turns + artifacts dir in parent folder |
| **Codex CLI** | `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` | Standard OpenAI Codex rollout JSONL with token usage events |
| **Claude Code** | `~/.claude/projects/<encoded-cwd>/<session-id>.jsonl` | JSONL messages with `cwd`, `message`, and `usage` fields |

*(Adapters should allow overriding base directories via env vars like `NOTCHRELAY_AGY_DIR`, `NOTCHRELAY_CODEX_DIR`, `NOTCHRELAY_CLAUDE_DIR` for deterministic offline unit tests!)*

### 3.3 Context Distiller (Fast, Token-Efficient Handoff)
Generate a compact Markdown handoff payload (< 2–4 KB by default) containing:
1. **Source Metadata**: agent name, workspace path, branch, timestamp.
2. **Goal & User Requests**: first user prompt + latest 3–5 user instructions.
3. **Current Workspace State**: `git status --short` + `git diff --stat` (if inside a git repo).
4. **Recent Decisions & Tool Actions**: distilled last N turns (stripping verbose tool outputs / base64 / huge logs).
5. **Explicit Handoff Instruction**: `"Continue directly from the state above without re-doing completed steps."`

### 3.4 Quota & Usage Tracking (Two-Layer Design)
- **Layer 1 (Always-On, 100% Reliable)**: Parse local transcript JSONL token usage (`input_tokens`, `output_tokens`, `cache_read_tokens`) across configurable rolling windows (e.g., 5-hour window & 24-hour window) against user-configured soft budgets in `~/.config/notchrelay/config.yaml`.
- **Layer 2 (Optional Provider Probes)**: Opt-in local command/status probes (e.g., official CLI status outputs or user-configured quota scripts) with graceful fallback to Layer 1 so the UI never breaks if an upstream web endpoint changes.

### 3.5 macOS Notch "Dynamic Island" Implementation
- Use an `NSPanel` subclass (`styleMask: [.borderless, .nonactivatingPanel]`, `level = .statusBar + 1`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`, `isOpaque = false`, `backgroundColor = .clear`).
- Compute notch geometry via `NSScreen.main?.safeAreaInsets.top` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`.
- On non-notch screens (`safeAreaInsets.top == 0`), position a sleek floating pill centered at `frame.maxY - menuBarHeight` (plus an optional `MenuBarExtra` icon).
- Animate expand/collapse with SwiftUI `.spring(response: 0.32, dampingFraction: 0.8)` using an `NSTrackingArea` hover detector + click-outside dismissal.

---

## 4. Two-Maintainer Division & 2-Week MVP Roadmap

### Week 1 — Go Core CLI MVP (`v0.1.0-alpha`)
- **Maintainer A (YaooGo — Go Core)**:
  - Issue #1: `core/internal/model` + `Adapter` interface & config loader
  - Issue #2: Antigravity (`agy`) transcript adapter + fixture unit tests
  - Issue #3: Codex CLI & Claude Code transcript adapters + fixture unit tests
  - Issue #4: Context distiller + `notchrelay ls / handoff / usage --json` commands
- **Maintainer B (Friend — CLI UX, CI & macOS Prep)**:
  - Issue #5: GitHub Actions CI (`go test -race`, `go vet`, `golangci-lint`), MIT `LICENSE`, repo templates
  - Issue #6: Terminal table/progress styling (`lipgloss`) & `--demo` mode (so anyone can preview without real logs!)
  - Issue #7: XcodeGen SwiftUI project skeleton + Notch `NSPanel` hover expand/collapse prototype

### Week 2 — macOS Dynamic Island + Polish + `v0.1.0` Release
- Wire `CoreBridge.swift` to bundled `notchrelay` Go binary (`usage --json` polling every 15s + 1-click `handoff` action + macOS notification toast).
- Add `goreleaser` + universal macOS `.dmg` build + `brew install --cask` tap.
- Record **10-second hero GIF**: hover MacBook notch → Dynamic Island expands showing live AGY / Codex / Claude bars → click `AGY → Codex` → Codex terminal opens continuing the exact task.
- Finalize bilingual `README.md` + `README_CN.md` with first-screen GIF.

*(Bonus: Working via feature branches + PRs + GitHub Review Suggestions between the two maintainers naturally earns **Pull Shark x2**, **Pair Extraordinaire**, and **YOLO** through genuine teamwork!)*

---

## 5. Launch & Star Growth Checklist (Target: 16 → 128+ Stars)

- [ ] Repository Topics set: `macos`, `notch`, `dynamic-island`, `golang`, `swiftui`, `claude-code`, `codex`, `antigravity`, `ai-agents`, `cli`
- [ ] First-screen 10s GIF in `README.md` + `--demo` flag for zero-setup trying
- [ ] Release `v0.1.0` with prebuilt binaries & `.dmg`
- [ ] Post launch story ("Why I built a Dynamic Island context switcher for AGY / Codex / Claude Code") on:
  - V2EX (分享创造)
  - Linux.do / 掘金
  - 阮一峰《科技爱好者周刊》GitHub 自荐
  - Reddit: `r/ClaudeAI`, `r/macapps`, `r/golang`
  - Hacker News (`Show HN: NotchRelay – Dynamic Island quota HUD & context handoff for AI coding agents`)
