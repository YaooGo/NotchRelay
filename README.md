<p align="center">
  <img src="docs/assets/app-icon.png" width="112" height="112" alt="NotchRelay App Icon" />
</p>

<h1 align="center">NotchRelay</h1>

<p align="center">
  <strong>Your AI coding quotas, living in the MacBook notch.</strong>
</p>

<p align="center">
  I switched to a MacBook with Dynamic Island and didn't want that notch going to waste — so I put my live <strong>Antigravity (AGY)</strong>, <strong>Codex CLI</strong>, and <strong>Claude Code</strong> quotas right inside it. Glance up and you immediately know what's left; I also tucked in an <code>⌥A</code> quick screenshot hotkey so I wouldn't need a separate screenshot tool.
</p>

<p align="center">
  <a href="https://github.com/YaooGo/NotchRelay/releases/latest"><img src="https://img.shields.io/badge/Download_for_macOS-Latest_Release-0593C6?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="Download for macOS" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" alt="License: MIT" /></a>
  <a href="https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/YaooGo/NotchRelay/ci.yml?branch=main&amp;style=for-the-badge&amp;label=CI" alt="CI" /></a>
</p>

<p align="center">
  <sub>macOS 12+ · Apple Silicon &amp; Intel · ~7.7 MB · 100% local, zero telemetry, no API keys stored · <a href="README_CN.md">中文文档</a></sub>
</p>

<!-- <p align="center"><img src="docs/assets/demo.gif" alt="NotchRelay demo" width="100%" /></p> -->

<p align="center">
  <img src="docs/assets/hero-showcase.svg" alt="NotchRelay Native macOS Dynamic Island, Horizontal Liquid Glass Bar &amp; Connections Onboarding" width="100%" />
</p>

## Why NotchRelay

👀 **Live `5h` / `7d` quotas in the notch** — Queries official local CLIs concurrently for **Antigravity (AGY)**, **Codex CLI**, and **Claude Code**, displaying real remaining `5h` and `7d` quotas and reset countdowns right in the Dynamic Island and Liquid Glass HUD.

🔁 **One-click context handoff on low quota** — When an active agent drops to **≤15%** (while another has ≥30%), NotchRelay nudges you to relay; one click distills your current task, git diff, and touched files (< 6 KB) so you can copy or launch directly into another agent.

📸 **Bonus: `⌥A` quick screenshot** — Press **`⌥A`** anywhere to capture a region (or `Space` for a window) straight to your clipboard as lossless Retina PNG/TIFF for instant **`⌘V`** pasting, complete with a floating Liquid Glass preview and pin-on-screen.

## Install in 1 minute

1. **Download & drag to Applications** — Get the `.dmg` for your Mac from [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest) (`macos-arm64.dmg` for Apple Silicon on macOS 12+, `macos-x86_64.dmg` for Intel Macs on macOS 12+, or `macos-arm64-island.dmg` for native Dynamic Island on macOS 27.3+) and drag **NotchRelay.app** into **Applications**.
2. **Clear Gatekeeper quarantine once** — Because this open-source build is ad-hoc signed rather than notarized with a paid Apple Developer certificate, macOS blocks the first launch until you run:
   ```bash
   xattr -cr /Applications/NotchRelay.app
   ```
3. **Open & connect automatically** — Launch **NotchRelay**; the onboarding window automatically detects your installed local CLIs and starts showing live quotas immediately.

