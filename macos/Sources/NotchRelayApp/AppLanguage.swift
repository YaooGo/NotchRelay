import Foundation
import SwiftUI

/// Lightweight built-in UI languages supported by NotchRelay (zero external dependencies,
/// zero `.lproj` bundle bloat, instant live switching with UserDefaults persistence).
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case es = "es"
    case fr = "fr"
    case de = "de"

    var id: String { rawValue }

    /// Native display name shown in menus so users can always recognize their own language.
    var nativeName: String {
        switch self {
        case .auto: return "Auto (System)"
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        }
    }

    var shortCode: String {
        switch self {
        case .auto: return Self.detectSystem().shortCode
        case .en: return "EN"
        case .zhHans: return "简中"
        case .zhHant: return "繁中"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "ES"
        case .fr: return "FR"
        case .de: return "DE"
        }
    }

    /// Resolves `.auto` to a concrete built-in language using macOS `Locale.preferredLanguages`.
    var resolved: AppLanguage {
        if self != .auto { return self }
        return Self.detectSystem()
    }

    static func detectSystem() -> AppLanguage {
        for pref in Locale.preferredLanguages {
            let lower = pref.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
                return .zhHant
            }
            if lower.hasPrefix("zh") { return .zhHans }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("ko") { return .ko }
            if lower.hasPrefix("es") { return .es }
            if lower.hasPrefix("fr") { return .fr }
            if lower.hasPrefix("de") { return .de }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }
}

@MainActor
final class LanguageManager: ObservableObject {
    static let shared = LanguageManager()

    private static let storageKey = "notchrelay.appLanguage"

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
        }
    }

    var active: AppLanguage { language.resolved }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.storageKey),
           let saved = AppLanguage(rawValue: raw) {
            self.language = saved
        } else {
            self.language = .auto
        }
    }

    func t(_ key: L10nKey) -> String {
        L10nTable.string(for: key, in: active)
    }

    func fmt(_ key: L10nKey, _ args: CVarArg...) -> String {
        let pattern = t(key)
        return String(format: pattern, arguments: args)
    }
}

enum L10nKey {
    // Common
    case done, close, skip, back, cancel, browser, guide, rescan, scanning
    case remainingPct, usedPct, quotaDisplay

    // Onboarding & Connections
    case connectionsTitle
    case stepConnect, stepIsland, stepHandoff
    case welcomeTitle, welcomeSub
    case islandGuideTitle, islandGuideSub
    case handoffGuideTitle, handoffGuideSub
    case connectedCountFmt
    case nextHowItWorks, nextHandoff, startUsing, tryStudio, previewHUD
    case previewHUDPrompt

    case guideTapTitle, guideTapDesc
    case guidePinTitle, guidePinDesc
    case guideLayoutTitle, guideLayoutDesc

    case guideStudioTitle, guideStudioDesc
    case guideDistillTitle, guideDistillDesc
    case guideDeliverTitle, guideDeliverDesc
    case guideLowQuotaTitle, guideLowQuotaDesc

    // Provider status
    case statusChecking, statusNotInstalled, statusLiveQuota, statusNoLiveQuota, statusSignInNeeded
    case btnCopyCmd, btnSignIn, btnSwitch

    // HUD
    case quickHandoff, copy, terminal, studio, copyActive
    case pinToIsland, pinnedIsland
    case loadingSubs, noAgentsTitle, noAgentsSub, connectAgentsBtn
    case lowQuotaBannerFmt, relayBtn

    // Handoff Studio
    case studioTitle, studioSub
    case fromLabel, toLabel, recentSessions, priorityNote, priorityNotePlaceholder
    case distilledPreview, copyPrompt, writeMd, continueInFmt, pasteInAgy
    case noSessionsFound, distillingPreview

    // Menu Bar
    case menuConnections, menuQuickStart, menuLanguage, menuAutoSystem
    case menuShowRemaining, menuSky, menuIslandGauge, menuAutoFollow
    case menuDynamicIslandNative, menuDynamicIslandDrop, menuHorizontal, menuVertical
    case menuShowHideHUD, menuTuckHUD, menuPinIsland, menuResetPos
    case menuRefreshNow, menuToggleDemo
    case menuHandoffStudio, menuCopyActive, menuLaunchTerminal
    case menuScreenshot, menuScreenshotOptions, menuScreenshotHotkey, menuScreenshotHotkeyConflict
    case menuScreenshotChooseShortcut, menuScreenshotQuickSwitch, menuScreenshotCustomShortcut
    case menuScreenshotSound, menuScreenshotPreview, menuScreenshotNoShadow
    case menuQuit

    // Screenshot
    case screenshotButtonHelp, screenshotButtonHelpFmt, screenshotCopiedBadge, screenshotSavedBadge
    case screenshotCopiedToastFmt, screenshotSavedToastFmt
    case screenshotHotkeyUpdatedToastFmt, screenshotHotkeyConflictToastFmt
    case screenshotCopyHelp, screenshotSaveHelp, screenshotPinHelp
    case screenshotCopyAction, screenshotSaveDesktopAction, screenshotSaveAsAction
    case screenshotShortcutTitle, screenshotShortcutSubtitle
    case screenshotStatusActive, screenshotStatusConflict, screenshotStatusDisabled
    case screenshotPressComboPrompt, screenshotClickToRecord
    case screenshotShortcutInvalidHint, screenshotConflictHint
    case screenshotQuickPresets, screenshotResetDefault, screenshotTestNow
}

private enum L10nTable {
    static func string(for key: L10nKey, in lang: AppLanguage) -> String {
        switch lang {
        case .zhHans: return zhHans[key] ?? en[key] ?? ""
        case .zhHant: return zhHant[key] ?? zhHans[key] ?? en[key] ?? ""
        case .ja: return ja[key] ?? en[key] ?? ""
        case .ko: return ko[key] ?? en[key] ?? ""
        case .es: return es[key] ?? en[key] ?? ""
        case .fr: return fr[key] ?? en[key] ?? ""
        case .de: return de[key] ?? en[key] ?? ""
        case .en, .auto: return en[key] ?? ""
        }
    }

