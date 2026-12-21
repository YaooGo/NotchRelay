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
Instead of relying on rough token guesses, NotchRelay queries official local CLIs concurrently (with a reset-aware 25s disk cache, instant invalidation when `resets_at` elapses, automatic wake/expand refresh, and stale-while-error fallback):
- **Antigravity (AGY)** — live `5h` & `7d` remaining quota and reset countdowns via `agy usage --json` (`live_cli`).
- **Codex CLI** — live `5h` & `7d` rate limits, plan tier, and workspace via `codex app-server --listen stdio://` JSON-RPC (`live_rpc`), rendered with an authentic 6-petal OpenAI blossom mark.
- **Claude Code** — `claude auth status` + OAuth usage API when credentials are present, gracefully falling back to local `~/.claude/projects` session logs without intrusive Keychain prompts.
- **Only shows active subscriptions** — unsubscribed or disconnected tools are hidden cleanly from HUD gauges and handoff routes.

### 2. Native macOS 27.3 Dynamic Island & Liquid Glass HUD
- **True Native Dynamic Island (`ActivityKit` + `WidgetKit`)** on macOS 27.3+ (coexists cleanly with system Now Playing like Apple Music / NetEase Cloud Music, with clean termination on quit).
- **Pin Your Preferred Collapsed Gauge (`📌`)** — when multiple subscriptions are connected, hover/select any card and tap `📌` (or use **Menu Bar → Dynamic Island Gauge**) to choose which agent stays visible in the compact pill & minimal bubble.
- **3 Adaptive Layouts** switchable in 1 click or via Menu Bar (`⌘1` / `⌘2` / `⌘3`), with a crisp single-body morph and explicit **`×`** button to retract back into the Dynamic Island:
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

### 4. Context Handoff 2.0 (Studio + Low-Quota Auto-Relay)
- **Context Handoff Studio (`Studio` button or `⌘K`)** — pick source & target agents (`AGY`, `Codex`, `Claude`, with `⇄` swap), browse recent local sessions, add an optional **Priority Note** (`--note`), preview the live distilled Markdown bundle, and deliver in 1 click:
  - **Copy Prompt** — paste directly into **Orca**, IDE chats, or any agent window.
  - **Continue in Codex / Claude (Terminal)** — opens Terminal / iTerm2 directly in the exact project directory using a cached prompt under `~/.cache/notchrelay/handoffs/` so your **`git status` stays 100% clean**.
  - **Write `.md`** — explicitly writes `.notchrelay-handoff.md` into the workspace when you want a file reference.
- **Smarter, Zero-Noise Distillation (< 6 KB)** — automatically captures current focus, original thread goal, recent user requests, `git log -n 5 --oneline`, `git status --short`, `git diff --stat`, and cleaned project-relative touched files while stripping read/list tool noise.
- **Low-Quota Auto-Relay Nudge** — when any active agent drops to ≤15% remaining while another connected agent has ≥30% remaining, a 1-click relay banner appears automatically in `QUICK HANDOFF`.

### 5. 3-Step Interactive Onboarding & Ultra-Lightweight Multi-Language
- **Interactive First-Launch Guide & Quick Start (`⌘?`)** — walks new users through **1. Connect Agents** (silent browser OAuth sign-in with zero Terminal popups) → **2. Dynamic Island & HUD** (with live `Preview HUD`) → **3. Context Handoff** (with direct `Try Studio` launch).
- **8 Mainstream Languages + Auto (Zero Bloat)** — single-file, zero-dependency live switcher (**Auto / English / 简体中文 / 繁體中文 / 日本語 / 한국어 / Español / Français / Deutsch**) accessible from the onboarding `🌐` globe button or **Menu Bar → Language**, persisted in `UserDefaults` with instant hot-switching (DMG remains ~7.7 MB).

### 6. Quick Screenshot to Clipboard (`⌥A` + Custom Shortcut Picker)
- **Zero-Friction Capture & Paste (`⌥A`)** — press **`⌥A`** globally from any app (or tap the camera icon in the HUD / Menu Bar) to drag-select a region (or press `Space` for a window, `Esc` to cancel). Lossless Retina **PNG + TIFF** is written straight to the clipboard for instant **`⌘V`** pasting into WeChat, Feishu, Slack, Orca, Discord, IDEs, and chats.
- **Customizable Global Shortcut Picker** — open **Menu Bar → Screenshot Options → Shortcut Settings…** (or **`⌥Click` / right-click** the HUD camera button) to pick from 8 presets (`⌥A`, `⌥S`, `⌥X`, `⌃⌥A`, `⌘⇧1`, `⌘⇧2`, `⌘⇧A`, `⌘⇧X`) or record any custom key combo — powered by Carbon `RegisterEventHotKey` with zero Accessibility permissions required.
- **Non-Activating Liquid Glass Preview & Pin-on-Screen** — shows an auto-dismissing bottom-right preview pill without stealing keyboard focus, with 1-click **Re-copy**, **Save to Desktop (`⌥Click` Save As…)**, and **Pin Screenshot on Screen** (always-on-top draggable & aspect-locked floating reference window).

<p align="center">
  <img src="docs/assets/screenshot-showcase.svg" alt="NotchRelay Quick Screenshot Workflow: Option+A Capture, Liquid Glass Preview &amp; Pin-on-Screen, Custom Shortcut Picker" width="100%" />
</p>

---

## Quick Start

### 1. Install macOS App (Recommended — `.dmg`)

1. On Apple Silicon, download the standard installer `NotchRelay-v*-macos-arm64.dmg` for macOS 14+ or `NotchRelay-v*-macos-arm64-island.dmg` for native Dynamic Island on macOS 27.3+ from [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest).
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
./dist/notchrelay handoff --from agy --to codex --note "Finish login timeout fix" --open-terminal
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
│       ├── quota/                           # Concurrent live CLI/RPC/OAuth probes + reset-aware 25s cache
│       ├── adapter/                         # Local session adapters (agy / codex / claude)
│       ├── distill/                         # Noise-free context distiller (focus, git log/status/diff, relative files)
│       ├── handoff/                         # Clipboard, cached git-clean Terminal/iTerm2 launcher & .md export
│       ├── usage/                           # Rolling-window aggregator + live quota overlay + --demo
│       └── config/                          # ~/.config/notchrelay/config.json + env overrides
├── macos/                                   # Native SwiftUI + AppKit app (macOS 14+)
│   ├── Package.swift
│   ├── Assets/AppIconSource.png             # 1024px Liquid Glass fluted-sky orb app icon master
│   ├── Sources/NotchRelayApp/               # NotchView, GaugeViews, HandoffStudioWindow, ConnectionsWindow, ScreenshotManager, GlobalHotkeyManager, AppLanguage, CircadianSky, CoreBridge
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
