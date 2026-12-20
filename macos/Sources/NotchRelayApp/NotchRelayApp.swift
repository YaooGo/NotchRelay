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
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var tuckMenuItem: NSMenuItem?
    private var launchTerminalMenuItem: NSMenuItem?
    private var showRemainingMenuItem: NSMenuItem?
    private var layoutMenuItems: [HUDLayoutMode: NSMenuItem] = [:]
    private var skyMenuItems: [CircadianPreset: NSMenuItem] = [:]
    private var islandAutoMenuItem: NSMenuItem?
    private var islandAgentMenuItems: [AgentKind: NSMenuItem] = [:]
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

        let menu = NSMenu()
        menu.delegate = self
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.3.0"
        menu.addItem(withTitle: "NotchRelay v\(appVersion)", action: nil, keyEquivalent: "")

        let connectionsItem = NSMenuItem(title: "Connections & Accounts…", action: #selector(openConnectionsAction), keyEquivalent: ",")
        connectionsItem.target = self
        menu.addItem(connectionsItem)

        let guideItem = NSMenuItem(title: "Quick Start Guide…", action: #selector(openQuickStartGuideAction), keyEquivalent: "?")
        guideItem.target = self
        menu.addItem(guideItem)

        let showRemainingItem = NSMenuItem(title: "Show Remaining Quota (%)", action: #selector(toggleQuotaDisplayModeAction), keyEquivalent: "")
        showRemainingItem.target = self
        menu.addItem(showRemainingItem)
        self.showRemainingMenuItem = showRemainingItem

        // Circadian Sky Atmosphere Submenu
        let skyRootItem = NSMenuItem(title: "Sky Atmosphere", action: nil, keyEquivalent: "")
        let skySubmenu = NSMenu(title: "Sky Atmosphere")
        for preset in CircadianPreset.allCases {
            let item = NSMenuItem(title: preset.menuTitle, action: #selector(selectSkyPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            skySubmenu.addItem(item)
            skyMenuItems[preset] = item
        }
        skyRootItem.submenu = skySubmenu
        menu.addItem(skyRootItem)

        // Collapsed Dynamic Island Gauge Submenu
        let islandGaugeRoot = NSMenuItem(title: "Dynamic Island Gauge", action: nil, keyEquivalent: "")
        let islandGaugeSubmenu = NSMenu(title: "Dynamic Island Gauge")
        let autoGaugeItem = NSMenuItem(title: "Auto (Follow Active)", action: #selector(selectIslandAgentAction(_:)), keyEquivalent: "")
        autoGaugeItem.target = self
        autoGaugeItem.representedObject = ""
        islandGaugeSubmenu.addItem(autoGaugeItem)
        self.islandAutoMenuItem = autoGaugeItem
        islandGaugeSubmenu.addItem(.separator())
        for kind in AgentKind.allCases {
            let agentItem = NSMenuItem(title: kind.displayName, action: #selector(selectIslandAgentAction(_:)), keyEquivalent: "")
            agentItem.target = self
            agentItem.representedObject = kind.rawValue
            islandGaugeSubmenu.addItem(agentItem)
            islandAgentMenuItems[kind] = agentItem
        }
        islandGaugeRoot.submenu = islandGaugeSubmenu
        menu.addItem(islandGaugeRoot)

        menu.addItem(.separator())

        // Layout Mode Switcher
        let islandTitle = NativeDynamicIslandBridge.shared.isSupported
            ? "Dynamic Island (Native macOS)"
            : "Dynamic Island (Water Drop)"
        let islandItem = NSMenuItem(title: islandTitle, action: #selector(selectDynamicIslandAction), keyEquivalent: "1")
        islandItem.target = self
        menu.addItem(islandItem)
        layoutMenuItems[.dynamicIsland] = islandItem

        let horizItem = NSMenuItem(title: "Horizontal Glass Bar", action: #selector(selectHorizontalAction), keyEquivalent: "2")
        horizItem.target = self
        menu.addItem(horizItem)
        layoutMenuItems[.horizontal] = horizItem

        let vertItem = NSMenuItem(title: "Vertical Glass Dock", action: #selector(selectVerticalAction), keyEquivalent: "3")
        vertItem.target = self
        menu.addItem(vertItem)
        layoutMenuItems[.vertical] = vertItem

        menu.addItem(.separator())

        let toggleHUD = NSMenuItem(title: "Show / Hide HUD", action: #selector(toggleHUDAction), keyEquivalent: "h")
        toggleHUD.target = self
        menu.addItem(toggleHUD)

        let tuckHUD = NSMenuItem(title: "Tuck HUD into Menu Bar", action: #selector(toggleTuckAction), keyEquivalent: "t")
        tuckHUD.target = self
        menu.addItem(tuckHUD)
        self.tuckMenuItem = tuckHUD

        let pinHUD = NSMenuItem(title: "Pin / Unpin Dynamic Island", action: #selector(togglePinAction), keyEquivalent: "p")
        pinHUD.target = self
        menu.addItem(pinHUD)

        let resetPos = NSMenuItem(title: "Reset Position", action: #selector(resetPositionAction), keyEquivalent: "0")
        resetPos.target = self
        menu.addItem(resetPos)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "Refresh Usage Now", action: #selector(refreshAction), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let demoItem = NSMenuItem(title: "Toggle Demo Mode", action: #selector(toggleDemoAction), keyEquivalent: "d")
        demoItem.target = self
        menu.addItem(demoItem)

        menu.addItem(.separator())

        let handoffStudioItem = NSMenuItem(title: "Context Handoff Studio…", action: #selector(openHandoffStudioAction), keyEquivalent: "k")
        handoffStudioItem.target = self
        menu.addItem(handoffStudioItem)

        let handoffItem = NSMenuItem(title: "Copy Active Handoff", action: #selector(copyActiveAction), keyEquivalent: "c")
        handoffItem.target = self
        menu.addItem(handoffItem)

        let launchTermItem = NSMenuItem(title: "Launch Handoff in Terminal", action: #selector(toggleLaunchTerminalAction), keyEquivalent: "l")
        launchTermItem.target = self
        menu.addItem(launchTermItem)
        self.launchTerminalMenuItem = launchTermItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit NotchRelay", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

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
                Task { await self.bridge.refresh(forceRefresh: true) }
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
    private static func makeMenuBarIcon() -> NSImage {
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
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "NotchRelay"
        return img
    }

    /// When tucked, the status item shows a compact quota summary for every available
    /// subscription (e.g. "AGY 32% · Codex 66%"); otherwise it stays icon-only.
    private func updateStatusItem(_ report: UsageReport?) {
        guard let button = statusItem?.button else { return }
        button.image = Self.makeMenuBarIcon()
        button.imagePosition = .imageLeading

        guard notchController.isTuckedInMenuBar else {
            button.title = ""
            button.toolTip = "NotchRelay — click to expand HUD, right-click for layouts & menu"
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
        button.toolTip = "NotchRelay is tucked in the menu bar — click to open HUD, right-click for menu"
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
        tuckMenuItem?.state = notchController.isTuckedInMenuBar ? .on : .off
        launchTerminalMenuItem?.state = bridge.launchInTerminal ? .on : .off
        showRemainingMenuItem?.state = bridge.quotaDisplayMode == .remaining ? .on : .off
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

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