    private static let en: [L10nKey: String] = [
        .done: "Done",
        .close: "Close",
        .skip: "Skip",
        .back: "Back",
        .cancel: "Cancel",
        .browser: "Browser",
        .guide: "Guide",
        .rescan: "Re-scan",
        .scanning: "Scanning",
        .remainingPct: "Remaining %",
        .usedPct: "Used %",
        .quotaDisplay: "QUOTA DISPLAY",

        .connectionsTitle: "Connections & Accounts",
        .stepConnect: "Connect",
        .stepIsland: "Dynamic Island",
        .stepHandoff: "Context Handoff",
        .welcomeTitle: "Welcome to NotchRelay",
        .welcomeSub: "Connect local coding agent CLIs to stream real-time 5h & 7d quotas directly in your Dynamic Island. No API keys are stored.",
        .islandGuideTitle: "Dynamic Island & Glass HUD",
        .islandGuideSub: "NotchRelay lives quietly in your Dynamic Island and Menu Bar — always one click away without stealing focus.",
        .handoffGuideTitle: "Seamless Context Handoff",
        .handoffGuideSub: "Out of 5h quota on AGY? Distill your active session + git state and continue in Codex or Claude in seconds.",
        .connectedCountFmt: "%d/3 connected",
        .nextHowItWorks: "Next: How It Works",
        .nextHandoff: "Next: Context Handoff",
        .startUsing: "Start Using NotchRelay",
        .tryStudio: "Try Studio",
        .previewHUD: "Preview HUD",
        .previewHUDPrompt: "Want to see the floating glass HUD right now?",

        .guideTapTitle: "Click Dynamic Island or Menu Bar to Expand",
        .guideTapDesc: "Tap the compact Dynamic Island pill (or the orb icon in your Menu Bar) to open the floating Liquid Glass HUD. Click × at top-right to retract smoothly.",
        .guidePinTitle: "Pin Your Favorite Gauge in the Collapsed Island",
        .guidePinDesc: "When multiple agents are connected, hover any card and tap 📌 (or use Menu Bar → Dynamic Island Gauge) to choose which ring stays visible in the compact bubble.",
        .guideLayoutTitle: "Switch Layouts & Circadian Sky Anytime",
        .guideLayoutDesc: "Jump between Dynamic Island (⌘1), Horizontal Glass Bar (⌘2), and Vertical Dock (⌘3). Glass colors shift naturally with your local sunrise, noon, sunset & night sky.",

        .guideStudioTitle: "1. Open Context Handoff Studio (Studio button or ⌘K)",
        .guideStudioDesc: "Choose source & target agents (e.g. AGY → Codex), pick any recent session from the list, and optionally add a Priority Note for the next agent.",
        .guideDistillTitle: "2. Smart, Zero-Pollution Context Distillation",
        .guideDistillDesc: "NotchRelay extracts your current focus, recent git commits, uncommitted diff & touched files — stripping tool noise and never dirtying your git working tree.",
        .guideDeliverTitle: "3. Continue in Orca / IDE or Launch Terminal Directly",
        .guideDeliverDesc: "Click Copy Prompt to paste straight into Orca or any chat window, or click Continue in Codex / Claude to open Terminal pre-loaded in your exact project directory.",
        .guideLowQuotaTitle: "Automatic Low-Quota Relay Nudge",
        .guideLowQuotaDesc: "When any active agent drops to ≤15% remaining, NotchRelay surfaces a 1-click relay banner to your healthiest connected agent.",

        .statusChecking: "Checking…",
        .statusNotInstalled: "Not installed",
        .statusLiveQuota: "Live Quota",
        .statusNoLiveQuota: "No Live Quota",
        .statusSignInNeeded: "Sign in needed",
        .btnCopyCmd: "Copy Cmd",
        .btnSignIn: "Sign In",
        .btnSwitch: "Switch",

        .quickHandoff: "QUICK HANDOFF",
        .copy: "Copy",
        .terminal: "Terminal",
        .studio: "Studio",
        .copyActive: "Copy Active",
        .pinToIsland: "Pin to Island",
        .pinnedIsland: "Island",
        .loadingSubs: "Loading local subscriptions…",
        .noAgentsTitle: "No connected coding agents yet",
        .noAgentsSub: "Sign in to Antigravity, Codex CLI, or Claude Code to stream live quotas.",
        .connectAgentsBtn: "Connect Agents…",
        .lowQuotaBannerFmt: "%@ low (%d%% left) · %@ has %d%%",
        .relayBtn: "Relay",

        .studioTitle: "Context Handoff Studio",
        .studioSub: "Distill any local session + git state and continue seamlessly in another agent.",
        .fromLabel: "FROM",
        .toLabel: "TO",
        .recentSessions: "RECENT SESSIONS",
        .priorityNote: "PRIORITY NOTE (OPTIONAL)",
        .priorityNotePlaceholder: "e.g. Finish fixing login timeout, don't touch HUD styling…",
        .distilledPreview: "DISTILLED CONTEXT PREVIEW",
        .copyPrompt: "Copy Prompt",
        .writeMd: "Write .md",
        .continueInFmt: "Continue in %@",
        .pasteInAgy: "Copy for AGY",
        .noSessionsFound: "No recent sessions found for this agent.",
        .distillingPreview: "Distilling session & git diff…",

        .menuConnections: "Connections & Accounts…",
        .menuQuickStart: "Quick Start Guide…",
        .menuLanguage: "Language",
        .menuAutoSystem: "Auto (Follow System)",
        .menuShowRemaining: "Show Remaining Quota (%)",
        .menuSky: "Sky Atmosphere",
        .menuIslandGauge: "Dynamic Island Gauge",
        .menuAutoFollow: "Auto (Follow Active)",
        .menuDynamicIslandNative: "Dynamic Island (Native macOS)",
        .menuDynamicIslandDrop: "Dynamic Island (Water Drop)",
        .menuHorizontal: "Horizontal Glass Bar",
        .menuVertical: "Vertical Glass Dock",
        .menuShowHideHUD: "Show / Hide HUD",
        .menuTuckHUD: "Tuck HUD into Menu Bar",
        .menuPinIsland: "Pin / Unpin Dynamic Island",
        .menuResetPos: "Reset Position",
        .menuRefreshNow: "Refresh Usage Now",
        .menuToggleDemo: "Toggle Demo Mode",
        .menuHandoffStudio: "Context Handoff Studio…",
        .menuCopyActive: "Copy Active Handoff",
        .menuLaunchTerminal: "Launch Handoff in Terminal",
        .menuScreenshot: "Screenshot to Clipboard",
        .menuScreenshotOptions: "Screenshot Options",
        .menuScreenshotHotkey: "Enable Global Hotkey",
        .menuScreenshotHotkeyConflict: "Enable Global Hotkey (Conflict)",
        .menuScreenshotChooseShortcut: "Shortcut Settings…",
        .menuScreenshotQuickSwitch: "Quick Switch Shortcut",
        .menuScreenshotCustomShortcut: "Custom Shortcut…",
        .menuScreenshotSound: "Play Shutter Sound",
        .menuScreenshotPreview: "Show Floating Preview",
        .menuScreenshotNoShadow: "Window Capture Without Shadow",
        .menuQuit: "Quit NotchRelay",

        .screenshotButtonHelp: "Screenshot to Clipboard · ⌥Click for Shortcut Settings",
        .screenshotButtonHelpFmt: "Screenshot to Clipboard (%@) · ⌥Click for Shortcut Settings",
        .screenshotCopiedBadge: "Copied",
        .screenshotSavedBadge: "Saved",
        .screenshotCopiedToastFmt: "Screenshot copied (%@)",
        .screenshotSavedToastFmt: "Saved %@",
        .screenshotHotkeyUpdatedToastFmt: "Screenshot shortcut set to %@",
        .screenshotHotkeyConflictToastFmt: "%@ is already used by another app — pick another shortcut",
        .screenshotCopyHelp: "Copy to Clipboard",
        .screenshotSaveHelp: "Save to Desktop · ⌥Click Save As…",
        .screenshotPinHelp: "Pin Screenshot on Screen",
        .screenshotCopyAction: "Copy Image",
        .screenshotSaveDesktopAction: "Save to Desktop",
        .screenshotSaveAsAction: "Save As…",
        .screenshotShortcutTitle: "Screenshot Shortcut",
        .screenshotShortcutSubtitle: "Capture area or window and copy straight to clipboard",
        .screenshotStatusActive: "Active",
        .screenshotStatusConflict: "Conflict",
        .screenshotStatusDisabled: "Off",
        .screenshotPressComboPrompt: "Press shortcut… (Esc to cancel)",
        .screenshotClickToRecord: "Click to record",
        .screenshotShortcutInvalidHint: "Include ⌘, ⌥, or ⌃ (or use F1–F12)",
        .screenshotConflictHint: "This shortcut is occupied by another app. Choose another preset or record a custom combo.",
        .screenshotQuickPresets: "QUICK PRESETS",
        .screenshotResetDefault: "Reset ⌥A",
        .screenshotTestNow: "Capture Now"
    ]

    private static let zhHans: [L10nKey: String] = [
        .done: "完成",
        .close: "关闭",
        .skip: "跳过",
        .back: "上一步",
        .cancel: "取消",
        .browser: "浏览器",
        .guide: "使用引导",
        .rescan: "重新检测",
        .scanning: "检测中",
        .remainingPct: "剩余 %",
        .usedPct: "已用 %",
        .quotaDisplay: "额度展示方式",

        .connectionsTitle: "连接与账号管理",
        .stepConnect: "连接订阅",
        .stepIsland: "灵动岛玩法",
        .stepHandoff: "上下文迁移",
        .welcomeTitle: "欢迎使用 NotchRelay",
        .welcomeSub: "直连本机 AI 编程工具 CLI，在灵动岛实时监控 5h 与周额度，全程本地读取、不保存任何 API Key。",
        .islandGuideTitle: "灵动岛与毛玻璃悬浮面板",
        .islandGuideSub: "NotchRelay 静静驻留在灵动岛与菜单栏，一点即开、不抢焦点，随时掌握额度余额。",
        .handoffGuideTitle: "跨 Agent 无缝上下文迁移",
        .handoffGuideSub: "AGY 的 5h 额度见底了？一键蒸馏当前会话与 Git 变更，几秒内交给 Codex 或 Claude 继续干。",
        .connectedCountFmt: "已连接 %d/3",
        .nextHowItWorks: "下一步：认识界面",
        .nextHandoff: "下一步：上下文迁移",
        .startUsing: "开始使用 NotchRelay",
        .tryStudio: "体验迁移工作台",
        .previewHUD: "预览悬浮面板",
        .previewHUDPrompt: "想现在直接看看毛玻璃悬浮面板效果吗？",

        .guideTapTitle: "点击灵动岛或菜单栏图标展开",
        .guideTapDesc: "点顶部灵动岛胶囊（或菜单栏图标）即可展开液态毛玻璃面板；点面板右上角 × 顺滑收回到灵动岛。",
        .guidePinTitle: "自定义灵动岛缩放态展示的订阅（📌）",
        .guidePinDesc: "同时配置多个订阅时，悬停任意卡片点击 📌（或在菜单栏「灵动岛缩放态展示」中选择），即可固定圆球里显示的订阅。",
        .guideLayoutTitle: "随时切换横/竖布局与 24h 天光氛围",
        .guideLayoutDesc: "支持灵动岛 (⌘1)、横屏毛玻璃条 (⌘2)、竖屏侧边 Dock (⌘3) 三种形态，背景光影随当地时间日出日落自然过渡。",

        .guideStudioTitle: "1. 打开上下文迁移工作台（点 Studio 或 ⌘K）",
        .guideStudioDesc: "选择源与目标 Agent（如 AGY → Codex），从列表挑任意历史会话，还可选填一句「优先交接说明」。",
        .guideDistillTitle: "2. 智能零噪声蒸馏，绝不污染 Git",
        .guideDistillDesc: "自动提炼当前聚焦任务、最近 Git 提交、未提交 diff 与改动文件，过滤工具噪声，临时文件写入缓存目录，不弄脏仓库。",
        .guideDeliverTitle: "3. 粘贴进 Orca / IDE，或一键终端直启",
        .guideDeliverDesc: "点「复制上下文」可直接粘贴进 Orca / 聊天框继续；点「在 Codex / Claude 中继续」则自动切到项目目录并带上下文启动。",
        .guideLowQuotaTitle: "低额度自动接力提醒",
        .guideLowQuotaDesc: "当任一活跃订阅的 5h 剩余额度 ≤15% 时，面板底部会自动弹出 1 键接力条，引导迁移到余额最充足的 Agent。",

        .statusChecking: "检测中…",
        .statusNotInstalled: "未安装",
        .statusLiveQuota: "实时额度",
        .statusNoLiveQuota: "无实时额度",
        .statusSignInNeeded: "需要登录",
        .btnCopyCmd: "复制命令",
        .btnSignIn: "去登录",
        .btnSwitch: "切换账号",

        .quickHandoff: "快捷上下文迁移",
        .copy: "复制",
        .terminal: "终端",
        .studio: "工作台",
        .copyActive: "复制当前会话",
        .pinToIsland: "固定到灵动岛",
        .pinnedIsland: "已固定",
        .loadingSubs: "正在读取本地订阅…",
        .noAgentsTitle: "尚未连接任何 AI 编程工具",
        .noAgentsSub: "登录 Antigravity、Codex CLI 或 Claude Code 即可实时展示额度。",
        .connectAgentsBtn: "连接账号…",
        .lowQuotaBannerFmt: "%@ 额度告急（剩 %d%%）· %@ 剩余 %d%%",
        .relayBtn: "一键接力",

        .studioTitle: "上下文迁移工作台",
        .studioSub: "选择任意本地会话，自动提炼焦点任务与 Git 状态，无缝交给另一个 Agent 继续。",
        .fromLabel: "来源",
        .toLabel: "目标",
        .recentSessions: "最近会话",
        .priorityNote: "优先交接说明（可选）",
        .priorityNotePlaceholder: "例如：继续排查登录超时问题，先别改 UI 样式…",
        .distilledPreview: "蒸馏上下文实时预览",
        .copyPrompt: "复制上下文",
        .writeMd: "写入 .md",
        .continueInFmt: "在 %@ 中继续",
        .pasteInAgy: "复制给 AGY",
        .noSessionsFound: "暂未找到该工具的本地会话。",
        .distillingPreview: "正在蒸馏会话与 Git 变更…",

        .menuConnections: "连接与账号管理…",
        .menuQuickStart: "新手使用引导…",
        .menuLanguage: "语言 / Language",
        .menuAutoSystem: "自动（跟随系统）",
        .menuShowRemaining: "显示剩余额度 (%)",
        .menuSky: "昼夜天光氛围",
        .menuIslandGauge: "灵动岛缩放态展示",
        .menuAutoFollow: "自动（跟随活跃会话）",
        .menuDynamicIslandNative: "灵动岛模式（macOS 原生）",
        .menuDynamicIslandDrop: "灵动岛模式（水滴）",
        .menuHorizontal: "横屏毛玻璃悬浮条",
        .menuVertical: "竖屏毛玻璃侧边栏",
        .menuShowHideHUD: "显示 / 隐藏悬浮面板",
        .menuTuckHUD: "收纳到菜单栏",
        .menuPinIsland: "固定 / 取消固定灵动岛",
        .menuResetPos: "重置窗口位置",
        .menuRefreshNow: "立即刷新额度",
        .menuToggleDemo: "切换演示模式",
        .menuHandoffStudio: "上下文迁移工作台…",
        .menuCopyActive: "复制当前活跃会话上下文",
        .menuLaunchTerminal: "默认在终端拉起迁移",
        .menuScreenshot: "截屏并复制",
        .menuScreenshotOptions: "截屏选项",
        .menuScreenshotHotkey: "启用全局快捷键",
        .menuScreenshotHotkeyConflict: "启用全局快捷键（已被占用）",
        .menuScreenshotChooseShortcut: "截屏快捷键设置…",
        .menuScreenshotQuickSwitch: "快速切换快捷键",
        .menuScreenshotCustomShortcut: "自定义按键组合…",
        .menuScreenshotSound: "截屏提示音",
        .menuScreenshotPreview: "截屏后显示悬浮预览",
        .menuScreenshotNoShadow: "窗口截屏去除阴影",
        .menuQuit: "退出 NotchRelay",

        .screenshotButtonHelp: "截屏并复制 · ⌥点击设置快捷键",
        .screenshotButtonHelpFmt: "截屏并复制 (%@) · ⌥点击设置快捷键",
        .screenshotCopiedBadge: "已复制",
        .screenshotSavedBadge: "已保存",
        .screenshotCopiedToastFmt: "已复制截图 (%@)",
        .screenshotSavedToastFmt: "已保存 %@",
        .screenshotHotkeyUpdatedToastFmt: "截屏快捷键已设为 %@",
        .screenshotHotkeyConflictToastFmt: "%@ 已被其他应用占用，请切换其他快捷键",
        .screenshotCopyHelp: "重新复制图片",
        .screenshotSaveHelp: "保存到桌面 · ⌥点击另存为…",
        .screenshotPinHelp: "贴图置顶到屏幕",
        .screenshotCopyAction: "复制图片",
        .screenshotSaveDesktopAction: "保存到桌面",
        .screenshotSaveAsAction: "另存为…",
        .screenshotShortcutTitle: "截屏快捷键设置",
        .screenshotShortcutSubtitle: "随时按快捷键框选或选窗截屏，自动复制到剪贴板",
        .screenshotStatusActive: "已生效",
        .screenshotStatusConflict: "冲突",
        .screenshotStatusDisabled: "已关闭",
        .screenshotPressComboPrompt: "请按下新的按键组合… (Esc 取消)",
        .screenshotClickToRecord: "点击自定义录制",
        .screenshotShortcutInvalidHint: "请至少包含 ⌘ / ⌥ / ⌃ 修饰键（或使用 F1–F12）",
        .screenshotConflictHint: "该快捷键已被其他应用占用，请点选下方预设或自定义其他组合。",
        .screenshotQuickPresets: "常用快捷键预设",
        .screenshotResetDefault: "恢复默认 ⌥A",
        .screenshotTestNow: "立即截屏"
    ]