> **Privacy:** 100% local, zero telemetry, and zero API keys stored — NotchRelay only talks to the official CLIs already on your Mac. See [Configuration & Privacy](#configuration--privacy) for details.

---

## Highlights

Developers routinely switch between **Antigravity (AGY)**, **Codex CLI**, and **Claude Code** as tasks evolve or rate-limit windows fill up. NotchRelay runs **100% locally** with **zero cloud telemetry** and **zero API key storage**:

### 1. Real-Time Provider Quota Engine (Go CLI)
Instead of relying on rough token guesses, NotchRelay queries official local CLIs concurrently (with a reset-aware 25s disk cache, instant invalidation when `resets_at` elapses, automatic wake/expand refresh, and stale-while-error fallback):
- **Antigravity (AGY)** — live `5h` & `7d` remaining quota and reset countdowns via `agy usage --json` (`live_cli`).
- **Codex CLI** — live `5h` & `7d` rate limits, plan tier, and workspace via `codex app-server --listen stdio://` JSON-RPC (`live_rpc`), rendered with an authentic 6-petal OpenAI blossom mark.
- **Claude Code** — `claude auth status` + OAuth usage API when credentials are present, gracefully falling back to local `~/.claude/projects` session logs without intrusive Keychain prompts.
- **Only shows active subscriptions** — unsubscribed or disconnected tools are hidden cleanly from HUD gauges and handoff routes.

### 2. Native macOS 27.3 Dynamic Island & System-Synced Liquid Glass HUD
- **True Native Dynamic Island (`ActivityKit` + `WidgetKit`)** on macOS 27.3+ (coexists cleanly with system Now Playing like Apple Music / NetEase Cloud Music, with clean termination on quit), plus **flush classic MacBook notch (`classicNotch`)** fit with full-height top-edge concave ears on older notch Macs (macOS 12+).
- **System-Synced Liquid Glass Translucency** — on macOS 26/27+, floating HUD cards, vertical dock, and studio windows run on pure native `NSGlassEffectView` with crisp `20–22pt` corners, dynamically tracking **System Settings → Appearance → Liquid Glass** transparency in real time (falling back cleanly to airy `NSVisualEffectView` frosted glass on macOS 12–15).
- **Pin Your Preferred Collapsed Gauge (`📌`)** — when multiple subscriptions are connected, hover/select any card and tap `📌` (or use **Menu Bar → Dynamic Island Gauge**) to choose which agent stays visible in the compact pill & minimal bubble.
- **3 Adaptive Layouts** switchable in 1 click or via Menu Bar (`⌘1` / `⌘2` / `⌘3`), with a crisp single-body morph and explicit **`×`** button to retract back into the Dynamic Island:
  - **Dynamic Island** — borderless obsidian-to-fluted-glass light stage melting seamlessly into the hardware pill.
  - **Horizontal Glass Bar** — floating, draggable Apple Liquid Glass card with integrated Quick Handoff.
  - **Vertical Glass Dock** — slim side rail with auto-positioning detail inspector & token sparkline.
- **280° `5H` Open-Bottom Dial + `7d` Mini Fuel Bar** — unmistakable primary `5H` quota arc paired with a sleek weekly `7d` fuel strip underneath (automatically highlighting low remaining quota in Hot Pink `#D83995`).
- **Remaining % / Used % Global Toggle** — defaults to **Remaining %**, synced live across Dynamic Island, Horizontal Bar, Vertical Dock, and Menu Bar.

<p align="center">
  <img src="docs/assets/island-coexistence-showcase-en.svg" alt="NotchRelay Native macOS 27.3 Dynamic Island Dual-Activity Coexistence: Primary Pill and Minimal Bubble with Music" width="100%" />
</p>

### 3. 24-Hour Real-Sun Circadian Fluted-Glass Sky
No location permissions required — NotchRelay follows your local clock (`TimeZone.current`) to glide continuously through real solar lighting behind delicate vertical fluted frosted glass, synced across both the Liquid Glass HUD and Native Dynamic Island:

<p align="center">
  <img src="docs/assets/circadian-sky-strip.svg" alt="24-Hour Real-Sun Circadian Fluted Glass Sky: Morning, Noon, Afternoon, Sunset, Night" width="100%" />
</p>

> Right-click the menu bar icon → **Sky Atmosphere** to preview **Morning · Sunrise**, **Noon · Clear Sky**, **Afternoon · Golden**, **Sunset · Dusk**, or **Night · Moonlight** anytime, or keep **Auto (Local Time)**.

### 4. Context Handoff 2.0 (Direct From → To + Studio + Low-Quota Auto-Relay)
- **User-Selectable `From → To` Quick Handoff on the Main HUD** — pick your source agent (`AGY | Codex | Claude`, auto-following your active or inspected chat) right on the main card and 1-click relay to any other connected agent across all 6 directions (`AGY ⇄ Codex ⇄ Claude`), with Copy / Terminal mode toggle (`⌥Click` to invert).
- **Context Handoff Studio (`Studio` button or `⌘K`)** — pick source & target agents (`AGY`, `Codex`, `Claude`, with `⇄` swap), browse recent local sessions, add an optional **Priority Note** (`--note`), preview the live distilled Markdown bundle, and deliver in 1 click:
  - **Copy Prompt / Copy for AGY** — paste directly into **Antigravity**, **Orca**, IDE chats, or any agent window.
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

1. Download the installer for your Mac from [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest): `NotchRelay-v*-macos-arm64.dmg` (Apple Silicon, macOS 12+), `NotchRelay-v*-macos-x86_64.dmg` (Intel, macOS 12+), or `NotchRelay-v*-macos-arm64-island.dmg` (Apple Silicon + macOS 27.3+ native Dynamic Island).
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

### 3. Build & Run Locally from Source (macOS 12+)

```bash
./scripts/dev.sh all   # Full verify: Go vet + test -race + CLI smoke + Release .app (with macOS 27.3 Live Activity if SDK installed)
./scripts/dev.sh app   # Fast incremental build + launch NotchRelay.app
make dmg               # Package dist/NotchRelay-v*-macos-arm64.dmg (or host arch)
make dmg-intel         # Package dist/NotchRelay-v*-macos-x86_64.dmg (Intel macOS 12+)
make dmg-universal     # Package dist/NotchRelay-v*-macos-universal.dmg (arm64 + x86_64)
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
├── macos/                                   # Native SwiftUI + AppKit app (macOS 12+)
│   ├── Package.swift
│   ├── Assets/AppIconSource.png             # 1024px Liquid Glass fluted-sky orb app icon master
│   ├── Sources/NotchRelayApp/               # NotchView, GaugeViews, HandoffStudioWindow, ConnectionsWindow, ScreenshotManager, GlobalHotkeyManager, AppLanguage, CircadianSky, CoreBridge
│   └── LiveActivity/                        # macOS 27.3+ ActivityKit + WidgetKit Dynamic Island extension
│       ├── NotchRelayIslandKit/             # Shared ActivityAttributes framework
│       └── NotchRelayLiveExtension/         # Borderless fluted-glass Live Activity widget (.appex)
└── scripts/
    ├── make-icon.swift                      # Generates Apple-grid squircle AppIcon.icns from AppIconSource.png
    ├── build-app.sh                         # Bundles NotchRelay.app + embedded Go CLI
    ├── build-live-activity.sh               # Compiles & embeds macOS 27.3 Dynamic Island .appex (graceful no-op on macOS 12-26)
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
