<p align="center">
  <img src="docs/assets/app-icon.png" width="112" height="112" alt="NotchRelay App Icon" />
</p>

<h1 align="center">NotchRelay</h1>

<p align="center">
  <a href="https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml"><img src="https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT" /></a>
  <a href="https://github.com/YaooGo/NotchRelay/releases/latest"><img src="https://img.shields.io/badge/macOS-14%2B%20%7C%2027.3%20Dynamic%20Island-0593C6.svg" alt="macOS 14+ | 27.3 Dynamic Island" /></a>
</p>

<p align="center">
  <strong>Real-time quota monitor &amp; zero-friction context handoff for Antigravity · Codex CLI · Claude Code — natively fused into macOS Dynamic Island and Liquid Glass.</strong>
</p>

<p align="center">
  <a href="README_CN.md">中文文档 (README_CN.md)</a> · <a href="DESIGN.md">Technical Design (DESIGN.md)</a> · <a href="https://github.com/YaooGo/NotchRelay/releases/latest">Releases</a>
</p>

<p align="center">
  <img src="docs/assets/hero-showcase.svg" alt="NotchRelay Native macOS Dynamic Island, Horizontal Liquid Glass Bar & Connections Onboarding" width="100%" />
</p>

---

## Highlights

Developers routinely switch between **Antigravity (AGY)**, **Codex CLI**, and **Claude Code** as tasks evolve or rate-limit windows fill up. NotchRelay runs **100% locally** with **zero cloud telemetry** and **zero API key storage**:

### 1. Real-Time Provider Quota Engine (Go CLI)
Instead of relying on rough token guesses, NotchRelay queries official local CLIs concurrently (with a 60s disk cache and stale-while-error fallback):
- **Antigravity (AGY)** — live `5h` & `7d` remaining quota and reset countdowns via `agy usage --json` (`live_cli`).
- **Codex CLI** — live `5h` & `7d` rate limits, plan tier, and workspace via `codex app-server --listen stdio://` JSON-RPC (`live_rpc`).
- **Claude Code** — `claude auth status` + OAuth usage API when credentials are present, gracefully falling back to local `~/.claude/projects` session logs without intrusive Keychain prompts.
- **Only shows active subscriptions** — unsubscribed or disconnected tools are hidden cleanly from HUD gauges and handoff routes.

### 2. Native macOS 27.3 Dynamic Island & Liquid Glass HUD
- **True Native Dynamic Island (`ActivityKit` + `WidgetKit`)** on macOS 27.3+ (coexists cleanly with system Now Playing like Apple Music / NetEase Cloud Music, with clean termination on quit).
- **3 Adaptive Layouts** switchable in 1 click or via Menu Bar (`⌘1` / `⌘2` / `⌘3`):
  - **Dynamic Island** — borderless obsidian-to-fluted-glass light stage melting seamlessly into the hardware pill.
  - **Horizontal Glass Bar** — floating, draggable Apple Liquid Glass card with integrated Quick Handoff.
  - **Vertical Glass Dock** — slim side rail with auto-positioning detail inspector & token sparkline.
- **280° `5H` Open-Bottom Dial + `7d` Mini Fuel Bar** — unmistakable primary `5H` quota arc paired with a sleek weekly `7d` fuel strip underneath (automatically highlighting low remaining quota in Hot Pink `#D83995`).
- **Remaining % / Used % Global Toggle** — defaults to **Remaining %**, synced live across Dynamic Island, Horizontal Bar, Vertical Dock, and Menu Bar.

### 3. 24-Hour Real-Sun Circadian Fluted-Glass Sky
No location permissions required — NotchRelay follows your local clock (`TimeZone.current`) to glide continuously through real solar lighting behind delicate vertical fluted frosted glass, synced across both the Liquid Glass HUD and Native Dynamic Island:

<p align="center">
  <img src="docs/assets/circadian-sky-strip.svg" alt="24-Hour Real-Sun Circadian Fluted Glass Sky: Morning, Noon, Afternoon, Sunset, Night" width="100%" />
</p>

> Right-click the menu bar icon → **Sky Atmosphere** to preview **Morning · Sunrise**, **Noon · Clear Sky**, **Afternoon · Golden**, **Sunset · Dusk**, or **Night · Moonlight** anytime, or keep **Auto (Local Time)**.

### 4. First-Launch Connections & Zero-Friction Context Handoff
- **Connections & Accounts Onboarding (`⌘,`)** — auto-opens on first launch, showing install/login state and live `5h`/`7d` quota pills. Clicking **Sign In** or **Switch** opens your default browser directly for official OAuth sign-in (**zero Terminal windows**) and automatically syncs live quotas the moment authorization completes.
- **Compact Context Handoff (< 4 KB)** — distills any recent session (primary goal, recent instructions, touched files, `git status` / `git diff --stat`, key tool calls) and delivers to clipboard, `.notchrelay-handoff.md`, or opens Terminal / iTerm2 directly in the workspace.

