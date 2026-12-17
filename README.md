# NotchRelay

[![CI](https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml/badge.svg)](https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

> **Seamless context handoff across AI coding agents (Antigravity · Codex CLI · Claude Code) paired with a native macOS Notch "Dynamic Island" quota HUD.**

[中文文档 (README_CN.md)](README_CN.md) · [Technical Design (DESIGN.md)](DESIGN.md)

---

## Why NotchRelay?

Developers routinely bounce between **Antigravity (AGY)**, **Codex CLI**, and **Claude Code** as tasks shift or rate-limit windows fill up—constantly losing context and guessing remaining quota.

NotchRelay solves both problems locally, with **zero cloud telemetry** and **zero API key exfiltration**:

1. **Zero-Friction Context Handoff (Go CLI)**
   - Automatically discovers recent local sessions from AGY (`~/.gemini/antigravity/brain` & Orca AGY sessions), Codex CLI (`~/.codex/sessions`), and Claude Code (`~/.claude/projects`).
   - Distills any session into a compact **< 4 KB Markdown Handoff Bundle** (primary goal, recent instructions, touched files, `git status` / `git diff --stat`, recent decisions & tool calls).
   - Delivers straight to your clipboard, `.notchrelay-handoff.md`, or launches the target CLI in the exact workspace.
2. **macOS Notch "Dynamic Island" HUD (SwiftUI + AppKit)**
   - **Collapsed pill** hugging the MacBook notch (or top-center pill on non-notch displays) showing the active agent dot and live quota progress.
   - **Expanded Dynamic Island** on hover/click with spring animation:
     - Per-agent rolling-window usage bars, token breakdowns, and live Codex 5h/7d rate-limit reset countdowns.
     - 1-click handoff actions: `AGY → Codex`, `Codex → Claude`, `Claude → AGY`, and `Copy Active`.

---

## Quick Start

### 1. Try the Go CLI (macOS & Linux)

```bash
# Build the zero-dependency Go CLI
make build-core

# Preview immediately without any local logs
./dist/notchrelay ls --demo
./dist/notchrelay usage --demo

# Inspect your real local sessions & rolling 5h usage
./dist/notchrelay ls --limit 10
./dist/notchrelay usage --window 5h
./dist/notchrelay usage --window 5h --json

# Distill & copy a context handoff bundle (default: copies to clipboard)
./dist/notchrelay handoff --from agy --to codex
./dist/notchrelay handoff --from codex --to claude --stdout
./dist/notchrelay handoff --from claude --to agy --write-file
```

### 2. Build & Launch the macOS Notch Dynamic Island App (macOS 14+)

```bash
# Builds Go CLI + SwiftUI app and bundles dist/NotchRelay.app
make app

# Launch the Dynamic Island HUD
open dist/NotchRelay.app
```

Hover over the top notch pill to expand the Dynamic Island, or use the Menu Bar icon to toggle Demo Mode, refresh usage, or hide/show the HUD.

---

## Architecture

```text
NotchRelay/
├── core/                         # Pure Go stdlib CLI & session engine
│   ├── cmd/notchrelay/           # ls | usage | handoff | inspect | version
│   └── internal/
│       ├── model/                # Unified Session, UsageReport (v1), HandoffBundle
│       ├── config/               # ~/.config/notchrelay/config.json + env overrides
│       ├── adapter/              # Common Adapter interface + agy / codex / claude
│       ├── distill/              # Fast rule-based context distiller + git enricher
│       ├── handoff/              # Clipboard, .notchrelay-handoff.md & target CLI launcher
│       └── usage/                # Rolling-window aggregator + --demo generator
├── macos/                        # Native SwiftUI + AppKit Dynamic Island app (macOS 14+)
│   ├── Package.swift
│   └── Sources/NotchRelayApp/    # NotchPanel, NotchView, QuotaRowView, CoreBridge
└── scripts/build-app.sh          # Bundles NotchRelay.app with embedded `notchrelay` binary
```

## Configuration & Privacy

NotchRelay reads only local JSONL transcripts on disk. Override paths or budgets via `~/.config/notchrelay/config.json` or environment variables:

- `NOTCHRELAY_AGY_DIR` — override Antigravity log directories (colon-separated)
- `NOTCHRELAY_CODEX_DIR` — override `~/.codex/sessions`
- `NOTCHRELAY_CLAUDE_DIR` — override `~/.claude/projects`

## Development

```bash
make test-core     # go vet + go test -race
make build-macos   # swift build -c release
```

## License

[MIT](LICENSE) © 2026 YaooGo