    private static let zhHant: [L10nKey: String] = [
        .done: "完成",
        .close: "關閉",
        .skip: "略過",
        .back: "上一步",
        .cancel: "取消",
        .browser: "瀏覽器",
        .guide: "使用導覽",
        .rescan: "重新偵測",
        .scanning: "偵測中",
        .remainingPct: "剩餘 %",
        .usedPct: "已用 %",
        .quotaDisplay: "額度顯示方式",

        .connectionsTitle: "連線與帳號管理",
        .stepConnect: "連線訂閱",
        .stepIsland: "動態島玩法",
        .stepHandoff: "上下文遷移",
        .welcomeTitle: "歡迎使用 NotchRelay",
        .welcomeSub: "直連本機 AI 程式工具 CLI，在動態島即時監控 5h 與週額度，全程本機讀取、不儲存 API Key。",
        .islandGuideTitle: "動態島與毛玻璃懸浮面板",
        .islandGuideSub: "NotchRelay 靜靜駐留在動態島與選單列，一點即開、不搶焦點。",
        .handoffGuideTitle: "跨 Agent 無縫上下文遷移",
        .handoffGuideSub: "AGY 的 5h 額度見底了？一鍵蒸餾目前對話與 Git 變更，幾秒內交給 Codex 或 Claude 接續。",
        .connectedCountFmt: "已連線 %d/3",
        .nextHowItWorks: "下一步：認識介面",
        .nextHandoff: "下一步：上下文遷移",
        .startUsing: "開始使用 NotchRelay",
        .tryStudio: "體驗遷移工作台",
        .previewHUD: "預覽懸浮面板",
        .previewHUDPrompt: "想現在直接看看毛玻璃懸浮面板嗎？",

        .guideTapTitle: "點擊動態島或選單列圖示展開",
        .guideTapDesc: "點頂部動態島膠囊（或選單列圖示）即可展開液態毛玻璃面板；點右上角 × 順滑收回動態島。",
        .guidePinTitle: "自訂動態島縮放態顯示的訂閱（📌）",
        .guidePinDesc: "設定多個訂閱時，游標移至卡片並點 📌（或於選單列「動態島縮放態顯示」選擇），即可固定圓球顯示的訂閱。",
        .guideLayoutTitle: "隨時切換橫/直佈局與 24h 天光氛圍",
        .guideLayoutDesc: "支援動態島 (⌘1)、橫向毛玻璃條 (⌘2)、直向側邊 Dock (⌘3)，背景光影隨當地時間自然過渡。",

        .guideStudioTitle: "1. 開啟上下文遷移工作台（點 Studio 或 ⌘K）",
        .guideStudioDesc: "選擇來源與目標 Agent（如 AGY → Codex），挑選任意歷史對話，並可選填優先交接備註。",
        .guideDistillTitle: "2. 智慧零雜訊蒸餾，絕不污染 Git",
        .guideDistillDesc: "自動提煉焦點任務、最近 Git 提交、未提交 diff 與變更檔案，暫存檔寫入快取目錄。",
        .guideDeliverTitle: "3. 貼上至 Orca / IDE，或一鍵終端機直啟",
        .guideDeliverDesc: "點「複製上下文」可直接貼上至 Orca；點「在 Codex / Claude 中繼續」將自動切換至專案目錄啟動。",
        .guideLowQuotaTitle: "低額度自動接力提醒",
        .guideLowQuotaDesc: "任一訂閱 5h 剩餘額度 ≤15% 時，面板底部會自動顯示一鍵接力橫幅。",

        .statusChecking: "偵測中…",
        .statusNotInstalled: "未安裝",
        .statusLiveQuota: "即時額度",
        .statusNoLiveQuota: "無即時額度",
        .statusSignInNeeded: "需要登入",
        .btnCopyCmd: "複製指令",
        .btnSignIn: "去登入",
        .btnSwitch: "切換帳號",

        .quickHandoff: "快捷上下文遷移",
        .copy: "複製",
        .terminal: "終端機",
        .studio: "工作台",
        .copyActive: "複製目前對話",
        .pinToIsland: "釘選至動態島",
        .pinnedIsland: "已釘選",
        .loadingSubs: "正在讀取本機訂閱…",
        .noAgentsTitle: "尚未連線任何 AI 程式工具",
        .noAgentsSub: "登入 Antigravity、Codex CLI 或 Claude Code 即可即時顯示額度。",
        .connectAgentsBtn: "連線帳號…",
        .lowQuotaBannerFmt: "%@ 額度偏低（剩 %d%%）· %@ 剩餘 %d%%",
        .relayBtn: "一鍵接力",

        .studioTitle: "上下文遷移工作台",
        .studioSub: "挑選任意本機對話，自動提煉焦點任務與 Git 狀態，無縫交給另一個 Agent。",
        .fromLabel: "來源",
        .toLabel: "目標",
        .recentSessions: "最近對話",
        .priorityNote: "優先交接備註（可選）",
        .priorityNotePlaceholder: "例如：繼續排查登入逾時問題，先別動 UI 樣式…",
        .distilledPreview: "蒸餾上下文即時預覽",
        .copyPrompt: "複製上下文",
        .writeMd: "寫入 .md",
        .continueInFmt: "在 %@ 中繼續",
        .pasteInAgy: "複製給 AGY",
        .noSessionsFound: "找不到該工具的本機對話。",
        .distillingPreview: "正在蒸餾對話與 Git 變更…",

        .menuConnections: "連線與帳號管理…",
        .menuQuickStart: "新手使用導覽…",
        .menuLanguage: "語言 / Language",
        .menuAutoSystem: "自動（跟隨系統）",
        .menuShowRemaining: "顯示剩餘額度 (%)",
        .menuSky: "晝夜天光氛圍",
        .menuIslandGauge: "動態島縮放態顯示",
        .menuAutoFollow: "自動（跟隨活躍對話）",
        .menuDynamicIslandNative: "動態島模式（macOS 原生）",
        .menuDynamicIslandDrop: "動態島模式（水滴）",
        .menuHorizontal: "橫向毛玻璃懸浮條",
        .menuVertical: "直向毛玻璃側邊欄",
        .menuShowHideHUD: "顯示 / 隱藏懸浮面板",
        .menuTuckHUD: "收納到選單列",
        .menuPinIsland: "釘選 / 取消釘選動態島",
        .menuResetPos: "重設視窗位置",
        .menuRefreshNow: "立即重新整理額度",
        .menuToggleDemo: "切換展示模式",
        .menuHandoffStudio: "上下文遷移工作台…",
        .menuCopyActive: "複製目前活躍對話上下文",
        .menuLaunchTerminal: "預設在終端機啟動遷移",
        .menuScreenshot: "截圖並複製",
        .menuScreenshotOptions: "截圖選項",
        .menuScreenshotHotkey: "啟用全域快速鍵",
        .menuScreenshotHotkeyConflict: "啟用全域快速鍵（衝突）",
        .menuScreenshotChooseShortcut: "截圖快速鍵設定…",
        .menuScreenshotQuickSwitch: "快速切換快速鍵",
        .menuScreenshotCustomShortcut: "自訂按鍵組合…",
        .menuScreenshotSound: "截圖音效",
        .menuScreenshotPreview: "截圖後顯示懸浮預覽",
        .menuScreenshotNoShadow: "視窗截圖去除陰影",
        .menuQuit: "結束 NotchRelay",

        .screenshotButtonHelp: "截圖並複製 · ⌥點擊設定快速鍵",
        .screenshotButtonHelpFmt: "截圖並複製 (%@) · ⌥點擊設定快速鍵",
        .screenshotCopiedBadge: "已複製",
        .screenshotSavedBadge: "已儲存",
        .screenshotCopiedToastFmt: "已複製截圖 (%@)",
        .screenshotSavedToastFmt: "已儲存 %@",
        .screenshotHotkeyUpdatedToastFmt: "截圖快速鍵已設為 %@",
        .screenshotHotkeyConflictToastFmt: "%@ 已被其他應用佔用，請選擇其他快速鍵",
        .screenshotCopyHelp: "重新複製圖片",
        .screenshotSaveHelp: "儲存到桌面 · ⌥點擊另存新檔…",
        .screenshotPinHelp: "釘選截圖到螢幕",
        .screenshotCopyAction: "複製圖片",
        .screenshotSaveDesktopAction: "儲存到桌面",
        .screenshotSaveAsAction: "另存新檔…",
        .screenshotShortcutTitle: "截圖快速鍵設定",
        .screenshotShortcutSubtitle: "隨時按快速鍵框選截圖並自動複製到剪貼簿",
        .screenshotStatusActive: "已啟用",
        .screenshotStatusConflict: "衝突",
        .screenshotStatusDisabled: "已關閉",
        .screenshotPressComboPrompt: "請按下新的按鍵組合… (Esc 取消)",
        .screenshotClickToRecord: "點擊自訂錄製",
        .screenshotShortcutInvalidHint: "請至少包含 ⌘ / ⌥ / ⌃（或使用 F1–F12）",
        .screenshotConflictHint: "此快速鍵已被其他應用佔用，請選擇下方預設或自訂其他組合。",
        .screenshotQuickPresets: "常用快速鍵預設",
        .screenshotResetDefault: "恢復預設 ⌥A",
        .screenshotTestNow: "立即截圖"
    ]