---

## Quick Start

### 1. Install macOS App (Recommended — `.dmg`)

1. Download **`NotchRelay-v*-macos-arm64.dmg`** from [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest).
2. Drag **NotchRelay.app** into **Applications**.
3. If macOS Gatekeeper warns on first launch (ad-hoc signed open-source build), run once:
   ```bash
   xattr -cr /Applications/NotchRelay.app
   ```
4. Launch **NotchRelay** — the **Connections & Accounts** onboarding window detects your local CLIs automatically and starts streaming live quotas.

### 2. Use the Go CLI (macOS & Linux)

```bash
# Build the zero-dependency Go CLI
make build-core

# Probe installed CLIs, login status & live 5h / 7d quotas
./dist/notchrelay providers
./dist/notchrelay providers --refresh --json

# Preview immediately without any local logs
./dist/notchrelay ls --demo
./dist/notchrelay usage --demo

# Inspect your real local sessions & live rolling quota
./dist/notchrelay ls --limit 10
./dist/notchrelay usage --window 5h
./dist/notchrelay usage --window 5h --refresh --json

# Distill & hand off a session (default: copies to clipboard)
./dist/notchrelay handoff --from agy --to codex
./dist/notchrelay handoff --from codex --to claude --open-terminal
./dist/notchrelay handoff --from claude --to agy --write-file
```

### 3. Build & Run Locally from Source (macOS 14+)

```bash
./scripts/dev.sh all   # Full verify: Go vet + test -race + CLI smoke + Release .app (with macOS 27.3 Live Activity if SDK installed)
./scripts/dev.sh app   # Fast incremental build + launch NotchRelay.app
make dmg               # Package dist/NotchRelay-v*-macos-arm64.dmg
```

---

## Architecture

```text
NotchRelay/
├── core/                                    # Pure Go stdlib CLI & live quota engine
│   ├── cmd/notchrelay/                      # providers | ls | usage | handoff | inspect | version
│   └── internal/
│       ├── model/                           # Unified Session, UsageReport (v1), ProviderStatus, HandoffBundle
│       ├── quota/                           # Concurrent live CLI/RPC/OAuth probes + 60s disk cache
│       ├── adapter/                         # Local session adapters (agy / codex / claude)
│       ├── distill/                         # Fast rule-based context distiller + git enricher
│       ├── handoff/                         # Clipboard, .notchrelay-handoff.md & Terminal/iTerm2 launcher
│       ├── usage/                           # Rolling-window aggregator + live quota overlay + --demo
│       └── config/                          # ~/.config/notchrelay/config.json + env overrides
├── macos/                                   # Native SwiftUI + AppKit app (macOS 14+)
│   ├── Package.swift
│   ├── Assets/AppIconSource.png             # 1024px Liquid Glass fluted-sky orb app icon master
│   ├── Sources/NotchRelayApp/               # NotchView, GaugeViews, CircadianSky, ConnectionsWindow, VisualEffectView, CoreBridge
│   └── LiveActivity/                        # macOS 27.3+ ActivityKit + WidgetKit Dynamic Island extension
│       ├── NotchRelayIslandKit/             # Shared ActivityAttributes framework
│       └── NotchRelayLiveExtension/         # Borderless fluted-glass Live Activity widget (.appex)
└── scripts/
    ├── make-icon.swift                      # Generates Apple-grid squircle AppIcon.icns from AppIconSource.png
    ├── build-app.sh                         # Bundles NotchRelay.app + embedded Go CLI
    ├── build-live-activity.sh               # Compiles & embeds macOS 27.3 Dynamic Island .appex (graceful no-op on macOS 14-26)
    └── dev.sh                               # Incremental dev workflow & pre-PR verification
```

---

## Configuration & Privacy

NotchRelay runs strictly locally and never sends telemetry. Optional environment overrides:

| Variable | Description |
| --- | --- |
| `NOTCHRELAY_AGY_DIR` | Override Antigravity log directories (colon-separated) |
| `NOTCHRELAY_CODEX_DIR` | Override `~/.codex/sessions` |
| `NOTCHRELAY_CLAUDE_DIR` | Override `~/.claude/projects` |
| `NOTCHRELAY_CACHE_DIR` | Override quota cache directory (default `~/.cache/notchrelay`) |
| `NOTCHRELAY_DISABLE_LIVE=1` | Disable live CLI/RPC probes and read local logs only |
| `NOTCHRELAY_CLAUDE_OAUTH_TOKEN` | Optional OAuth token for live Claude Code quota endpoint |
| `NOTCHRELAY_CLAUDE_KEYCHAIN=1` | Opt-in to reading macOS Keychain `"Claude Code-credentials"` |

## License

[MIT](LICENSE) © 2026 YaooGo
