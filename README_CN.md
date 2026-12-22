<p align="center">
  <img src="docs/assets/app-icon.png" width="112" height="112" alt="NotchRelay 应用图标" />
</p>

<h1 align="center">NotchRelay</h1>

<p align="center">
  <strong>把 AI 编程额度，塞进 Mac 的灵动岛。</strong>
</p>

<p align="center">
  换了带灵动岛的 Mac，觉得灵动岛不能白白浪费，于是把 <strong>Antigravity (AGY)</strong>、<strong>Codex CLI</strong> 和 <strong>Claude Code</strong> 的实时额度直接放进了灵动岛里——抬头一眼就知道还剩多少。顺手加了个 <code>⌥A</code> 快捷截图，不用再单独装截图插件。
</p>

<p align="center">
  <a href="https://github.com/YaooGo/NotchRelay/releases/latest"><img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD_macOS_%E7%89%88-%E6%9C%80%E6%96%B0%E5%8F%91%E8%A1%8C%E7%89%88-0593C6?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="下载 macOS 版" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" alt="License: MIT" /></a>
  <a href="https://github.com/YaooGo/NotchRelay/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/YaooGo/NotchRelay/ci.yml?branch=main&amp;style=for-the-badge&amp;label=CI" alt="CI" /></a>
</p>

<p align="center">
  <sub>macOS 12+ · Apple Silicon &amp; Intel · 约 7.7 MB · 100% 本地运行、零遥测、不存 API Key · <a href="README.md">English README</a></sub>
</p>

<!-- <p align="center"><img src="docs/assets/demo.gif" alt="NotchRelay demo" width="100%" /></p> -->

<p align="center">
  <img src="docs/assets/hero-showcase.svg" alt="NotchRelay 原生 macOS 灵动岛、横屏长虹毛玻璃条与首次连接引导" width="100%" />
</p>

## 为什么用 NotchRelay

👀 **抬头看清 `5h` / `7d` 真实额度** — 并发调用 **Antigravity (AGY)**、**Codex CLI** 与 **Claude Code** 官方本地 CLI，把真实剩余 `5h` / `7d` 额度与重置倒计时直接放进灵动岛和液态毛玻璃悬浮面板。

🔁 **低额度一键上下文接力** — 任一工具剩余额度 **≤15%**（且另一工具 ≥30%）时自动弹出接力提醒；一键蒸馏当前任务、git 改动与涉及文件（< 6 KB），直接复制或拉起另一个工具无缝续写。

📸 **顺手彩蛋：`⌥A` 快捷截图** — 任意界面按 **`⌥A`** 框选截屏（按 `Space` 切窗口），无损 Retina 图像直接进剪贴板、**`⌘V`** 秒粘贴，还带不抢焦点的毛玻璃预览与贴图置顶。

## 1 分钟装好

1. **下载 DMG 并拖进 Applications** — 前往 [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest) 按芯片选择安装包（Apple Silicon macOS 12+ 选 `macos-arm64.dmg`，Intel Mac macOS 12+ 选 `macos-x86_64.dmg`，Apple Silicon macOS 27.3+ 原生灵动岛选 `macos-arm64-island.dmg`），把 **NotchRelay.app** 拖入 **Applications（应用程序）**。
2. **首次启动解除隔离属性（执行一次即可）** — 开源版采用 ad-hoc 签名而未购买 Apple 开发者证书公证，macOS 首次打开会拦截提示，在终端执行一次即可放行：
   ```bash
   xattr -cr /Applications/NotchRelay.app
   ```
3. **打开即自动检测本机 CLI** — 启动 **NotchRelay**，引导窗会自动识别本机已安装的 CLI 并立即开始展示实时额度。