    private static let ja: [L10nKey: String] = [
        .done: "完了",
        .close: "閉じる",
        .skip: "スキップ",
        .back: "戻る",
        .cancel: "キャンセル",
        .browser: "ブラウザ",
        .guide: "ガイド",
        .rescan: "再スキャン",
        .scanning: "検出中",
        .remainingPct: "残り %",
        .usedPct: "使用済 %",
        .quotaDisplay: "クォータ表示",

        .connectionsTitle: "接続とアカウント",
        .stepConnect: "接続",
        .stepIsland: "ダイナミックアイランド",
        .stepHandoff: "引き継ぎ",
        .welcomeTitle: "NotchRelay へようこそ",
        .welcomeSub: "ローカルの AI コーディング CLI に接続し、5時間・週間クォータをダイナミックアイランドに表示します。API キーは保存しません。",
        .islandGuideTitle: "ダイナミックアイランド & グラス HUD",
        .islandGuideSub: "フォーカスを奪わず、ダイナミックアイランドとメニューバーからワンクリックで残量を確認できます。",
        .handoffGuideTitle: "シームレスなコンテキスト引き継ぎ",
        .handoffGuideSub: "AGY の 5時間枠が切れたら、会話と Git 差分を要約して Codex や Claude へ数秒で引き継げます。",
        .connectedCountFmt: "%d/3 接続済み",
        .nextHowItWorks: "次へ：使い方",
        .nextHandoff: "次へ：引き継ぎ",
        .startUsing: "NotchRelay を使い始める",
        .tryStudio: "Studio を開く",
        .previewHUD: "HUD をプレビュー",
        .previewHUDPrompt: "フローティング HUD を今すぐ確認しますか？",

        .guideTapTitle: "アイランドまたはメニューバーをクリックして展開",
        .guideTapDesc: "ダイナミックアイランド（またはメニューバーアイコン）をクリックで展開、右上の × でスムーズに収納します。",
        .guidePinTitle: "縮小時に表示するエージェントをピン留め（📌）",
        .guidePinDesc: "カードにホバーして 📌 を押すか、メニューバーの「アイランド表示エージェント」から固定できます。",
        .guideLayoutTitle: "レイアウトと 24 時間スカイテーマを切替",
        .guideLayoutDesc: "アイランド (⌘1)・横バー (⌘2)・縦ドック (⌘3) を自由に切替。時間帯に合わせて空の色が変化します。",

        .guideStudioTitle: "1. Context Handoff Studio を開く（Studio または ⌘K）",
        .guideStudioDesc: "元と先のエージェント（AGY → Codex 等）を選び、セッションと任意の引き継ぎメモを入力します。",
        .guideDistillTitle: "2. ノイズ除去 & Git を汚さない蒸留",
        .guideDistillDesc: "現在の焦点・直近コミット・未コミット差分・変更ファイルを抽出。一時ファイルはキャッシュに保存され Git を汚しません。",
        .guideDeliverTitle: "3. Orca / IDE に貼り付け、またはターミナル直起動",
        .guideDeliverDesc: "「プロンプトをコピー」で Orca 等に貼り付け、または「Codex / Claude で続行」でプロジェクト直下に起動します。",
        .guideLowQuotaTitle: "残量低下の自動リレー通知",
        .guideLowQuotaDesc: "いずれかの 5時間残量が 15% 以下になると、余裕のあるエージェントへの 1 クリック引き継ぎバナーを表示します。",

        .statusChecking: "確認中…",
        .statusNotInstalled: "未インストール",
        .statusLiveQuota: "ライブ残量",
        .statusNoLiveQuota: "残量なし",
        .statusSignInNeeded: "サインイン必要",
        .btnCopyCmd: "コマンドコピー",
        .btnSignIn: "サインイン",
        .btnSwitch: "切替",

        .quickHandoff: "クイック引き継ぎ",
        .copy: "コピー",
        .terminal: "ターミナル",
        .studio: "Studio",
        .copyActive: "アクティブをコピー",
        .pinToIsland: "アイランドに固定",
        .pinnedIsland: "固定中",
        .loadingSubs: "ローカルサブスクリプション読込中…",
        .noAgentsTitle: "接続済みのエージェントがありません",
        .noAgentsSub: "Antigravity、Codex CLI、または Claude Code にサインインしてください。",
        .connectAgentsBtn: "エージェントを接続…",
        .lowQuotaBannerFmt: "%@ 残りわずか（%d%%）· %@ 残り %d%%",
        .relayBtn: "引き継ぐ",

        .studioTitle: "コンテキスト引き継ぎ Studio",
        .studioSub: "ローカルセッションと Git 状態を要約し、別のエージェントでそのまま続行します。",
        .fromLabel: "引き継ぎ元",
        .toLabel: "引き継ぎ先",
        .recentSessions: "最近のセッション",
        .priorityNote: "優先メモ（任意）",
        .priorityNotePlaceholder: "例：ログインタイムアウト修正のみ続行、UI は触らない…",
        .distilledPreview: "要約コンテキスト プレビュー",
        .copyPrompt: "プロンプトをコピー",
        .writeMd: ".md を書き出す",
        .continueInFmt: "%@ で続行",
        .pasteInAgy: "AGY 用にコピー",
        .noSessionsFound: "このエージェントのセッションが見つかりません。",
        .distillingPreview: "セッションと Git 差分を要約中…",

        .menuConnections: "接続とアカウント…",
        .menuQuickStart: "クイックスタートガイド…",
        .menuLanguage: "言語 / Language",
        .menuAutoSystem: "自動（システムに合わせる）",
        .menuShowRemaining: "残りクォータ (%) を表示",
        .menuSky: "スカイテーマ",
        .menuIslandGauge: "アイランド表示エージェント",
        .menuAutoFollow: "自動（アクティブ追従）",
        .menuDynamicIslandNative: "ダイナミックアイランド（ネイティブ）",
        .menuDynamicIslandDrop: "ダイナミックアイランド（水滴）",
        .menuHorizontal: "横型グラスバー",
        .menuVertical: "縦型グラスドック",
        .menuShowHideHUD: "HUD の表示 / 非表示",
        .menuTuckHUD: "メニューバーに収納",
        .menuPinIsland: "アイランドの固定切替",
        .menuResetPos: "位置をリセット",
        .menuRefreshNow: "今すぐ更新",
        .menuToggleDemo: "デモモード切替",
        .menuHandoffStudio: "コンテキスト引き継ぎ Studio…",
        .menuCopyActive: "アクティブセッションをコピー",
        .menuLaunchTerminal: "ターミナルで引き継ぎを起動",
        .menuScreenshot: "スクリーンショットをコピー",
        .menuScreenshotOptions: "スクリーンショット設定",
        .menuScreenshotHotkey: "グローバルショートカットを有効化",
        .menuScreenshotHotkeyConflict: "グローバルショートカット（競合）",
        .menuScreenshotChooseShortcut: "ショートカット設定…",
        .menuScreenshotQuickSwitch: "ショートカットを切替",
        .menuScreenshotCustomShortcut: "カスタムショートカット…",
        .menuScreenshotSound: "シャッター音を鳴らす",
        .menuScreenshotPreview: "フローティングプレビューを表示",
        .menuScreenshotNoShadow: "ウィンドウの影を含めない",
        .menuQuit: "NotchRelay を終了",

        .screenshotButtonHelp: "スクリーンショットをコピー · ⌥クリックで設定",
        .screenshotButtonHelpFmt: "スクリーンショットをコピー (%@) · ⌥クリックで設定",
        .screenshotCopiedBadge: "コピー済み",
        .screenshotSavedBadge: "保存済み",
        .screenshotCopiedToastFmt: "スクリーンショットをコピー (%@)",
        .screenshotSavedToastFmt: "%@ を保存しました",
        .screenshotHotkeyUpdatedToastFmt: "ショートカットを %@ に設定しました",
        .screenshotHotkeyConflictToastFmt: "%@ は他のアプリで使用中です",
        .screenshotCopyHelp: "クリップボードにコピー",
        .screenshotSaveHelp: "デスクトップに保存 · ⌥クリックで別名保存…",
        .screenshotPinHelp: "画面にピン留め",
        .screenshotCopyAction: "画像をコピー",
        .screenshotSaveDesktopAction: "デスクトップに保存",
        .screenshotSaveAsAction: "別名で保存…",
        .screenshotShortcutTitle: "スクリーンショット ショートカット",
        .screenshotShortcutSubtitle: "範囲・ウィンドウを撮影して即クリップボードへコピー",
        .screenshotStatusActive: "有効",
        .screenshotStatusConflict: "競合",
        .screenshotStatusDisabled: "オフ",
        .screenshotPressComboPrompt: "キーを押してください… (Esc で取消)",
        .screenshotClickToRecord: "クリックして録音",
        .screenshotShortcutInvalidHint: "⌘ / ⌥ / ⌃ を含めるか F1–F12 を使用してください",
        .screenshotConflictHint: "他のアプリと競合しています。別のプリセットまたはカスタムキーを選んでください。",
        .screenshotQuickPresets: "プリセット",
        .screenshotResetDefault: "⌥A にリセット",
        .screenshotTestNow: "今すぐ撮影"
    ]

