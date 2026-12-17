# NotchRelay

[![CI](https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml/badge.svg)](https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

> **面向 Antigravity · Codex CLI · Claude Code 的无缝上下文交接引擎 + macOS 刘海屏「灵动岛」配额监控悬浮窗。**

[English README](README.md) · [技术设计文档 (DESIGN.md)](DESIGN.md)

---

## 核心能力

在日常开发中，我们经常在 **Antigravity (AGY)**、**Codex CLI** 与 **Claude Code** 之间切换，既容易丢失上下文，也很难一眼看清各工具的额度消耗。NotchRelay **100% 本地运行、零云端上报、不读取任何 API Key**：

1. **零摩擦上下文交接（Go 核心 CLI）**
   - 自动发现本机 AGY（含 `~/.gemini/antigravity/brain` 与 Orca 托管会话）、Codex CLI（`~/.codex/sessions`）、Claude Code（`~/.claude/projects`）的本地会话日志。
   - 快速蒸馏生成 **< 4 KB 的紧凑 Markdown 交接包**（核心目标、近期指令、涉及文件、`git status` / `git diff --stat`、近期关键工具调用与结论）。
   - 一键写入剪贴板、生成 `.notchrelay-handoff.md`，或直接在原工作目录拉起目标 CLI 继续干活。
2. **macOS 刘海屏「灵动岛」HUD（SwiftUI + AppKit）**
   - **收起态**：贴合 MacBook 刘海（非刘海屏自动降级为顶部居中悬浮胶囊），展示当前活跃 Agent 状态点与精简额度条。
   - **展开态**（悬停/点击弹簧动画展开）：
     - 各 Agent 滚动窗口 Token 用量条、真实 Codex 5h/7d 限额重置倒计时；
     - 一键跨工具交接按钮：`AGY → Codex`、`Codex → Claude`、`Claude → AGY`、`Copy Active`。

---

## 快速开始

### 1. 使用 Go CLI（支持 macOS / Linux）

```bash
# 编译零依赖 Go CLI
make build-core

# 无需本地日志，直接体验 Demo 模式
./dist/notchrelay ls --demo
./dist/notchrelay usage --demo

# 查看本机真实会话与 5 小时滚动窗口用量
./dist/notchrelay ls --limit 10
./dist/notchrelay usage --window 5h
./dist/notchrelay usage --window 5h --json

# 生成上下文交接包（默认自动复制到剪贴板）
./dist/notchrelay handoff --from agy --to codex
./dist/notchrelay handoff --from codex --to claude --stdout
./dist/notchrelay handoff --from claude --to agy --write-file
```

### 2. 编译并启动 macOS 灵动岛应用（macOS 14+）

```bash
# 编译 Go Core + SwiftUI 应用，打包生成 dist/NotchRelay.app
make app

# 启动刘海屏灵动岛 HUD
open dist/NotchRelay.app
```

鼠标悬停在屏幕顶部刘海胶囊上即可展开灵动岛；也可通过右上角菜单栏图标随时刷新、切换 Demo 模式或显隐悬浮窗。

---

## 本地测试与开发

```bash
make test-core     # 运行 go vet 与 go test -race
make build-macos   # 编译 SwiftUI macOS 应用
```

支持通过环境变量覆盖日志目录（方便离线测试与自定义路径）：`NOTCHRELAY_AGY_DIR`、`NOTCHRELAY_CODEX_DIR`、`NOTCHRELAY_CLAUDE_DIR`。

## 开源协议

[MIT](LICENSE) © 2026 YaooGo