> **隐私说明：** 100% 本地运行、零遥测、不保存任何 API Key，仅与本机已安装的官方 CLI 通信。详见 [配置与隐私](#配置与隐私)。

---

## 核心特性

日常开发中，我们经常在 **Antigravity (AGY)**、**Codex CLI** 和 **Claude Code** 之间切换，既不想切工具后从头交代背景，也希望一眼看清每个工具真实剩余额度。NotchRelay **100% 本地运行、零云端上报、不保存任何 API Key**：

### 1. 实时服务端额度引擎（Go CLI）
告别不准的本地估算，直接并发调用官方本地 CLI 获取精确剩余额度与重置倒计时（内置 **25 秒重置感知缓存**——`resets_at` 一到点自动穿透重拉，且展开面板 / 系统唤醒自动刷新，带异常保留容错）：
- **Antigravity (AGY)**：调用官方 `agy usage --json`，实时获取 `5h` 与 `7d` 剩余比例及重置时间（`live_cli`）。
- **Codex CLI**：通过官方 `codex app-server --listen stdio://` JSON-RPC 读取 `account/rateLimits/read` 与 `account/read`，实时获取 `5h`/`7d` 限额、套餐与 Workspace（`live_rpc`），并配有精确 OpenAI 六瓣花结矢量图标。
- **Claude Code**：通过 `claude auth status` 检测登录态，有 OAuth 凭证时直连实时额度接口，无凭证时平滑回退 `~/.claude/projects` 本地日志，不弹打扰性的 Keychain 密码窗。
- **只展示你实际拥有的订阅**：未登录/未使用的 Agent 会自动在 HUD 与交接路由中隐藏。

### 2. 原生 macOS 27.3 灵动岛 + 跟随系统外观的液态毛玻璃 HUD
- **系统级原生灵动岛（`ActivityKit` + `WidgetKit`）**：在 macOS 27.3+ 上深度融入硬件灵动岛（可与网易云音乐 / Apple Music 播放胶囊共存，退出 App 自动彻底清理残留）；老款贴顶刘海 Mac（macOS 12+）自动对齐真实刘海高度并采用贴顶微凹肩弧轮廓贴合。
- **原生跟随系统 Liquid Glass 透明度**：在 macOS 26/27+ 上，悬浮条、竖屏 Dock 与工作台窗口底层直接使用苹果原生 `NSGlassEffectView` 并采用更利落的 `20–22pt` 圆角，实时响应 **系统设置 → 外观 → Liquid Glass** 透明度滑块（macOS 12–15 自动回退轻盈通透的 `NSVisualEffectView`）。
- **自定义缩放态展示的订阅（`📌`）**：配置多个订阅时，悬停/点选任意卡片点击 **`📌`**（或在菜单栏「灵动岛缩放态展示」中选择），即可固定收缩胶囊与最小化圆球中显示的订阅。
- **三种布局一键切换（`⌘1` / `⌘2` / `⌘3`）**：单一体弹性形变展开，右上角提供显式 **`×`** 关闭按钮一键收回灵动岛：
  - **原生灵动岛**：无内框、无描边的纯黑渐隐长虹磨砂玻璃光幕；
  - **横屏毛玻璃条**：可自由拖动的 Apple Liquid Glass 悬浮卡片，集成一键上下文交接；
  - **竖屏毛玻璃 Dock**：贴边窄条 + 自动避让侧边详情面板与 Token 波形图。
- **280° 开口 `5H` 主圆环 + 底部 `7d` 周额度细进度条**：底部缺口内嵌 `5H` 徽标，一眼突出 5 小时核心额度；周额度收束为精致副油表细条（余量 ≤15% 自动亮起热粉 `#D83995` 警示）。
- **全局「剩余 % / 已用 %」切换**：默认展示更直觉的 **剩余额度（Remaining %）**，一键切换同步生效于灵动岛、横屏条、竖屏 Dock 与菜单栏。

<p align="center">
  <img src="docs/assets/island-coexistence-showcase.svg" alt="NotchRelay macOS 27.3 原生灵动岛双活动共存：NotchRelay 居主位与退居右侧极简圆球双态展示" width="100%" />
</p>

### 3. 24 小时真实太阳昼夜流转长虹毛玻璃天光
无需任何定位权限，直接依据本机时区时间平滑演进真实日照色温，横屏/竖屏毛玻璃与原生灵动岛同步流转：

<p align="center">
  <img src="docs/assets/circadian-sky-strip.svg" alt="24 小时真实太阳长虹毛玻璃天光：清晨、正午、午后、傍晚、夜晚" width="100%" />
</p>

> 右键菜单栏图标 → **Sky Atmosphere**，可随时手动预览 **Morning（清晨橘金日出）**、**Noon（正午天蓝）**、**Afternoon（午后暖金）**、**Sunset（傍晚落日橘红）**、**Night（夜晚深蓝月光）**，或保持 **Auto (Local Time)** 随太阳自动流转。

### 4. 上下文迁移 2.0（主面板自由选方向 + 迁移工作台 + 低额度自动接力）
- **主面板自由选择「来源 → 目标」**：在灵动岛 / 悬浮条底部直接点选 **来源**（`AGY | Codex | Claude`，默认跟随当前活跃或正在查看的会话），下方即时生成指向其余全部已连接工具的一键 **目标** 接力按钮，全面支持 `AGY ⇄ Codex ⇄ Claude` 全部 6 条双向接力（支持复制 / 终端切换与 `⌥点击` 临时反转）。
- **上下文迁移工作台（`工作台 / Studio` 按钮或 `⌘K`）**：自由选择源与目标 Agent（`AGY / Codex / Claude`，支持 `⇄` 一键互换），从最近会话列表中精确挑选任意会话、选填**优先交接说明**（`--note`），实时预览蒸馏后的 Markdown，一键投递：
  - **复制上下文 / 复制给 AGY**：直接粘贴到 **Antigravity**、**Orca**、IDE 对话框或任意聊天窗口继续；
  - **在 Codex / Claude 中继续（终端直启）**：自动切到对应项目目录并带上下文启动 CLI，临时文件写入 `~/.cache/notchrelay/handoffs/`，**绝不污染仓库 `git status`**；
  - **写入 `.md`**：需要文件引用时可显式落盘 `.notchrelay-handoff.md`。
- **智能零噪声蒸馏（< 6 KB）**：自动提炼当前聚焦任务、初始目标、最近请求、最近 5 条 Git 提交（`git log`）、`git status` / `git diff --stat` 与干净的项目相对路径，过滤冗余读文件噪声。
- **低额度自动接力提醒**：任一活跃订阅 5h 剩余额度 ≤15% 且另一已连接订阅 ≥30% 时，悬浮框底部自动弹出 1 键接力条，直接预填迁移方向打开工作台。

### 5. 3 步交互式新手引导 & 超轻量多语言热切换
- **首次启动 3 步交互引导 & 新手指南（`⌘?`）**：手把手带新用户走完 **1. 连接订阅**（后台静默拉起浏览器 OAuth 授权，零终端弹窗）→ **2. 灵动岛与悬浮面板玩法**（内置 `预览悬浮面板` 现场体验）→ **3. 上下文迁移**（可一键直达迁移工作台）。
- **8 种主流语言 + 自动跟随系统（零膨胀）**：单文件零依赖实现（**自动跟随系统 / English / 简体中文 / 繁體中文 / 日本語 / 한국어 / Español / Français / Deutsch**），支持引导窗右上角 `🌐` 按钮或菜单栏随时切换，自动记住选择、0 延迟热生效不重启（完整 DMG 保持约 7.7 MB）。

### 6. 快捷截屏并复制（`⌥A` + 自定义快捷键）
- **零摩擦截屏即粘贴（`⌥A`）**：任意界面按下 **`⌥A`**（或点击 HUD / 菜单栏相机按钮）即可拖拽框选截屏（按 `Space` 切换窗口截屏、`Esc` 取消），松手自动将无损 Retina **PNG + TIFF** 写入剪贴板，直接 **`⌘V`** 即可粘贴发送到微信、飞书、Slack、Orca、Discord 或 IDE 对话框。
- **快捷键预设 & 自定义录制**：通过 **菜单栏 → 截屏选项 → 截屏快捷键设置…**（或 **`⌥点击` / 右键** HUD 相机按钮）打开 Liquid Glass 设置窗，支持 8 组常用预设一键切换（`⌥A`、`⌥S`、`⌥X`、`⌃⌥A`、`⌘⇧1`、`⌘⇧2`、`⌘⇧A`、`⌘⇧X`）与自定义组合键录制，基于 Carbon `RegisterEventHotKey` 实现，无需申请辅助功能权限。
- **不抢焦点的毛玻璃悬浮预览 & 贴图置顶**：截屏后在右下角弹出不抢焦点的 Liquid Glass 预览条（3.6 秒自动淡出、悬停暂停），支持一键 **重新复制**、**保存到桌面（`⌥点击` 另存为）** 以及 **贴图置顶到屏幕**（支持拖动与等比缩放，双击或 `Esc` 关闭）。

<p align="center">
  <img src="docs/assets/screenshot-showcase.svg" alt="NotchRelay 快捷截屏演示：⌥A 框选截屏、Liquid Glass 悬浮预览与贴图置顶、自定义快捷键选择" width="100%" />
</p>

---

## 快速开始

### 1. 安装 macOS 客户端（推荐：下载 `.dmg`）

1. 前往 [GitHub Releases](https://github.com/YaooGo/NotchRelay/releases/latest) 按芯片下载安装包：Apple Silicon（macOS 12+）选 `NotchRelay-v*-macos-arm64.dmg`，Intel 芯片（macOS 12+）选 `NotchRelay-v*-macos-x86_64.dmg`，Apple Silicon 且为 macOS 27.3+ 原生灵动岛选 `NotchRelay-v*-macos-arm64-island.dmg`。
2. 双击打开 `.dmg`，将 **NotchRelay.app** 拖入 **Applications（应用程序）**；
3. 开源版采用 Ad-hoc 签名，首次打开若提示「无法验证开发者」，执行一次即可：
   ```bash
   xattr -cr /Applications/NotchRelay.app
   ```
4. 启动 **NotchRelay**，首次打开会自动弹出 **Connections & Accounts** 引导页完成本机 CLI 检测并开始展示实时额度。

### 2. 使用 Go CLI（macOS / Linux）

```bash
# 编译零依赖 Go CLI
make build-core

# 探测本机已安装的 Agent CLI、登录状态与实时 5h / 7d 额度
./dist/notchrelay providers
./dist/notchrelay providers --refresh --json

# 无需本地日志，直接体验 Demo 模式
./dist/notchrelay ls --demo
./dist/notchrelay usage --demo

# 查看本机真实会话与实时额度
./dist/notchrelay ls --limit 10
./dist/notchrelay usage --window 5h
./dist/notchrelay usage --window 5h --refresh --json

# 生成上下文交接包（默认自动复制到剪贴板）
./dist/notchrelay handoff --from agy --to codex
./dist/notchrelay handoff --from agy --to codex --note "继续排查登录超时问题" --open-terminal
./dist/notchrelay handoff --from claude --to agy --write-file
```

### 3. 本地源码编译与开发（macOS 12+）

```bash
./scripts/dev.sh all   # 完整校验：Go vet + test -race + CLI 冒烟 + Release .app（含 27.3 灵动岛扩展）
./scripts/dev.sh app   # 极速增量编译并拉起 NotchRelay.app
make dmg               # 打包 dist/NotchRelay-v*-macos-arm64.dmg（默认本机架构）
make dmg-intel         # 打包 dist/NotchRelay-v*-macos-x86_64.dmg（Intel macOS 12+）
make dmg-universal     # 打包 dist/NotchRelay-v*-macos-universal.dmg（arm64 + x86_64 通用版）
```

---

## 配置与隐私

NotchRelay 完全在本地运行，支持通过环境变量覆盖默认路径或行为：

| 环境变量 | 说明 |
| --- | --- |
| `NOTCHRELAY_AGY_DIR` | 自定义 Antigravity 会话日志目录（冒号分隔） |
| `NOTCHRELAY_CODEX_DIR` | 自定义 `~/.codex/sessions` 路径 |
| `NOTCHRELAY_CLAUDE_DIR` | 自定义 `~/.claude/projects` 路径 |
| `NOTCHRELAY_CACHE_DIR` | 自定义额度缓存目录（默认 `~/.cache/notchrelay`） |
| `NOTCHRELAY_DISABLE_LIVE=1` | 禁用实时 CLI/RPC 探测，仅读取本地日志 |
| `NOTCHRELAY_CLAUDE_OAUTH_TOKEN` | 可选：提供 Claude Code OAuth Token 以启用实时接口 |
| `NOTCHRELAY_CLAUDE_KEYCHAIN=1` | 可选：显式开启读取 macOS 钥匙串 `"Claude Code-credentials"` |

## 开源协议

[MIT](LICENSE) © 2026 YaooGo