    private static let ko: [L10nKey: String] = [
        .done: "완료",
        .close: "닫기",
        .skip: "건너뛰기",
        .back: "이전",
        .cancel: "취소",
        .browser: "브라우저",
        .guide: "가이드",
        .rescan: "다시 스캔",
        .scanning: "검색 중",
        .remainingPct: "잔여 %",
        .usedPct: "사용 %",
        .quotaDisplay: "할당량 표시",

        .connectionsTitle: "연결 및 계정",
        .stepConnect: "연결",
        .stepIsland: "다이나믹 아일랜드",
        .stepHandoff: "컨텍스트 이관",
        .welcomeTitle: "NotchRelay에 오신 것을 환영합니다",
        .welcomeSub: "로컬 코딩 에이전트 CLI를 연결해 5시간·주간 잔여량을 다이나믹 아일랜드에 실시간 표시합니다. API 키는 저장하지 않습니다.",
        .islandGuideTitle: "다이나믹 아일랜드 & 글래스 HUD",
        .islandGuideSub: "포커스를 빼앗지 않고 다이나믹 아일랜드와 메뉴 막대에서 클릭 한 번으로 확인하세요.",
        .handoffGuideTitle: "끊김 없는 컨텍스트 이관",
        .handoffGuideSub: "AGY 5시간 할당량이 소진되었나요? 현재 세션과 Git 변경사항을 요약해 Codex나 Claude로 바로 이어가세요.",
        .connectedCountFmt: "%d/3 연결됨",
        .nextHowItWorks: "다음: 사용 방법",
        .nextHandoff: "다음: 컨텍스트 이관",
        .startUsing: "NotchRelay 시작하기",
        .tryStudio: "Studio 열기",
        .previewHUD: "HUD 미리보기",
        .previewHUDPrompt: "플로팅 글래스 HUD를 지금 바로 보시겠습니까?",

        .guideTapTitle: "아일랜드 또는 메뉴 막대 클릭으로 열기",
        .guideTapDesc: "상단 다이나믹 아일랜드(또는 메뉴 막대 아이콘)를 눌러 HUD를 열고, 오른쪽 위 × 로 부드럽게 접습니다.",
        .guidePinTitle: "축소 상태에 표시할 에이전트 고정 (📌)",
        .guidePinDesc: "카드 위에 마우스를 올려 📌 을 누르거나 메뉴 막대 → 아일랜드 표시 항목에서 원하는 구독을 고정하세요.",
        .guideLayoutTitle: "레이아웃 & 24시간 하늘 테마 전환",
        .guideLayoutDesc: "다이나믹 아일랜드 (⌘1), 가로 바 (⌘2), 세로 독 (⌘3)을 자유롭게 전환하고 시간대별 하늘 색감을 즐기세요.",

        .guideStudioTitle: "1. 컨텍스트 이관 Studio 열기 (Studio 또는 ⌘K)",
        .guideStudioDesc: "출발·대상 에이전트(예: AGY → Codex)와 최근 세션을 고르고, 필요한 우선 메모를 추가하세요.",
        .guideDistillTitle: "2. 노이즈 없는 요약 & 깨끗한 Git 유지",
        .guideDistillDesc: "핵심 작업, 최근 커밋, 미커밋 diff와 수정 파일을 자동 추출하며 저장소의 git status를 오염시키지 않습니다.",
        .guideDeliverTitle: "3. Orca / IDE에 붙여넣기 또는 터미널 즉시 실행",
        .guideDeliverDesc: "프롬프트 복사로 Orca 등에 바로 붙여넣거나, Codex / Claude에서 계속하기로 프로젝트 폴더에서 즉시 시작하세요.",
        .guideLowQuotaTitle: "저잔량 자동 릴레이 알림",
        .guideLowQuotaDesc: "5시간 잔여량이 15% 이하로 떨어지면 여유 있는 에이전트로 1클릭 이관 배너가 자동 표시됩니다.",

        .statusChecking: "확인 중…",
        .statusNotInstalled: "미설치",
        .statusLiveQuota: "실시간 잔량",
        .statusNoLiveQuota: "잔량 없음",
        .statusSignInNeeded: "로그인 필요",
        .btnCopyCmd: "명령 복사",
        .btnSignIn: "로그인",
        .btnSwitch: "전환",

        .quickHandoff: "빠른 컨텍스트 이관",
        .copy: "복사",
        .terminal: "터미널",
        .studio: "Studio",
        .copyActive: "현재 세션 복사",
        .pinToIsland: "아일랜드 고정",
        .pinnedIsland: "고정됨",
        .loadingSubs: "로컬 구독 불러오는 중…",
        .noAgentsTitle: "연결된 코딩 에이전트가 없습니다",
        .noAgentsSub: "Antigravity, Codex CLI 또는 Claude Code에 로그인해 실시간 할당량을 확인하세요.",
        .connectAgentsBtn: "에이전트 연결…",
        .lowQuotaBannerFmt: "%@ 잔량 부족 (%d%%) · %@ %d%% 남음",
        .relayBtn: "이관",

        .studioTitle: "컨텍스트 이관 Studio",
        .studioSub: "로컬 세션과 Git 상태를 요약해 다른 에이전트에서 매끄럽게 이어가세요.",
        .fromLabel: "출발",
        .toLabel: "대상",
        .recentSessions: "최근 세션",
        .priorityNote: "우선 메모 (선택)",
        .priorityNotePlaceholder: "예: 로그인 타임아웃만 수정하고 UI는 건드리지 마세요…",
        .distilledPreview: "요약 컨텍스트 미리보기",
        .copyPrompt: "프롬프트 복사",
        .writeMd: ".md 저장",
        .continueInFmt: "%@에서 계속",
        .pasteInAgy: "AGY용 복사",
        .noSessionsFound: "이 에이전트의 최근 세션이 없습니다.",
        .distillingPreview: "세션 및 Git 변경사항 요약 중…",

        .menuConnections: "연결 및 계정…",
        .menuQuickStart: "빠른 시작 가이드…",
        .menuLanguage: "언어 / Language",
        .menuAutoSystem: "자동 (시스템 언어)",
        .menuShowRemaining: "잔여 할당량 (%) 표시",
        .menuSky: "하늘 분위기",
        .menuIslandGauge: "아일랜드 표시 게이지",
        .menuAutoFollow: "자동 (활성 세션 추적)",
        .menuDynamicIslandNative: "다이나믹 아일랜드 (macOS 네이티브)",
        .menuDynamicIslandDrop: "다이나믹 아일랜드 (물방울)",
        .menuHorizontal: "가로 글래스 바",
        .menuVertical: "세로 글래스 독",
        .menuShowHideHUD: "HUD 표시 / 숨기기",
        .menuTuckHUD: "메뉴 막대로 접기",
        .menuPinIsland: "아일랜드 고정 전환",
        .menuResetPos: "위치 초기화",
        .menuRefreshNow: "지금 새로고침",
        .menuToggleDemo: "데모 모드 전환",
        .menuHandoffStudio: "컨텍스트 이관 Studio…",
        .menuCopyActive: "활성 세션 컨텍스트 복사",
        .menuLaunchTerminal: "터미널에서 이관 실행",
        .menuScreenshot: "스크린샷 복사",
        .menuScreenshotOptions: "스크린샷 옵션",
        .menuScreenshotHotkey: "전역 단축키 사용",
        .menuScreenshotHotkeyConflict: "전역 단축키 사용 (충돌)",
        .menuScreenshotChooseShortcut: "단축키 설정…",
        .menuScreenshotQuickSwitch: "단축키 빠른 전환",
        .menuScreenshotCustomShortcut: "사용자 지정 단축키…",
        .menuScreenshotSound: "셔터 소리 재생",
        .menuScreenshotPreview: "플로팅 미리보기 표시",
        .menuScreenshotNoShadow: "창 그림자 제외",
        .menuQuit: "NotchRelay 종료",

        .screenshotButtonHelp: "스크린샷 복사 · ⌥클릭 단축키 설정",
        .screenshotButtonHelpFmt: "스크린샷 복사 (%@) · ⌥클릭 단축키 설정",
        .screenshotCopiedBadge: "복사됨",
        .screenshotSavedBadge: "저장됨",
        .screenshotCopiedToastFmt: "스크린샷 복사됨 (%@)",
        .screenshotSavedToastFmt: "%@ 저장됨",
        .screenshotHotkeyUpdatedToastFmt: "스크린샷 단축키: %@",
        .screenshotHotkeyConflictToastFmt: "%@ 는 다른 앱에서 사용 중입니다",
        .screenshotCopyHelp: "클립보드에 복사",
        .screenshotSaveHelp: "데스크탑에 저장 · ⌥클릭 다른 이름으로 저장…",
        .screenshotPinHelp: "화면에 고정",
        .screenshotCopyAction: "이미지 복사",
        .screenshotSaveDesktopAction: "데스크탑에 저장",
        .screenshotSaveAsAction: "다른 이름으로 저장…",
        .screenshotShortcutTitle: "스크린샷 단축키",
        .screenshotShortcutSubtitle: "영역 또는 창을 캡처하여 바로 클립보드에 복사",
        .screenshotStatusActive: "활성",
        .screenshotStatusConflict: "충돌",
        .screenshotStatusDisabled: "꺼짐",
        .screenshotPressComboPrompt: "새 단축키 입력… (Esc 취소)",
        .screenshotClickToRecord: "클릭하여 지정",
        .screenshotShortcutInvalidHint: "⌘ / ⌥ / ⌃ 키를 포함하거나 F1–F12를 사용하세요",
        .screenshotConflictHint: "다른 앱과 충돌합니다. 다른 프리셋이나 조합을 선택하세요.",
        .screenshotQuickPresets: "빠른 프리셋",
        .screenshotResetDefault: "⌥A 초기화",
        .screenshotTestNow: "지금 캡처"
    ]

