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
   - **毛玻璃质感**：收起胶囊与展开卡片均采用多层实时背景模糊 + 顶部高光 + 边缘轮廓光。
   - **收起态**：贴合 MacBook 刘海（非刘海屏自动降级为顶部居中悬浮胶囊），**一次展示所有已检测到的订阅**（AGY / Codex / Claude 状态点 + 实时额度百分比），当前活跃 Agent 高亮显示。
   - **展开态**（悬停/点击弹簧动画展开）：
     - 各 Agent 滚动窗口 Token 用量条、5h/7d 限额标签、真实 Codex 限额重置倒计时，卡片高度随订阅数量自适应；
     - 一键跨工具交接按钮：`AGY → Codex`、`Codex → Claude`、`Claude → AGY`、`Copy Active`。
   - **可拖动 · 可收进菜单栏**：在任意非按钮区域按住即可拖动 HUD（自动记住位置）；也可将 HUD 收进菜单栏，状态栏会显示紧凑额度摘要（`AGY 26% · Codex 62% · Claude 26%`），左键点开 HUD，右键打开菜单。

---

## 快速开始

### 1. 安装 macOS 客户端（推荐：直接下载 `.dmg` 安装包）

1. 前往 [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest) 下载最新的 **`NotchRelay-v*-macos-arm64.dmg`**；
2. 双击打开 `.dmg`，将 **NotchRelay.app** 拖入 **Applications（应用程序）**；
3. 由于开源版暂未购买 Apple 开发者证书，首次打开如提示「无法验证开发者」，执行一次即可：
   ```bash
   xattr -cr /Applications/NotchRelay.app
   ```
4. 从聚焦搜索（Spotlight）或应用程序启动 **NotchRelay**——悬停即可展开毛玻璃 HUD，按住可自由拖到屏幕任意位置，点 📌 按钮可固定常驻显示。

### 2. 使用 Go CLI（支持 macOS / Linux）

可在 [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest) 直接下载对应平台的 CLI 压缩包，或源码编译：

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

### 3. 本地源码打包 `.dmg` 安装镜像（macOS 14+）

```bash
make dmg    # 生成 dist/NotchRelay-v0.1.0-macos-arm64.dmg
```

---

## 本地测试与开发

```bash
make test-core     # 运行 go vet 与 go test -race
make build-macos   # 编译 SwiftUI macOS 应用
```

支持通过环境变量覆盖日志目录（方便离线测试与自定义路径）：`NOTCHRELAY_AGY_DIR`、`NOTCHRELAY_CODEX_DIR`、`NOTCHRELAY_CLAUDE_DIR`。

## 开源协议

[MIT](LICENSE) © 2026 YaooGo
