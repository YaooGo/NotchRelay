import AppKit
import Combine
import SwiftUI

@main
struct NotchRelayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let bridge = CoreBridge()
    private let notchController = NotchWindowController()
    private let connectionsController = ConnectionsWindowController()
    private let handoffStudioController = HandoffStudioController()
    private let screenshotManager = ScreenshotManager()
    private let sleepManager = ClosedDisplaySleepManager()
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var tuckMenuItem: NSMenuItem?
    private var launchTerminalMenuItem: NSMenuItem?
    private var showRemainingMenuItem: NSMenuItem?
    private var screenshotActionMenuItem: NSMenuItem?
    private var screenshotHotkeyMenuItem: NSMenuItem?
    private var screenshotPresetMenuItems: [ScreenshotShortcut: NSMenuItem] = [:]
    private var screenshotSoundMenuItem: NSMenuItem?
    private var screenshotPreviewMenuItem: NSMenuItem?
    private var screenshotNoShadowMenuItem: NSMenuItem?
    private var sleepToggleMenuItem: NSMenuItem?
    private var sleepDurationMenuItems: [SleepKeepAwakeDuration: NSMenuItem] = [:]
    private var sleepHelperMenuItem: NSMenuItem?
    private var sleepBatteryGuardMenuItems: [LowBatteryGuardThreshold: NSMenuItem] = [:]
    private var sleepRestoreOnUnplugMenuItem: NSMenuItem?
    private var sleepPreventDisplayMenuItem: NSMenuItem?
    private var sleepRestoreOnQuitMenuItem: NSMenuItem?
    private var layoutMenuItems: [HUDLayoutMode: NSMenuItem] = [:]
    private var skyMenuItems: [CircadianPreset: NSMenuItem] = [:]
    private var islandAutoMenuItem: NSMenuItem?
    private var islandAgentMenuItems: [AgentKind: NSMenuItem] = [:]
    private var languageMenuItems: [AppLanguage: NSMenuItem] = [:]
    private var localizedMenuItems: [(L10nKey, NSMenuItem)] = []
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        bridge.onOpenConnections = { [weak self] in
            guard let self else { return }
            self.connectionsController.show(bridge: self.bridge, isFirstLaunch: false)
        }
        bridge.onOpenHandoffStudio = { [weak self] source, target in
            guard let self else { return }
            self.handoffStudioController.show(bridge: self.bridge, source: source, target: target)
        }
        bridge.onTriggerScreenshot = { [weak self] in
            self?.screenshotManager.captureInteractive(delay: 0.12)
        }
        bridge.onOpenScreenshotSettings = { [weak self] in
            self?.screenshotManager.openShortcutSettings()
        }
        bridge.onToggleClosedDisplaySleep = { [weak self] in
            self?.sleepManager.toggle()
        }
        bridge.onOpenClosedDisplaySettings = { [weak self] in
            guard let self else { return }
            if self.notchController.layoutMode == .dynamicIsland && self.notchController.isExpanded {
                self.notchController.collapse()
            }
            self.sleepManager.openSettings()
        }
        bridge.onSetClosedDisplayDuration = { [weak self] duration in
            self?.sleepManager.setSessionDuration(duration)
        }
        bridge.onLockScreenAndKeepAwake = { [weak self] in
            self?.sleepManager.lockScreenAndKeepAwake()
        }
        screenshotManager.onToast = { [weak self] message in
            self?.bridge.showToast(message)
        }
        screenshotManager.onShortcutChanged = { [weak self] in
            guard let self else { return }
            self.bridge.screenshotShortcutLabel = self.screenshotManager.activeShortcutDisplay
            self.syncScreenshotMenuShortcut()
        }
        screenshotManager.start()
        sleepManager.onToast = { [weak self] message in
            self?.bridge.showToast(message)
        }
        sleepManager.onStateChanged = { [weak self] in
            self?.syncClosedDisplayStateToBridge()
        }
        sleepManager.start()
        syncClosedDisplayStateToBridge()
        connectionsController.onPreviewHUD = { [weak self] in
            guard let self else { return }
            if self.notchController.isTuckedInMenuBar {
                self.notchController.setTucked(false)
            }
            if self.notchController.layoutMode == .dynamicIsland {
                if self.notchController.usesNativeDynamicIsland {
                    self.notchController.setLayoutMode(.horizontal)
                } else {
                    self.notchController.expand()
                }
            } else {
                self.notchController.setVisible(true)
            }
        }
        connectionsController.onCompleteOnboarding = { [weak self] openStudio in
            guard let self else { return }
            if openStudio {
                self.handoffStudioController.show(bridge: self.bridge)
            } else {
                if self.notchController.isTuckedInMenuBar {
                    self.notchController.setTucked(false)
                }
                if self.notchController.layoutMode == .dynamicIsland {
                    if self.notchController.usesNativeDynamicIsland {
                        self.notchController.setLayoutMode(.horizontal)
                    } else {
                        self.notchController.expand()
                    }
                } else {
                    self.notchController.setVisible(true)
                }
                self.bridge.showToast("NotchRelay is ready — click × to retract into Dynamic Island")
            }
        }
        notchController.attach(bridge: bridge)
        setupMenuBar()
        observeStatusChanges()
        syncNativeDynamicIsland()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.connectionsController.showIfFirstLaunch(bridge: self.bridge)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard sleepManager.handleApplicationShouldTerminate() else {
            return .terminateCancel
        }
        guard NativeDynamicIslandBridge.shared.hasActiveActivity else {
            return .terminateNow
        }
        Task { @MainActor in
            await NativeDynamicIslandBridge.shared.endAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        // Safety fallback so termination can never hang.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        sleepManager.shutdownSyncIfPossible()
        screenshotManager.shutdown()
        bridge.cancelLogin(silent: true)
        NativeDynamicIslandBridge.shared.end()
    }

    /// Invoked when the user clicks the expanded macOS 27.3 native Dynamic Island (`notchrelay://open`).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme == "notchrelay" }) else { return }
        if url.host == "connections" {
            connectionsController.show(bridge: bridge, isFirstLaunch: false)
            return
        }
        if notchController.layoutMode == .dynamicIsland {
            notchController.setLayoutMode(.horizontal)
        } else if notchController.layoutMode == .horizontal && notchController.isVisible {
            notchController.setLayoutMode(.dynamicIsland)
        } else {
            notchController.setVisible(true)
        }
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.makeMenuBarIcon()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let i18n = LanguageManager.shared
        let menu = NSMenu()
        menu.delegate = self
        localizedMenuItems.removeAll()
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        menu.addItem(withTitle: "NotchRelay v\(appVersion)", action: nil, keyEquivalent: "")

        func addLocalized(_ key: L10nKey, action: Selector?, keyEquivalent: String = "") -> NSMenuItem {
            let m = NSMenuItem(title: i18n.t(key), action: action, keyEquivalent: keyEquivalent)
            if action != nil { m.target = self }
            menu.addItem(m)
            localizedMenuItems.append((key, m))
            return m
        }

        _ = addLocalized(.menuConnections, action: #selector(openConnectionsAction), keyEquivalent: ",")
        _ = addLocalized(.menuQuickStart, action: #selector(openQuickStartGuideAction), keyEquivalent: "?")

        // Language Submenu (Auto + 8 mainstream languages, persisted instantly)
        let langRootItem = addLocalized(.menuLanguage, action: nil)
        let langSubmenu = NSMenu(title: i18n.t(.menuLanguage))
        for lang in AppLanguage.allCases {
            let title = lang == .auto ? i18n.t(.menuAutoSystem) : lang.nativeName
            let lItem = NSMenuItem(title: title, action: #selector(selectLanguageAction(_:)), keyEquivalent: "")
            lItem.target = self
            lItem.representedObject = lang.rawValue
            langSubmenu.addItem(lItem)
            languageMenuItems[lang] = lItem
            if lang == .auto {
                localizedMenuItems.append((.menuAutoSystem, lItem))
                langSubmenu.addItem(.separator())
            }
        }
        langRootItem.submenu = langSubmenu

        let showRemainingItem = addLocalized(.menuShowRemaining, action: #selector(toggleQuotaDisplayModeAction))
        self.showRemainingMenuItem = showRemainingItem

        // Circadian Sky Atmosphere Submenu
        let skyRootItem = addLocalized(.menuSky, action: nil)
        let skySubmenu = NSMenu(title: i18n.t(.menuSky))
        for preset in CircadianPreset.allCases {
            let item = NSMenuItem(title: preset.menuTitle, action: #selector(selectSkyPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            skySubmenu.addItem(item)
            skyMenuItems[preset] = item
        }
        skyRootItem.submenu = skySubmenu

        // Collapsed Dynamic Island Gauge Submenu
        let islandGaugeRoot = addLocalized(.menuIslandGauge, action: nil)
        let islandGaugeSubmenu = NSMenu(title: i18n.t(.menuIslandGauge))
        let autoGaugeItem = NSMenuItem(title: i18n.t(.menuAutoFollow), action: #selector(selectIslandAgentAction(_:)), keyEquivalent: "")
        autoGaugeItem.target = self
        autoGaugeItem.representedObject = ""
        islandGaugeSubmenu.addItem(autoGaugeItem)
        self.islandAutoMenuItem = autoGaugeItem
        localizedMenuItems.append((.menuAutoFollow, autoGaugeItem))
        islandGaugeSubmenu.addItem(.separator())
        for kind in AgentKind.allCases {
            let agentItem = NSMenuItem(title: kind.displayName, action: #selector(selectIslandAgentAction(_:)), keyEquivalent: "")
            agentItem.target = self
            agentItem.representedObject = kind.rawValue
            islandGaugeSubmenu.addItem(agentItem)
            islandAgentMenuItems[kind] = agentItem
        }
        islandGaugeRoot.submenu = islandGaugeSubmenu

        menu.addItem(.separator())

        // Layout Mode Switcher
        let islandKey: L10nKey = NativeDynamicIslandBridge.shared.isSupported
            ? .menuDynamicIslandNative
            : .menuDynamicIslandDrop
        layoutMenuItems[.dynamicIsland] = addLocalized(islandKey, action: #selector(selectDynamicIslandAction), keyEquivalent: "1")
        layoutMenuItems[.horizontal] = addLocalized(.menuHorizontal, action: #selector(selectHorizontalAction), keyEquivalent: "2")
        layoutMenuItems[.vertical] = addLocalized(.menuVertical, action: #selector(selectVerticalAction), keyEquivalent: "3")

        menu.addItem(.separator())

        _ = addLocalized(.menuShowHideHUD, action: #selector(toggleHUDAction), keyEquivalent: "h")
        self.tuckMenuItem = addLocalized(.menuTuckHUD, action: #selector(toggleTuckAction), keyEquivalent: "t")
        _ = addLocalized(.menuPinIsland, action: #selector(togglePinAction), keyEquivalent: "p")
        _ = addLocalized(.menuResetPos, action: #selector(resetPositionAction), keyEquivalent: "0")

        menu.addItem(.separator())

        _ = addLocalized(.menuRefreshNow, action: #selector(refreshAction), keyEquivalent: "r")
        _ = addLocalized(.menuToggleDemo, action: #selector(toggleDemoAction), keyEquivalent: "d")

        menu.addItem(.separator())

        _ = addLocalized(.menuHandoffStudio, action: #selector(openHandoffStudioAction), keyEquivalent: "k")
        _ = addLocalized(.menuCopyActive, action: #selector(copyActiveAction), keyEquivalent: "c")
        self.launchTerminalMenuItem = addLocalized(.menuLaunchTerminal, action: #selector(toggleLaunchTerminalAction), keyEquivalent: "l")

        menu.addItem(.separator())

        let screenshotItem = addLocalized(.menuScreenshot, action: #selector(triggerScreenshotFromMenuAction))
        self.screenshotActionMenuItem = screenshotItem

        let shotOptionsRoot = addLocalized(.menuScreenshotOptions, action: nil)
        let shotOptionsSubmenu = NSMenu(title: i18n.t(.menuScreenshotOptions))

        let chooseShortcutItem = NSMenuItem(title: i18n.t(.menuScreenshotChooseShortcut), action: #selector(openScreenshotSettingsAction), keyEquivalent: "")
        chooseShortcutItem.target = self
        shotOptionsSubmenu.addItem(chooseShortcutItem)
        localizedMenuItems.append((.menuScreenshotChooseShortcut, chooseShortcutItem))

        // Quick preset switcher submenu
        let quickSwitchRoot = NSMenuItem(title: i18n.t(.menuScreenshotQuickSwitch), action: nil, keyEquivalent: "")
        localizedMenuItems.append((.menuScreenshotQuickSwitch, quickSwitchRoot))
        let quickSwitchSubmenu = NSMenu(title: i18n.t(.menuScreenshotQuickSwitch))
        screenshotPresetMenuItems.removeAll()
        for preset in ScreenshotShortcut.presets {
            let pItem = NSMenuItem(title: preset.displayString, action: #selector(selectScreenshotPresetAction(_:)), keyEquivalent: "")
            pItem.target = self
            pItem.representedObject = preset
            quickSwitchSubmenu.addItem(pItem)
            screenshotPresetMenuItems[preset] = pItem
        }
        quickSwitchSubmenu.addItem(.separator())
        let customItem = NSMenuItem(title: i18n.t(.menuScreenshotCustomShortcut), action: #selector(openScreenshotSettingsAction), keyEquivalent: "")
        customItem.target = self
        quickSwitchSubmenu.addItem(customItem)
        localizedMenuItems.append((.menuScreenshotCustomShortcut, customItem))
        quickSwitchRoot.submenu = quickSwitchSubmenu
        shotOptionsSubmenu.addItem(quickSwitchRoot)

        let hotkeyItem = NSMenuItem(title: i18n.t(.menuScreenshotHotkey), action: #selector(toggleScreenshotHotkeyAction), keyEquivalent: "")
        hotkeyItem.target = self
        shotOptionsSubmenu.addItem(hotkeyItem)
        self.screenshotHotkeyMenuItem = hotkeyItem

        shotOptionsSubmenu.addItem(.separator())

        let soundItem = NSMenuItem(title: i18n.t(.menuScreenshotSound), action: #selector(toggleScreenshotSoundAction), keyEquivalent: "")
        soundItem.target = self
        shotOptionsSubmenu.addItem(soundItem)
        self.screenshotSoundMenuItem = soundItem
        localizedMenuItems.append((.menuScreenshotSound, soundItem))

        let previewItem = NSMenuItem(title: i18n.t(.menuScreenshotPreview), action: #selector(toggleScreenshotPreviewAction), keyEquivalent: "")
        previewItem.target = self
        shotOptionsSubmenu.addItem(previewItem)
        self.screenshotPreviewMenuItem = previewItem
        localizedMenuItems.append((.menuScreenshotPreview, previewItem))

        let noShadowItem = NSMenuItem(title: i18n.t(.menuScreenshotNoShadow), action: #selector(toggleScreenshotNoShadowAction), keyEquivalent: "")
        noShadowItem.target = self
        shotOptionsSubmenu.addItem(noShadowItem)
        self.screenshotNoShadowMenuItem = noShadowItem
        localizedMenuItems.append((.menuScreenshotNoShadow, noShadowItem))

        shotOptionsRoot.submenu = shotOptionsSubmenu
        syncScreenshotMenuShortcut()

        menu.addItem(.separator())

        // Closed-Display Keep-Awake (Allow closed-display sleep = Off)
        let sleepToggleItem = addLocalized(.menuSleepKeepAwake, action: #selector(toggleClosedDisplaySleepAction), keyEquivalent: "w")
        self.sleepToggleMenuItem = sleepToggleItem

        let sleepOptionsRoot = addLocalized(.menuSleepOptions, action: nil)
        let sleepOptionsSubmenu = NSMenu(title: i18n.t(.menuSleepOptions))

        let sleepSettingsItem = NSMenuItem(title: i18n.t(.menuSleepSettings), action: #selector(openClosedDisplaySettingsAction), keyEquivalent: "")
        sleepSettingsItem.target = self
        sleepOptionsSubmenu.addItem(sleepSettingsItem)
        localizedMenuItems.append((.menuSleepSettings, sleepSettingsItem))

        let sleepLockItem = NSMenuItem(title: i18n.t(.menuSleepLockAndKeepAwake), action: #selector(lockScreenAndKeepAwakeAction), keyEquivalent: "")
        sleepLockItem.target = self
        sleepOptionsSubmenu.addItem(sleepLockItem)
        localizedMenuItems.append((.menuSleepLockAndKeepAwake, sleepLockItem))

        // Session Duration Submenu
        let sleepDurationRoot = NSMenuItem(title: i18n.t(.menuSleepDuration), action: nil, keyEquivalent: "")
        localizedMenuItems.append((.menuSleepDuration, sleepDurationRoot))
        let sleepDurationSubmenu = NSMenu(title: i18n.t(.menuSleepDuration))
        sleepDurationMenuItems.removeAll()
        for dur in SleepKeepAwakeDuration.allCases {
            let dItem = NSMenuItem(title: dur.title, action: #selector(selectSleepDurationAction(_:)), keyEquivalent: "")
            dItem.target = self
            dItem.representedObject = dur.rawValue
            sleepDurationSubmenu.addItem(dItem)
            sleepDurationMenuItems[dur] = dItem
        }
        sleepDurationRoot.submenu = sleepDurationSubmenu
        sleepOptionsSubmenu.addItem(sleepDurationRoot)

        sleepOptionsSubmenu.addItem(.separator())

        let helperItem = NSMenuItem(title: i18n.t(.menuSleepHelperInstall), action: #selector(toggleSleepHelperAction), keyEquivalent: "")
        helperItem.target = self
        sleepOptionsSubmenu.addItem(helperItem)
        self.sleepHelperMenuItem = helperItem

        // Low-Battery Guard Submenu
        let batteryGuardRoot = NSMenuItem(title: i18n.t(.menuSleepBatteryGuard), action: nil, keyEquivalent: "")
        localizedMenuItems.append((.menuSleepBatteryGuard, batteryGuardRoot))
        let batteryGuardSubmenu = NSMenu(title: i18n.t(.menuSleepBatteryGuard))
        sleepBatteryGuardMenuItems.removeAll()
        for threshold in LowBatteryGuardThreshold.allCases {
            let bItem = NSMenuItem(title: threshold.title, action: #selector(selectSleepBatteryGuardAction(_:)), keyEquivalent: "")
            bItem.target = self
            bItem.representedObject = threshold.rawValue
            batteryGuardSubmenu.addItem(bItem)
            sleepBatteryGuardMenuItems[threshold] = bItem
        }
        batteryGuardRoot.submenu = batteryGuardSubmenu
        sleepOptionsSubmenu.addItem(batteryGuardRoot)

        sleepOptionsSubmenu.addItem(.separator())

        let unplugItem = NSMenuItem(title: i18n.t(.sleepRestoreOnUnplugLabel), action: #selector(toggleSleepRestoreOnUnplugAction), keyEquivalent: "")
        unplugItem.target = self
        sleepOptionsSubmenu.addItem(unplugItem)
        self.sleepRestoreOnUnplugMenuItem = unplugItem
        localizedMenuItems.append((.sleepRestoreOnUnplugLabel, unplugItem))

        let displaySleepItem = NSMenuItem(title: i18n.t(.sleepPreventDisplaySleepLabel), action: #selector(toggleSleepPreventDisplayAction), keyEquivalent: "")
        displaySleepItem.target = self
        sleepOptionsSubmenu.addItem(displaySleepItem)
        self.sleepPreventDisplayMenuItem = displaySleepItem
        localizedMenuItems.append((.sleepPreventDisplaySleepLabel, displaySleepItem))

        let restoreQuitItem = NSMenuItem(title: i18n.t(.sleepRestoreOnQuitLabel), action: #selector(toggleSleepRestoreOnQuitAction), keyEquivalent: "")
        restoreQuitItem.target = self
        sleepOptionsSubmenu.addItem(restoreQuitItem)
        self.sleepRestoreOnQuitMenuItem = restoreQuitItem
        localizedMenuItems.append((.sleepRestoreOnQuitLabel, restoreQuitItem))

        sleepOptionsRoot.submenu = sleepOptionsSubmenu

        menu.addItem(.separator())

        _ = addLocalized(.menuQuit, action: #selector(quitAction), keyEquivalent: "q")

        self.statusMenu = menu
        self.statusItem = item
        updateStatusItem(bridge.report)
    }

    private func observeStatusChanges() {
        bridge.$report
            .receive(on: RunLoop.main)
            .sink { [weak self] report in
                self?.updateStatusItem(report)
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        bridge.$windowDuration
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        bridge.$demoMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        bridge.$quotaDisplayMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateStatusItem(self.bridge.report)
                self.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        bridge.$pinnedIslandAgent
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        CircadianSkyManager.shared.$preset
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        CircadianSkyManager.shared.$currentHour
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)

        notchController.$layoutMode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                guard let self else { return }
                self.syncNativeDynamicIsland()
                if mode != .dynamicIsland {
                    // Wait until the 120Hz droplet animation lands before spawning a CLI refresh
                    // so the transition stays completely hitch-free.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                        guard let self, self.notchController.layoutMode != .dynamicIsland else { return }
                        Task { await self.bridge.refresh() }
                    }
                }
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.sleepManager.syncFromSystem(announceExternalChange: false)
                Task { await self.bridge.refresh(forceRefresh: true) }
            }
            .store(in: &cancellables)

        sleepManager.$isActive
            .combineLatest(sleepManager.$isBusy, sleepManager.$remainingSeconds, sleepManager.$powerSnapshot)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                self?.syncClosedDisplayStateToBridge()
            }
            .store(in: &cancellables)

        notchController.$dropletTransition
            .receive(on: RunLoop.main)
            .sink { [weak self] transition in
                if transition == .none {
                    self?.syncNativeDynamicIsland()
                }
            }
            .store(in: &cancellables)

        notchController.$isTuckedInMenuBar
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateStatusItem(self.bridge.report)
                self.syncNativeDynamicIsland()
            }
            .store(in: &cancellables)
    }

    private func syncNativeDynamicIsland() {
        guard NativeDynamicIslandBridge.shared.isSupported else { return }
        // End the native Dynamic Island Live Activity while the large floating HUD is open
        // so the expanded Dynamic Island popover never overlaps the Horizontal Glass Card.
        // While pulling back into the island, defer re-creating the Live Activity until the
        // 120Hz droplet finishes so the retraction stays completely hitch-free.
        if notchController.layoutMode == .dynamicIsland && !notchController.isTuckedInMenuBar {
            guard notchController.dropletTransition != .pullingToIsland else { return }
            NativeDynamicIslandBridge.shared.sync(
                report: bridge.report,
                windowDuration: bridge.windowDuration,
                demoMode: bridge.demoMode,
                displayMode: bridge.quotaDisplayMode,
                skyHour: CircadianSkyManager.shared.activeHour,
                pinnedAgent: bridge.pinnedIslandAgent
            )
        } else {
            NativeDynamicIslandBridge.shared.end()
        }
    }

    /// Custom template menu bar icon matching NotchRelay's Liquid Glass orb + 3-bar pulse brand mark.
    /// Draws a crisp status indicator dot in the top-right corner while Closed-Display Awake is active.
    private static func makeMenuBarIcon(closedDisplayAwake: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Crisp outer orb ring
            let ringRect = rect.insetBy(dx: 1.3, dy: 1.3)
            let ring = NSBezierPath(ovalIn: ringRect)
            ring.lineWidth = 1.4
            ring.stroke()

            // Iconic 3-bar vertical pulse emblem (short, tall, medium) matching AppIcon & Dynamic Island
            let midY = rect.midY
            let barW: CGFloat = 1.85
            let bars: [(x: CGFloat, h: CGFloat)] = [
                (5.45, 4.4),
                (8.08, 8.6),
                (10.70, 6.2),
            ]
            for b in bars {
                let barRect = NSRect(x: b.x, y: midY - b.h / 2.0, width: barW, height: b.h)
                NSBezierPath(roundedRect: barRect, xRadius: barW / 2.0, yRadius: barW / 2.0).fill()
            }

            if closedDisplayAwake {
                let dotRect = NSRect(x: rect.maxX - 4.4, y: rect.maxY - 4.4, width: 3.8, height: 3.8)
                NSBezierPath(ovalIn: dotRect).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = closedDisplayAwake ? "NotchRelay (Closed-Display Awake Active)" : "NotchRelay"
        return img
    }

    private func syncClosedDisplayStateToBridge() {
        bridge.isClosedDisplayAwake = sleepManager.isActive
        bridge.isClosedDisplayBusy = sleepManager.isBusy
        bridge.closedDisplayRemainingLabel = sleepManager.formattedRemainingTime
        bridge.closedDisplayBatteryPercent = sleepManager.powerSnapshot.hasBattery ? sleepManager.powerSnapshot.batteryPercent : nil
        bridge.closedDisplayOnAC = sleepManager.powerSnapshot.isOnACPower
        updateStatusItem(bridge.report)
    }

    /// When tucked, the status item shows a compact quota summary for every available
    /// subscription (e.g. "AGY 32% · Codex 66%"); otherwise it stays icon-only.
    private func updateStatusItem(_ report: UsageReport?) {
        guard let button = statusItem?.button else { return }
        button.image = Self.makeMenuBarIcon(closedDisplayAwake: sleepManager.isActive)
        button.imagePosition = .imageLeading

        let awakeNote = sleepManager.isActive
            ? (sleepManager.formattedRemainingTime.map { " · Closed-Display Awake ON (\($0) left)" } ?? " · Closed-Display Awake ON")
            : ""

        guard notchController.isTuckedInMenuBar else {
            button.title = ""
            button.toolTip = "NotchRelay — click to expand HUD, right-click for layouts & menu\(awakeNote)"
            return
        }

        let mode = bridge.quotaDisplayMode
        let parts = (report?.agents ?? []).filter(\.hasActiveQuota).map { summary in
            let used = summary.rateLimitPrimary?.usedPercent ?? summary.budgetUsedPercent
            let pct = mode.displayPercent(usedPercent: used)
            return String(format: "%@ %.0f%%", summary.agent.shortLabel, pct)
        }
        button.title = parts.isEmpty ? "NotchRelay" : parts.joined(separator: " · ")
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button.toolTip = "NotchRelay is tucked in the menu bar — click to open HUD, right-click for menu\(awakeNote)"
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondaryClick {
            showStatusMenu()
        } else if notchController.isTuckedInMenuBar {
            notchController.untuckAndExpand()
        } else if notchController.layoutMode == .dynamicIsland {
            if notchController.usesNativeDynamicIsland {
                notchController.setLayoutMode(.horizontal)
            } else {
                notchController.toggleExpanded()
            }
        } else {
            notchController.setVisible(!notchController.isVisible)
        }
    }

    private func showStatusMenu() {
        guard let statusItem, let statusMenu else { return }
        statusItem.menu = statusMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        let i18n = LanguageManager.shared
        for (key, item) in localizedMenuItems {
            item.title = i18n.t(key)
        }
        for (lang, item) in languageMenuItems {
            item.state = (i18n.language == lang) ? .on : .off
        }
        tuckMenuItem?.state = notchController.isTuckedInMenuBar ? .on : .off
        launchTerminalMenuItem?.state = bridge.launchInTerminal ? .on : .off
        showRemainingMenuItem?.state = bridge.quotaDisplayMode == .remaining ? .on : .off
        if let hkItem = screenshotHotkeyMenuItem {
            let shortcutText = screenshotManager.shortcut.displayString
            if case .failed = screenshotManager.hotkeyState, screenshotManager.isHotkeyEnabled {
                hkItem.title = "\(i18n.t(.menuScreenshotHotkeyConflict)) (\(shortcutText))"
            } else {
                hkItem.title = "\(i18n.t(.menuScreenshotHotkey)) (\(shortcutText))"
            }
            hkItem.state = screenshotManager.isHotkeyEnabled ? .on : .off
        }
        for (preset, pItem) in screenshotPresetMenuItems {
            pItem.state = (screenshotManager.isHotkeyEnabled && screenshotManager.shortcut == preset) ? .on : .off
        }
        syncScreenshotMenuShortcut()
        screenshotSoundMenuItem?.state = screenshotManager.playSound ? .on : .off
        screenshotPreviewMenuItem?.state = screenshotManager.showFloatingPreview ? .on : .off
        screenshotNoShadowMenuItem?.state = screenshotManager.omitWindowShadow ? .on : .off

        sleepManager.syncFromSystem(announceExternalChange: false)
        if let sleepItem = sleepToggleMenuItem {
            let base = i18n.t(.menuSleepKeepAwake)
            if sleepManager.isActive, let rem = sleepManager.formattedRemainingTime {
                sleepItem.title = "\(base) (\(rem))"
            } else {
                sleepItem.title = base
            }
            sleepItem.state = sleepManager.isActive ? .on : .off
        }
        let selectedDuration = sleepManager.isActive ? sleepManager.activeDuration : sleepManager.defaultDuration
        for (dur, dItem) in sleepDurationMenuItems {
            dItem.title = dur.title
            dItem.state = (selectedDuration == dur) ? .on : .off
        }
        if let helperItem = sleepHelperMenuItem {
            helperItem.title = sleepManager.hasPasswordlessHelper
                ? i18n.t(.menuSleepHelperRemove)
                : i18n.t(.menuSleepHelperInstall)
            helperItem.state = sleepManager.hasPasswordlessHelper ? .on : .off
        }
        for (threshold, bItem) in sleepBatteryGuardMenuItems {
            bItem.title = threshold.title
            bItem.state = (sleepManager.lowBatteryGuard == threshold) ? .on : .off
        }
        sleepRestoreOnUnplugMenuItem?.state = sleepManager.restoreOnACUnplug ? .on : .off
        sleepPreventDisplayMenuItem?.state = sleepManager.preventDisplaySleepWhenOpen ? .on : .off
        sleepRestoreOnQuitMenuItem?.state = sleepManager.restoreOnQuit ? .on : .off
        for (mode, item) in layoutMenuItems {
            item.state = (notchController.layoutMode == mode) ? .on : .off
        }
        for (preset, item) in skyMenuItems {
            item.state = (CircadianSkyManager.shared.preset == preset) ? .on : .off
        }
        islandAutoMenuItem?.state = (bridge.pinnedIslandAgent == nil) ? .on : .off
        let activeSet = Set((bridge.report?.agents ?? []).filter(\.hasActiveQuota).map(\.agent))
        for (kind, item) in islandAgentMenuItems {
            item.state = (bridge.pinnedIslandAgent == kind) ? .on : .off
            item.isEnabled = activeSet.isEmpty || activeSet.contains(kind) || bridge.pinnedIslandAgent == kind
        }
    }

    @objc private func selectLanguageAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        LanguageManager.shared.language = lang
        let label = lang == .auto ? LanguageManager.shared.t(.menuAutoSystem) : lang.nativeName
        bridge.showToast("\(LanguageManager.shared.t(.menuLanguage)): \(label)")
    }

    @objc private func selectIslandAgentAction(_ sender: NSMenuItem) {
        let raw = (sender.representedObject as? String) ?? ""
        if raw.isEmpty {
            bridge.setPinnedIslandAgent(nil)
        } else if let kind = AgentKind(rawValue: raw) {
            bridge.setPinnedIslandAgent(kind)
        }
    }

    @objc private func selectSkyPresetAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = CircadianPreset(rawValue: raw) else { return }
        CircadianSkyManager.shared.preset = preset
        bridge.showToast("Sky: \(preset.menuTitle)")
    }

    @objc private func openConnectionsAction() {
        connectionsController.show(bridge: bridge, isFirstLaunch: false)
    }

    @objc private func openQuickStartGuideAction() {
        connectionsController.show(bridge: bridge, isFirstLaunch: true, startStep: .connect)
    }

    @objc private func toggleQuotaDisplayModeAction() {
        bridge.quotaDisplayMode = (bridge.quotaDisplayMode == .remaining) ? .used : .remaining
        bridge.showToast("Showing \(bridge.quotaDisplayMode.title)")
    }

    @objc private func selectDynamicIslandAction() {
        notchController.setLayoutMode(.dynamicIsland)
    }

    @objc private func selectHorizontalAction() {
        notchController.setLayoutMode(.horizontal)
    }

    @objc private func selectVerticalAction() {
        notchController.setLayoutMode(.vertical)
    }

    @objc private func toggleHUDAction() {
        if notchController.isTuckedInMenuBar {
            notchController.setTucked(false)
        } else {
            notchController.setVisible(!notchController.isVisible)
        }
    }

    @objc private func toggleTuckAction() {
        let willTuck = !notchController.isTuckedInMenuBar
        notchController.setTucked(willTuck)
        if !willTuck && notchController.layoutMode == .dynamicIsland {
            notchController.expand()
        }
    }

    @objc private func togglePinAction() {
        notchController.togglePinned()
    }

    @objc private func resetPositionAction() {
        notchController.resetPosition()
        bridge.showToast("HUD position reset")
    }

    @objc private func refreshAction() {
        Task { await bridge.refresh(forceRefresh: true) }
    }

    @objc private func toggleDemoAction() {
        bridge.demoMode.toggle()
        bridge.showToast(bridge.demoMode ? "Demo mode enabled" : "Live local mode enabled")
    }

    @objc private func openHandoffStudioAction() {
        handoffStudioController.show(bridge: bridge)
    }

    @objc private func copyActiveAction() {
        Task { await bridge.triggerHandoff(from: nil, to: nil, openTerminalOverride: false) }
    }

    @objc private func toggleLaunchTerminalAction() {
        bridge.launchInTerminal.toggle()
        bridge.showToast(bridge.launchInTerminal ? "Handoff will launch Terminal" : "Handoff set to clipboard only")
    }

    private func syncScreenshotMenuShortcut() {
        guard let item = screenshotActionMenuItem else { return }
        let base = LanguageManager.shared.t(.menuScreenshot)
        if screenshotManager.isHotkeyEnabled {
            let ke = screenshotManager.shortcut.menuKeyEquivalent
            if !ke.isEmpty {
                item.title = base
                item.keyEquivalent = ke
                item.keyEquivalentModifierMask = screenshotManager.shortcut.menuModifierMask
            } else {
                item.keyEquivalent = ""
                item.keyEquivalentModifierMask = []
                item.title = "\(base) (\(screenshotManager.shortcut.displayString))"
            }
        } else {
            item.title = base
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    @objc private func triggerScreenshotFromMenuAction() {
        screenshotManager.captureInteractive(delay: 0.18)
    }

    @objc private func openScreenshotSettingsAction() {
        screenshotManager.openShortcutSettings()
    }

    @objc private func selectScreenshotPresetAction(_ sender: NSMenuItem) {
        guard let preset = sender.representedObject as? ScreenshotShortcut else { return }
        screenshotManager.setShortcut(preset, enableIfDisabled: true)
    }

    @objc private func toggleScreenshotHotkeyAction() {
        screenshotManager.isHotkeyEnabled.toggle()
        let label = screenshotManager.shortcut.displayString
        if screenshotManager.isHotkeyEnabled {
            if case .failed = screenshotManager.hotkeyState {
                bridge.showToast(LanguageManager.shared.fmt(.screenshotHotkeyConflictToastFmt, label))
            } else {
                bridge.showToast(LanguageManager.shared.fmt(.screenshotHotkeyUpdatedToastFmt, label))
            }
        } else {
            bridge.showToast("Screenshot shortcut disabled")
        }
    }

    @objc private func toggleScreenshotSoundAction() {
        screenshotManager.playSound.toggle()
    }

    @objc private func toggleScreenshotPreviewAction() {
        screenshotManager.showFloatingPreview.toggle()
    }

    @objc private func toggleScreenshotNoShadowAction() {
        screenshotManager.omitWindowShadow.toggle()
    }

    @objc private func toggleClosedDisplaySleepAction() {
        sleepManager.toggle()
    }

    @objc private func openClosedDisplaySettingsAction() {
        sleepManager.openSettings()
    }

    @objc private func lockScreenAndKeepAwakeAction() {
        sleepManager.lockScreenAndKeepAwake()
    }

    @objc private func selectSleepDurationAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Int,
              let duration = SleepKeepAwakeDuration(rawValue: raw) else { return }
        sleepManager.setSessionDuration(duration)
    }

    @objc private func toggleSleepHelperAction() {
        Task {
            if sleepManager.hasPasswordlessHelper {
                await sleepManager.removePasswordlessHelper()
            } else {
                await sleepManager.installPasswordlessHelper()
            }
        }
    }

    @objc private func selectSleepBatteryGuardAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Int,
              let threshold = LowBatteryGuardThreshold(rawValue: raw) else { return }
        sleepManager.lowBatteryGuard = threshold
    }

    @objc private func toggleSleepRestoreOnUnplugAction() {
        sleepManager.restoreOnACUnplug.toggle()
    }

    @objc private func toggleSleepPreventDisplayAction() {
        sleepManager.preventDisplaySleepWhenOpen.toggle()
    }

    @objc private func toggleSleepRestoreOnQuitAction() {
        sleepManager.restoreOnQuit.toggle()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