    private static let es: [L10nKey: String] = [
        .done: "Listo",
        .close: "Cerrar",
        .skip: "Omitir",
        .back: "Atrás",
        .cancel: "Cancelar",
        .browser: "Navegador",
        .guide: "Guía",
        .rescan: "Reescanear",
        .scanning: "Buscando",
        .remainingPct: "Restante %",
        .usedPct: "Usado %",
        .quotaDisplay: "MOSTRAR CUOTA",

        .connectionsTitle: "Conexiones y Cuentas",
        .stepConnect: "Conectar",
        .stepIsland: "Dynamic Island",
        .stepHandoff: "Traspaso",
        .welcomeTitle: "Bienvenido a NotchRelay",
        .welcomeSub: "Conecta tus CLI locales para ver cuotas 5h y 7d en tiempo real en tu Dynamic Island. No guardamos claves API.",
        .islandGuideTitle: "Dynamic Island y HUD de Cristal",
        .islandGuideSub: "NotchRelay vive discretamente en tu Dynamic Island y barra de menús, siempre a un clic sin robar el foco.",
        .handoffGuideTitle: "Traspaso de Contexto Fluido",
        .handoffGuideSub: "¿Sin cuota 5h en AGY? Destila tu sesión activa + estado de Git y continúa en Codex o Claude en segundos.",
        .connectedCountFmt: "%d/3 conectados",
        .nextHowItWorks: "Siguiente: Cómo funciona",
        .nextHandoff: "Siguiente: Traspaso",
        .startUsing: "Empezar a usar NotchRelay",
        .tryStudio: "Abrir Studio",
        .previewHUD: "Ver HUD",
        .previewHUDPrompt: "¿Quieres ver el HUD flotante ahora mismo?",

        .guideTapTitle: "Haz clic en Dynamic Island o Barra de Menús",
        .guideTapDesc: "Pulsa la píldora superior (o el icono de la barra) para expandir el HUD y pulsa × arriba a la derecha para recogerlo.",
        .guidePinTitle: "Fija tu indicador favorito en la isla (📌)",
        .guidePinDesc: "Pasa el cursor sobre cualquier tarjeta y pulsa 📌 para elegir qué suscripción se muestra en la burbuja compacta.",
        .guideLayoutTitle: "Cambia de diseño y cielo 24h al instante",
        .guideLayoutDesc: "Alterna entre Dynamic Island (⌘1), Barra Horizontal (⌘2) y Dock Vertical (⌘3) con colores solares en vivo.",

        .guideStudioTitle: "1. Abre Context Handoff Studio (Studio o ⌘K)",
        .guideStudioDesc: "Elige origen y destino (ej. AGY → Codex), selecciona cualquier sesión reciente y añade una nota prioritaria opcional.",
        .guideDistillTitle: "2. Destilación limpia sin ensuciar Git",
        .guideDistillDesc: "Extrae tu foco actual, commits recientes, diff y archivos tocados sin ruido ni archivos temporales en tu repo.",
        .guideDeliverTitle: "3. Continúa en Orca / IDE o abre la Terminal",
        .guideDeliverDesc: "Usa Copiar Prompt para pegar en Orca/IDE, o Continuar en Codex/Claude para lanzar la Terminal en tu proyecto.",
        .guideLowQuotaTitle: "Aviso automático de cuota baja",
        .guideLowQuotaDesc: "Si un agente baja de 15% restante, NotchRelay muestra un banner de traspaso en 1 clic hacia el agente más sano.",

        .statusChecking: "Comprobando…",
        .statusNotInstalled: "No instalado",
        .statusLiveQuota: "Cuota en vivo",
        .statusNoLiveQuota: "Sin cuota en vivo",
        .statusSignInNeeded: "Iniciar sesión",
        .btnCopyCmd: "Copiar cmd",
        .btnSignIn: "Entrar",
        .btnSwitch: "Cambiar",

        .quickHandoff: "TRASPASO RÁPIDO",
        .copy: "Copiar",
        .terminal: "Terminal",
        .studio: "Studio",
        .copyActive: "Copiar activa",
        .pinToIsland: "Fijar en isla",
        .pinnedIsland: "Fijado",
        .loadingSubs: "Cargando suscripciones locales…",
        .noAgentsTitle: "Aún no hay agentes conectados",
        .noAgentsSub: "Inicia sesión en Antigravity, Codex CLI o Claude Code para ver cuotas en vivo.",
        .connectAgentsBtn: "Conectar agentes…",
        .lowQuotaBannerFmt: "%@ bajo (%d%%) · %@ tiene %d%%",
        .relayBtn: "Traspasar",

        .studioTitle: "Context Handoff Studio",
        .studioSub: "Destila cualquier sesión local + estado de Git y continúa en otro agente sin fricción.",
        .fromLabel: "ORIGEN",
        .toLabel: "DESTINO",
        .recentSessions: "SESIONES RECIENTES",
        .priorityNote: "NOTA PRIORITARIA (OPCIONAL)",
        .priorityNotePlaceholder: "ej. Termina el timeout de login, no toques el estilo…",
        .distilledPreview: "VISTA PREVIA DEL CONTEXTO",
        .copyPrompt: "Copiar Prompt",
        .writeMd: "Guardar .md",
        .continueInFmt: "Continuar en %@",
        .pasteInAgy: "Copiar para AGY",
        .noSessionsFound: "No se encontraron sesiones recientes.",
        .distillingPreview: "Destilando sesión y diff de Git…",

        .menuConnections: "Conexiones y Cuentas…",
        .menuQuickStart: "Guía rápida…",
        .menuLanguage: "Idioma / Language",
        .menuAutoSystem: "Automático (Sistema)",
        .menuShowRemaining: "Mostrar cuota restante (%)",
        .menuSky: "Atmósfera del cielo",
        .menuIslandGauge: "Indicador en Dynamic Island",
        .menuAutoFollow: "Auto (Seguir activo)",
        .menuDynamicIslandNative: "Dynamic Island (macOS Nativo)",
        .menuDynamicIslandDrop: "Dynamic Island (Gota)",
        .menuHorizontal: "Barra Horizontal",
        .menuVertical: "Dock Vertical",
        .menuShowHideHUD: "Mostrar / Ocultar HUD",
        .menuTuckHUD: "Guardar en Barra de Menús",
        .menuPinIsland: "Fijar / Soltar Dynamic Island",
        .menuResetPos: "Restablecer posición",
        .menuRefreshNow: "Actualizar ahora",
        .menuToggleDemo: "Alternar modo Demo",
        .menuHandoffStudio: "Context Handoff Studio…",
        .menuCopyActive: "Copiar sesión activa",
        .menuLaunchTerminal: "Abrir traspaso en Terminal",
        .menuScreenshot: "Captura al portapapeles",
        .menuScreenshotOptions: "Opciones de captura",
        .menuScreenshotHotkey: "Activar atajo global",
        .menuScreenshotHotkeyConflict: "Activar atajo global (Conflicto)",
        .menuScreenshotChooseShortcut: "Configurar atajo…",
        .menuScreenshotQuickSwitch: "Cambiar atajo rápido",
        .menuScreenshotCustomShortcut: "Atajo personalizado…",
        .menuScreenshotSound: "Sonido de obturador",
        .menuScreenshotPreview: "Mostrar vista previa flotante",
        .menuScreenshotNoShadow: "Sin sombra al capturar ventana",
        .menuQuit: "Salir de NotchRelay",

        .screenshotButtonHelp: "Capturar pantalla · ⌥Clic configurar atajo",
        .screenshotButtonHelpFmt: "Capturar pantalla (%@) · ⌥Clic configurar atajo",
        .screenshotCopiedBadge: "Copiado",
        .screenshotSavedBadge: "Guardado",
        .screenshotCopiedToastFmt: "Captura copiada (%@)",
        .screenshotSavedToastFmt: "Guardado %@",
        .screenshotHotkeyUpdatedToastFmt: "Atajo de captura: %@",
        .screenshotHotkeyConflictToastFmt: "%@ ya está en uso por otra app",
        .screenshotCopyHelp: "Copiar al portapapeles",
        .screenshotSaveHelp: "Guardar en Escritorio · ⌥Clic Guardar como…",
        .screenshotPinHelp: "Fijar captura en pantalla",
        .screenshotCopyAction: "Copiar imagen",
        .screenshotSaveDesktopAction: "Guardar en Escritorio",
        .screenshotSaveAsAction: "Guardar como…",
        .screenshotShortcutTitle: "Atajo de captura",
        .screenshotShortcutSubtitle: "Captura área o ventana y copia al portapapeles",
        .screenshotStatusActive: "Activo",
        .screenshotStatusConflict: "Conflicto",
        .screenshotStatusDisabled: "Off",
        .screenshotPressComboPrompt: "Pulsa un atajo… (Esc cancelar)",
        .screenshotClickToRecord: "Clic para grabar",
        .screenshotShortcutInvalidHint: "Incluye ⌘, ⌥ o ⌃ (o usa F1–F12)",
        .screenshotConflictHint: "En uso por otra app. Elige otro preajuste o graba uno nuevo.",
        .screenshotQuickPresets: "PREAJUSTES RÁPIDOS",
        .screenshotResetDefault: "Restablecer ⌥A",
        .screenshotTestNow: "Capturar ahora"
    ]

    private static let fr: [L10nKey: String] = [
        .done: "Terminé",
        .close: "Fermer",
        .skip: "Ignorer",
        .back: "Retour",
        .cancel: "Annuler",
        .browser: "Navigateur",
        .guide: "Guide",
        .rescan: "Rescanner",
        .scanning: "Analyse",
        .remainingPct: "Restant %",
        .usedPct: "Utilisé %",
        .quotaDisplay: "AFFICHAGE QUOTA",

        .connectionsTitle: "Connexions et Comptes",
        .stepConnect: "Connexion",
        .stepIsland: "Dynamic Island",
        .stepHandoff: "Relais",
        .welcomeTitle: "Bienvenue sur NotchRelay",
        .welcomeSub: "Connectez vos CLI locales pour suivre vos quotas 5h et 7j en direct dans Dynamic Island. Aucune clé API stockée.",
        .islandGuideTitle: "Dynamic Island & HUD Verre Liquide",
        .islandGuideSub: "NotchRelay reste discret dans votre Dynamic Island et barre des menus, toujours à un clic.",
        .handoffGuideTitle: "Relais de Contexte Fluide",
        .handoffGuideSub: "Plus de quota 5h sur AGY ? Distillez votre session + état Git et poursuivez dans Codex ou Claude en quelques secondes.",
        .connectedCountFmt: "%d/3 connectés",
        .nextHowItWorks: "Suivant : Fonctionnement",
        .nextHandoff: "Suivant : Relais",
        .startUsing: "Utiliser NotchRelay",
        .tryStudio: "Ouvrir Studio",
        .previewHUD: "Aperçu HUD",
        .previewHUDPrompt: "Voulez-vous voir le HUD flottant maintenant ?",

        .guideTapTitle: "Cliquez sur Dynamic Island ou la barre des menus",
        .guideTapDesc: "Cliquez la pilule supérieure pour ouvrir le HUD en verre liquide, puis × en haut à droite pour le replier.",
        .guidePinTitle: "Épinglez votre jauge favorite (📌)",
        .guidePinDesc: "Survolez une carte et cliquez 📌 pour choisir quel abonnement reste visible dans la bulle compacte.",
        .guideLayoutTitle: "Changez de disposition et de ciel 24h",
        .guideLayoutDesc: "Alternez entre Dynamic Island (⌘1), Barre Horizontale (⌘2) et Dock Vertical (⌘3) aux teintes solaires.",

        .guideStudioTitle: "1. Ouvrez Context Handoff Studio (Studio ou ⌘K)",
        .guideStudioDesc: "Choisissez source et cible (ex. AGY → Codex), une session récente et une note prioritaire facultative.",
        .guideDistillTitle: "2. Distillation propre sans polluer Git",
        .guideDistillDesc: "Extrait l'objectif actuel, les derniers commits, le diff et les fichiers modifiés sans salir votre dépôt.",
        .guideDeliverTitle: "3. Poursuivez dans Orca / IDE ou le Terminal",
        .guideDeliverDesc: "Copiez le prompt pour le coller dans Orca/IDE, ou lancez directement Codex / Claude dans votre projet.",
        .guideLowQuotaTitle: "Alerte relais quota faible",
        .guideLowQuotaDesc: "Sous 15% restant, NotchRelay propose automatiquement un relais en 1 clic vers l'agent le plus disponible.",

        .statusChecking: "Vérification…",
        .statusNotInstalled: "Non installé",
        .statusLiveQuota: "Quota live",
        .statusNoLiveQuota: "Pas de quota live",
        .statusSignInNeeded: "Connexion requise",
        .btnCopyCmd: "Copier cmd",
        .btnSignIn: "Connexion",
        .btnSwitch: "Changer",

        .quickHandoff: "RELAIS RAPIDE",
        .copy: "Copier",
        .terminal: "Terminal",
        .studio: "Studio",
        .copyActive: "Copier active",
        .pinToIsland: "Épingler",
        .pinnedIsland: "Épinglé",
        .loadingSubs: "Chargement des abonnements…",
        .noAgentsTitle: "Aucun agent connecté",
        .noAgentsSub: "Connectez-vous à Antigravity, Codex CLI ou Claude Code pour suivre vos quotas.",
        .connectAgentsBtn: "Connecter…",
        .lowQuotaBannerFmt: "%@ bas (%d%%) · %@ a %d%%",
        .relayBtn: "Relayer",

        .studioTitle: "Context Handoff Studio",
        .studioSub: "Distillez n'importe quelle session locale + Git et continuez dans un autre agent.",
        .fromLabel: "SOURCE",
        .toLabel: "CIBLE",
        .recentSessions: "SESSIONS RÉCENTES",
        .priorityNote: "NOTE PRIORITAIRE (OPTIONNEL)",
        .priorityNotePlaceholder: "ex. Corriger le timeout login, ne pas toucher l'UI…",
        .distilledPreview: "APERÇU DU CONTEXTE DISTILLÉ",
        .copyPrompt: "Copier Prompt",
        .writeMd: "Écrire .md",
        .continueInFmt: "Continuer dans %@",
        .pasteInAgy: "Copier pour AGY",
        .noSessionsFound: "Aucune session récente trouvée.",
        .distillingPreview: "Distillation de la session et du diff Git…",

        .menuConnections: "Connexions et Comptes…",
        .menuQuickStart: "Guide de démarrage…",
        .menuLanguage: "Langue / Language",
        .menuAutoSystem: "Auto (Système)",
        .menuShowRemaining: "Afficher quota restant (%)",
        .menuSky: "Atmosphère céleste",
        .menuIslandGauge: "Jauge Dynamic Island",
        .menuAutoFollow: "Auto (Suivre actif)",
        .menuDynamicIslandNative: "Dynamic Island (macOS Natif)",
        .menuDynamicIslandDrop: "Dynamic Island (Goutte)",
        .menuHorizontal: "Barre Horizontale",
        .menuVertical: "Dock Vertical",
        .menuShowHideHUD: "Afficher / Masquer HUD",
        .menuTuckHUD: "Ranger dans la barre",
        .menuPinIsland: "Épingler Dynamic Island",
        .menuResetPos: "Réinitialiser position",
        .menuRefreshNow: "Actualiser maintenant",
        .menuToggleDemo: "Mode Démo",
        .menuHandoffStudio: "Context Handoff Studio…",
        .menuCopyActive: "Copier le relais actif",
        .menuLaunchTerminal: "Lancer le relais dans Terminal",
        .menuScreenshot: "Capture vers le presse-papiers",
        .menuScreenshotOptions: "Options de capture",
        .menuScreenshotHotkey: "Activer le raccourci global",
        .menuScreenshotHotkeyConflict: "Activer le raccourci global (Conflit)",
        .menuScreenshotChooseShortcut: "Configurer le raccourci…",
        .menuScreenshotQuickSwitch: "Changer rapidement de raccourci",
        .menuScreenshotCustomShortcut: "Raccourci personnalisé…",
        .menuScreenshotSound: "Son de l'obturateur",
        .menuScreenshotPreview: "Afficher l'aperçu flottant",
        .menuScreenshotNoShadow: "Capture de fenêtre sans ombre",
        .menuQuit: "Quitter NotchRelay",

        .screenshotButtonHelp: "Capture vers le presse-papiers · ⌥Clic raccourci",
        .screenshotButtonHelpFmt: "Capture vers le presse-papiers (%@) · ⌥Clic raccourci",
        .screenshotCopiedBadge: "Copié",
        .screenshotSavedBadge: "Enregistré",
        .screenshotCopiedToastFmt: "Capture copiée (%@)",
        .screenshotSavedToastFmt: "Enregistré %@",
        .screenshotHotkeyUpdatedToastFmt: "Raccourci défini sur %@",
        .screenshotHotkeyConflictToastFmt: "%@ est déjà utilisé par une autre app",
        .screenshotCopyHelp: "Copier dans le presse-papiers",
        .screenshotSaveHelp: "Enregistrer sur le Bureau · ⌥Clic Enregistrer sous…",
        .screenshotPinHelp: "Épingler à l'écran",
        .screenshotCopyAction: "Copier l'image",
        .screenshotSaveDesktopAction: "Enregistrer sur le Bureau",
        .screenshotSaveAsAction: "Enregistrer sous…",
        .screenshotShortcutTitle: "Raccourci de capture",
        .screenshotShortcutSubtitle: "Capturez zone ou fenêtre directement dans le presse-papiers",
        .screenshotStatusActive: "Actif",
        .screenshotStatusConflict: "Conflit",
        .screenshotStatusDisabled: "Off",
        .screenshotPressComboPrompt: "Appuyez sur un raccourci… (Esc annuler)",
        .screenshotClickToRecord: "Cliquer pour enregistrer",
        .screenshotShortcutInvalidHint: "Incluez ⌘, ⌥ ou ⌃ (ou F1–F12)",
        .screenshotConflictHint: "Utilisé par une autre app. Choisissez un autre préréglage.",
        .screenshotQuickPresets: "PRÉRÉGLAGES RAPIDES",
        .screenshotResetDefault: "Réinitialiser ⌥A",
        .screenshotTestNow: "Capturer"
    ]

    private static let de: [L10nKey: String] = [
        .done: "Fertig",
        .close: "Schließen",
        .skip: "Überspringen",
        .back: "Zurück",
        .cancel: "Abbrechen",
        .browser: "Browser",
        .guide: "Anleitung",
        .rescan: "Neu prüfen",
        .scanning: "Prüfe",
        .remainingPct: "Verbleibend %",
        .usedPct: "Genutzt %",
        .quotaDisplay: "KONTINGENT-ANZEIGE",

        .connectionsTitle: "Verbindungen & Konten",
        .stepConnect: "Verbinden",
        .stepIsland: "Dynamic Island",
        .stepHandoff: "Übergabe",
        .welcomeTitle: "Willkommen bei NotchRelay",
        .welcomeSub: "Verbinde lokale Coding-CLIs für Live-5h- und 7d-Kontingente direkt in der Dynamic Island. Keine API-Keys gespeichert.",
        .islandGuideTitle: "Dynamic Island & Glas-HUD",
        .islandGuideSub: "NotchRelay bleibt dezent in Dynamic Island und Menüleiste — immer mit einem Klick erreichbar.",
        .handoffGuideTitle: "Nahtlose Kontext-Übergabe",
        .handoffGuideSub: "AGY 5h-Limit erreicht? Destilliere Session + Git-Status und mach in Sekunden mit Codex oder Claude weiter.",
        .connectedCountFmt: "%d/3 verbunden",
        .nextHowItWorks: "Weiter: So funktioniert's",
        .nextHandoff: "Weiter: Übergabe",
        .startUsing: "NotchRelay starten",
        .tryStudio: "Studio öffnen",
        .previewHUD: "HUD testen",
        .previewHUDPrompt: "Das schwebende Glas-HUD jetzt live ansehen?",

        .guideTapTitle: "Dynamic Island oder Menüleiste anklicken",
        .guideTapDesc: "Klicke die Dynamic Island (oder das Menüleisten-Symbol) zum Öffnen und × oben rechts zum sanften Einklappen.",
        .guidePinTitle: "Lieblings-Agent in der Insel anpinnen (📌)",
        .guidePinDesc: "Fahre über eine Karte und klicke 📌, um festzulegen, welcher Ring in der kompakten Insel bleibt.",
        .guideLayoutTitle: "Layouts & 24h-Himmel jederzeit wechseln",
        .guideLayoutDesc: "Wechsle zwischen Dynamic Island (⌘1), Horizontaler Leiste (⌘2) und Vertikalem Dock (⌘3) mit Tageslicht-Farben.",

        .guideStudioTitle: "1. Context Handoff Studio öffnen (Studio oder ⌘K)",
        .guideStudioDesc: "Quelle & Ziel wählen (z. B. AGY → Codex), beliebige Sitzung auswählen und optional eine Notiz ergänzen.",
        .guideDistillTitle: "2. Saubere Destillation ohne Git-Ballast",
        .guideDistillDesc: "Extrahiert aktuellen Fokus, letzte Commits, Diff & geänderte Dateien — ohne dein Git-Repo zu verschmutzen.",
        .guideDeliverTitle: "3. In Orca / IDE einfügen oder Terminal starten",
        .guideDeliverDesc: "Prompt kopieren für Orca/IDE oder direkt im Projektordner mit Codex / Claude im Terminal fortfahren.",
        .guideLowQuotaTitle: "Automatischer Niedrig-Kontingent-Hinweis",
        .guideLowQuotaDesc: "Fällt ein aktiver Agent auf ≤15%, erscheint automatisch ein 1-Klick-Banner zum gesündesten Agenten.",

        .statusChecking: "Prüfe…",
        .statusNotInstalled: "Nicht installiert",
        .statusLiveQuota: "Live-Kontingent",
        .statusNoLiveQuota: "Kein Live-Kontingent",
        .statusSignInNeeded: "Anmeldung nötig",
        .btnCopyCmd: "Befehl kop.",
        .btnSignIn: "Anmelden",
        .btnSwitch: "Wechseln",

        .quickHandoff: "SCHNELL-ÜBERGABE",
        .copy: "Kopieren",
        .terminal: "Terminal",
        .studio: "Studio",
        .copyActive: "Aktive kopieren",
        .pinToIsland: "An Insel pinnen",
        .pinnedIsland: "Angepinnt",
        .loadingSubs: "Lade lokale Abos…",
        .noAgentsTitle: "Noch keine Agenten verbunden",
        .noAgentsSub: "Melde dich bei Antigravity, Codex CLI oder Claude Code an.",
        .connectAgentsBtn: "Agenten verbinden…",
        .lowQuotaBannerFmt: "%@ knapp (%d%%) · %@ hat %d%%",
        .relayBtn: "Übergeben",

        .studioTitle: "Context Handoff Studio",
        .studioSub: "Destilliere jede lokale Sitzung + Git-Status und mach nahtlos im nächsten Agenten weiter.",
        .fromLabel: "VON",
        .toLabel: "ZU",
        .recentSessions: "LETZTE SITZUNGEN",
        .priorityNote: "PRIORITÄTS-NOTIZ (OPTIONAL)",
        .priorityNotePlaceholder: "z. B. Nur Login-Timeout beheben, UI unverändert lassen…",
        .distilledPreview: "KONTEXT-VORSCHAU",
        .copyPrompt: "Prompt kopieren",
        .writeMd: ".md schreiben",
        .continueInFmt: "Weiter in %@",
        .pasteInAgy: "Für AGY kopieren",
        .noSessionsFound: "Keine aktuellen Sitzungen gefunden.",
        .distillingPreview: "Destilliere Sitzung & Git-Diff…",

        .menuConnections: "Verbindungen & Konten…",
        .menuQuickStart: "Schnellstart-Anleitung…",
        .menuLanguage: "Sprache / Language",
        .menuAutoSystem: "Auto (System)",
        .menuShowRemaining: "Verbleibendes Kontingent (%)",
        .menuSky: "Himmel-Atmosphäre",
        .menuIslandGauge: "Dynamic Island Anzeige",
        .menuAutoFollow: "Auto (Aktiv folgen)",
        .menuDynamicIslandNative: "Dynamic Island (macOS Nativ)",
        .menuDynamicIslandDrop: "Dynamic Island (Tropfen)",
        .menuHorizontal: "Horizontale Glasleiste",
        .menuVertical: "Vertikales Glas-Dock",
        .menuShowHideHUD: "HUD ein-/ausblenden",
        .menuTuckHUD: "In Menüleiste minimieren",
        .menuPinIsland: "Dynamic Island anpinnen",
        .menuResetPos: "Position zurücksetzen",
        .menuRefreshNow: "Jetzt aktualisieren",
        .menuToggleDemo: "Demo-Modus umschalten",
        .menuHandoffStudio: "Context Handoff Studio…",
        .menuCopyActive: "Aktive Übergabe kopieren",
        .menuLaunchTerminal: "Übergabe im Terminal starten",
        .menuScreenshot: "Screenshot kopieren",
        .menuScreenshotOptions: "Screenshot-Optionen",
        .menuScreenshotHotkey: "Globalen Kurzbefehl aktivieren",
        .menuScreenshotHotkeyConflict: "Globalen Kurzbefehl (Konflikt)",
        .menuScreenshotChooseShortcut: "Kurzbefehl festlegen…",
        .menuScreenshotQuickSwitch: "Kurzbefehl schnell wechseln",
        .menuScreenshotCustomShortcut: "Eigener Kurzbefehl…",
        .menuScreenshotSound: "Auslöseton abspielen",
        .menuScreenshotPreview: "Schwebende Vorschau anzeigen",
        .menuScreenshotNoShadow: "Fenster ohne Schatten aufnehmen",
        .menuQuit: "NotchRelay beenden",

        .screenshotButtonHelp: "Screenshot kopieren · ⌥Klick Kurzbefehl",
        .screenshotButtonHelpFmt: "Screenshot kopieren (%@) · ⌥Klick Kurzbefehl",
        .screenshotCopiedBadge: "Kopiert",
        .screenshotSavedBadge: "Gespeichert",
        .screenshotCopiedToastFmt: "Screenshot kopiert (%@)",
        .screenshotSavedToastFmt: "%@ gespeichert",
        .screenshotHotkeyUpdatedToastFmt: "Kurzbefehl auf %@ gesetzt",
        .screenshotHotkeyConflictToastFmt: "%@ wird bereits von einer anderen App genutzt",
        .screenshotCopyHelp: "In Zwischenablage kopieren",
        .screenshotSaveHelp: "Auf Schreibtisch speichern · ⌥Klick Speichern unter…",
        .screenshotPinHelp: "Auf Bildschirm anpinnen",
        .screenshotCopyAction: "Bild kopieren",
        .screenshotSaveDesktopAction: "Auf Schreibtisch speichern",
        .screenshotSaveAsAction: "Speichern unter…",
        .screenshotShortcutTitle: "Screenshot-Kurzbefehl",
        .screenshotShortcutSubtitle: "Bereich oder Fenster direkt in die Zwischenablage aufnehmen",
        .screenshotStatusActive: "Aktiv",
        .screenshotStatusConflict: "Konflikt",
        .screenshotStatusDisabled: "Aus",
        .screenshotPressComboPrompt: "Tastenkombination drücken… (Esc Abbruch)",
        .screenshotClickToRecord: "Zum Aufnehmen klicken",
        .screenshotShortcutInvalidHint: "Bitte ⌘, ⌥ oder ⌃ einschließen (oder F1–F12)",
        .screenshotConflictHint: "Von einer anderen App belegt. Bitte eine andere Kombination wählen.",
        .screenshotQuickPresets: "SCHNELLWAHL",
        .screenshotResetDefault: "Standard ⌥A",
        .screenshotTestNow: "Jetzt aufnehmen"
    ]
}
