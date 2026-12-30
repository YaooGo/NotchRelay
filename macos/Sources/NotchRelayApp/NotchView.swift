import AppKit
import SwiftUI

private struct HUDContentSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

struct NotchView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: NotchWindowController
    @ObservedObject var bridge: CoreBridge
    @ObservedObject private var i18n = LanguageManager.shared

    private var screenshotHelpText: String {
        if let label = bridge.screenshotShortcutLabel, !label.isEmpty {
            return i18n.fmt(.screenshotButtonHelpFmt, label)
        }
        return i18n.t(.screenshotButtonHelp)
    }

    private func triggerScreenshotOrSettings() {
        if NSEvent.modifierFlags.contains(.option) {
            bridge.onOpenScreenshotSettings?()
        } else {
            bridge.onTriggerScreenshot?()
        }
    }

    private var closedDisplayHelpText: String {
        if bridge.isClosedDisplayAwake {
            if let rem = bridge.closedDisplayRemainingLabel {
                return i18n.fmt(.sleepButtonHelpOnTimedFmt, rem)
            }
            return i18n.t(.sleepButtonHelpOn)
        }
        return i18n.t(.sleepButtonHelpOff)
    }

    private func triggerClosedDisplayOrSettings() {
        if NSEvent.modifierFlags.contains(.option) {
            bridge.onOpenClosedDisplaySettings?()
        } else {
            bridge.onToggleClosedDisplaySleep?()
        }
    }

    @ViewBuilder
    private var closedDisplayContextMenuItems: some View {
        Button(bridge.isClosedDisplayAwake ? i18n.t(.sleepTurnOffBtn) : i18n.t(.sleepTurnOnBtn)) {
            bridge.onToggleClosedDisplaySleep?()
        }
        Button(i18n.t(.menuSleepLockAndKeepAwake)) {
            bridge.onLockScreenAndKeepAwake?()
        }
        Divider()
        ForEach(SleepKeepAwakeDuration.allCases) { duration in
            Button(duration.title) {
                bridge.onSetClosedDisplayDuration?(duration)
            }
        }
        Divider()
        Button(i18n.t(.menuSleepSettings)) {
            bridge.onOpenClosedDisplaySettings?()
        }
    }

    private var activeAgent: AgentKind {
        bridge.resolvedIslandAgent(from: availableAgents)
    }

    private var availableAgents: [UsageSummary] {
        (bridge.report?.agents ?? []).filter(\.hasActiveQuota)
    }

    private var activeSummary: UsageSummary? {
        availableAgents.first(where: { $0.agent == activeAgent }) ?? availableAgents.first
    }

    private var gaugeEntries: [GaugeEntry] {
        GaugeEntry.build(
            from: availableAgents,
            windowLabel: bridge.windowDuration,
            displayMode: bridge.quotaDisplayMode
        )
    }

    var body: some View {
        Group {
            if controller.dropletTransition != .none {
                nativeDropletTransitionView
            } else {
                switch controller.layoutMode {
                case .dynamicIsland:
                    dynamicIslandModeView
                case .horizontal:
                    horizontalDockModeView
                case .vertical:
                    verticalDockModeView
                }
            }
        }
        .onPreferenceChange(HUDContentSizeKey.self) { size in
            guard size.width > 40, size.height > 40 else { return }
            guard controller.dropletTransition == .none else { return }
            Task { @MainActor in
                controller.updateMeasuredSize(size)
            }
        }
    }

    // MARK: - Native Dynamic Island <-> Horizontal Glass Bar 120Hz Single-Body Fluid Morph

    private var nativeDropletTransitionView: some View {
        TimelineView(.animation(paused: !controller.isAnimatingDroplet)) { timeline in
            let p = controller.currentDropletProgress(at: timeline.date)
            let cutout = controller.cutout
            let targetTopY = controller.dropletCardEndTopY
            let cardW = max(controller.measuredCardSize.width, 460)
            let cardH = max(controller.measuredCardSize.height, 210)

            // Single unified Apple Dynamic Island morph — ONE real Liquid Glass card emerging
            // directly from the center of the hardware pill (no second overlay blob, no stray
            // anchor halo, no ghost card drifting into the menu bar).
            let startScaleX = min(max((cutout.compactPillWidth * 0.72) / cardW, 0.22), 0.38)
            let startScaleY = min(max((cutout.pillHeight * 0.90) / cardH, 0.12), 0.22)

            // Smooth volume-conserving progression: vertical drop glides cleanly while width blooms,
            // finishing with a crisp, subtle Apple spring settle.
            let posT = p
            let widthT = min(max(pow(p, 1.12), 0), 1)
            let heightT = min(max(pow(p, 0.88), 0), 1)
            let settlePhase = max(0, (p - 0.62) / 0.38)
            let springOvershoot = sin(settlePhase * .pi) * exp(-2.8 * settlePhase) * 0.014

            let scaleX = (startScaleX + (1.0 - startScaleX) * widthT) * (1.0 + springOvershoot)
            let scaleY = (startScaleY + (1.0 - startScaleY) * heightT) * (1.0 - springOvershoot * 0.5)

            // Travel from right inside the black Dynamic Island pill down to exact resting targetTopY.
            let startTopY = cutout.pillTopInset + 2.0
            let travelY = -(targetTopY - startTopY) * (1.0 - posT)

            // Quick clean fade at the very edge of the pill so it emerges seamlessly from behind black.
            let cardOpacity = Double(min(max((p - 0.02) / 0.20, 0), 1))

            ZStack(alignment: .top) {
                horizontalGlassCard
                    .scaleEffect(x: scaleX, y: scaleY, anchor: .top)
                    .offset(y: travelY)
                    .opacity(cardOpacity)
                    .allowsHitTesting(false)
                    .shadow(
                        color: colorScheme == .dark
                            ? Color.black.opacity(0.32 * cardOpacity)
                            : ThemePalette.skyBlue.opacity(0.16 * cardOpacity),
                        radius: 20,
                        y: 10
                    )
                    // IMPORTANT: `.padding(.top, targetTopY)` MUST sit OUTSIDE `.scaleEffect` so
                    // scaling around `.top` anchors at the card's actual top edge, not y=0!
                    .padding(.top, targetTopY)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: - Mode 1: Floating Dynamic Island Pill + Silky 120Hz Gradient Liquid Droplet

    private var dynamicIslandModeView: some View {
        TimelineView(.animation(paused: !controller.isAnimatingDroplet)) { timeline in
            let p = controller.currentDropletProgress(at: timeline.date)
            let cutout = controller.cutout
            let cardW = max(controller.measuredCardSize.width, 452)
            let cardH = max(controller.measuredCardSize.height, 210)

            let startScaleX = min(max((cutout.compactPillWidth * 0.72) / cardW, 0.22), 0.38)
            let startScaleY = min(max((cutout.pillHeight * 0.90) / cardH, 0.12), 0.22)
            let widthT = min(max(pow(p, 1.12), 0), 1)
            let heightT = min(max(pow(p, 0.88), 0), 1)
            let settlePhase = max(0, (p - 0.62) / 0.38)
            let springOvershoot = sin(settlePhase * .pi) * exp(-2.8 * settlePhase) * 0.014

            let cardScaleX = (startScaleX + (1.0 - startScaleX) * widthT) * (1.0 + springOvershoot)
            let cardScaleY = (startScaleY + (1.0 - startScaleY) * heightT) * (1.0 - springOvershoot * 0.5)
            let startTopY = cutout.pillTopInset + 2.0
            let cardOffsetY = -(cutout.expandedCardTopY - startTopY) * (1.0 - p)
            let cardOpacity = Double(min(max((p - 0.02) / 0.20, 0), 1))

            let pillStretch = sin(min(p * 1.4, 1.0) * .pi) * 0.04
            let pillHoverScale: CGFloat = (!controller.isExpanded && controller.isHoveringPill) ? 1.025 : 1.0

            ZStack(alignment: .top) {
                // Single unified Liquid Glass card blooming directly out of the black Dynamic Island pill.
                if p > 0.01 || controller.isExpanded {
                    dynamicIslandGlassCard
                        .scaleEffect(x: cardScaleX, y: cardScaleY, anchor: .top)
                        .offset(y: cardOffsetY)
                        .opacity(cardOpacity)
                        .allowsHitTesting(controller.isExpanded && p > 0.72)
                        .shadow(
                            color: colorScheme == .dark
                                ? Color.black.opacity(0.32 * cardOpacity)
                                : ThemePalette.skyBlue.opacity(0.18 * cardOpacity),
                            radius: 22,
                            y: 11
                        )
                        .padding(.top, cutout.expandedCardTopY)
                }

                // Top: Solid #000000 compact Dynamic Island pill (or flush top-edge classic MacBook notch).
                ZStack {
                    if cutout.kind == .classicNotch {
                        ClassicNotchShape()
                            .fill(Color.black)
                            .overlay(
                                ClassicNotchEdgeStroke()
                                    .stroke(
                                        ThemePalette.iceWhite.opacity(controller.isHoveringPill ? 0.22 : 0.0),
                                        lineWidth: 0.7
                                    )
                            )
                    } else {
                        Capsule(style: .continuous)
                            .fill(Color.black)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        ThemePalette.iceWhite.opacity(controller.isHoveringPill ? 0.22 : 0.08),
                                        lineWidth: 0.6
                                    )
                            )
                    }

                    DynamicIslandCompactContent(
                        cutout: cutout,
                        activeSummary: activeSummary,
                        availableSummaries: availableAgents,
                        fallbackAgent: activeAgent,
                        displayMode: bridge.quotaDisplayMode
                    )
                }
                .frame(width: cutout.compactPillWidth, height: cutout.pillHeight)
                .contentShape(Rectangle())
                .scaleEffect(
                    x: cutout.kind == .classicNotch ? 1.0 : (pillHoverScale - pillStretch * 0.35),
                    y: cutout.kind == .classicNotch ? (1.0 + pillStretch * 0.5) : (pillHoverScale + pillStretch),
                    anchor: .top
                )
                .shadow(
                    color: Color.black.opacity(cutout.kind == .classicNotch ? 0.16 : 0.24),
                    radius: cutout.kind == .classicNotch ? 4 : 6,
                    y: 2
                )
                .padding(.top, cutout.pillTopInset)
                .onHover { hovering in
                    controller.isHoveringPill = hovering
                }
                .onTapGesture {
                    controller.toggleExpanded()
                }
                .help(controller.isExpanded ? "Click Dynamic Island to pull back in" : "Click Dynamic Island to open")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var dynamicIslandGlassCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header inside the Liquid Glass card below the black pill
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [ThemePalette.skyBlue, ThemePalette.hotPink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 8, height: 8)
                        .shadow(color: ThemePalette.skyBlue.opacity(0.65), radius: 4)

                    Text("NotchRelay")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    if bridge.demoMode {
                        Text("DEMO")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ThemePalette.iceWhite)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(ThemePalette.hotPink.opacity(0.90), in: Capsule())
                    } else if let active = bridge.report?.activeSession, let ws = active.workspace, !ws.isEmpty {
                        Button {
                            let optionPressed = NSEvent.modifierFlags.contains(.option)
                            bridge.openWorkspace(ws, copyOnly: optionPressed)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(ThemePalette.skyBlue)
                                Text(Formatters.shortWorkspace(ws))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                controller.isHoveringWorkspace ? ThemePalette.chipFill(colorScheme) : Color.clear,
                                in: Capsule()
                            )
                            .frame(maxWidth: 128, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .onHover { controller.isHoveringWorkspace = $0 }
                        .help("\(ws)\nClick to open workspace in Finder · ⌥Click to copy path")
                    }
                }

                Spacer(minLength: 6)

                modeQuickButtons(current: .dynamicIsland)

                sleepChipButton

                iconChipButton(
                    systemName: "camera.viewfinder",
                    active: false,
                    help: screenshotHelpText
                ) {
                    triggerScreenshotOrSettings()
                }
                .contextMenu {
                    Button(i18n.t(.menuScreenshot)) { bridge.onTriggerScreenshot?() }
                    Button(i18n.t(.menuScreenshotChooseShortcut)) { bridge.onOpenScreenshotSettings?() }
                }

                iconChipButton(
                    systemName: "link",
                    active: false,
                    help: "Connections & Accounts"
                ) {
                    bridge.onOpenConnections?()
                }

                iconChipButton(
                    systemName: controller.isPinned ? "pin.fill" : "pin",
                    active: controller.isPinned,
                    help: controller.isPinned ? "Unpin Dynamic Island" : "Pin open (disable click-outside close)"
                ) {
                    controller.togglePinned()
                }

                iconChipButton(
                    systemName: "xmark",
                    active: false,
                    help: "Close & retract into Dynamic Island"
                ) {
                    controller.collapse()
                }
            }

            if bridge.isClosedDisplayAwake {
                closedDisplayActiveStrip
            }

            sharedGaugeSection

            Divider()
                .overlay(ThemePalette.divider(colorScheme))

            HandoffActionsView(bridge: bridge, compact: false, preferredSource: controller.selectedAgent)

            if let toast = bridge.toastMessage {
                toastBanner(toast)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(minWidth: 452)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            LiquidGlassSurface(cornerRadius: 22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: HUDContentSizeKey.self, value: geo.size)
            }
        )
    }

    // MARK: - Mode 2: Standalone Horizontal Liquid Glass Capsule (Image #1 Style)

    private var horizontalDockModeView: some View {
        ZStack(alignment: .top) {
            horizontalGlassCard
                .shadow(
                    color: colorScheme == .dark
                        ? Color.black.opacity(0.30)
                        : ThemePalette.skyBlue.opacity(0.16),
                    radius: 20,
                    y: 10
                )
                .padding(controller.shadowPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var horizontalGlassCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [ThemePalette.skyBlue, ThemePalette.hotPink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 8, height: 8)
                        .shadow(color: ThemePalette.skyBlue.opacity(0.65), radius: 4)

                    Text("NotchRelay")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    if bridge.demoMode {
                        Text("DEMO")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ThemePalette.iceWhite)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(ThemePalette.hotPink.opacity(0.90), in: Capsule())
                    }

                    if let active = bridge.report?.activeSession, let ws = active.workspace, !ws.isEmpty {
                        Button {
                            let optionPressed = NSEvent.modifierFlags.contains(.option)
                            bridge.openWorkspace(ws, copyOnly: optionPressed)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(ThemePalette.skyBlue)
                                Text(Formatters.shortWorkspace(ws))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                controller.isHoveringWorkspace ? ThemePalette.chipFill(colorScheme) : Color.clear,
                                in: Capsule()
                            )
                            .frame(maxWidth: 128, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .onHover { controller.isHoveringWorkspace = $0 }
                        .help("\(ws)\nClick to open workspace in Finder · ⌥Click to copy path")
                    }
                }

                Spacer(minLength: 6)

                modeQuickButtons(current: .horizontal)

                sleepChipButton

                iconChipButton(
                    systemName: "camera.viewfinder",
                    active: false,
                    help: screenshotHelpText
                ) {
                    triggerScreenshotOrSettings()
                }
                .contextMenu {
                    Button(i18n.t(.menuScreenshot)) { bridge.onTriggerScreenshot?() }
                    Button(i18n.t(.menuScreenshotChooseShortcut)) { bridge.onOpenScreenshotSettings?() }
                }

                iconChipButton(
                    systemName: "link",
                    active: false,
                    help: "Connections & Accounts"
                ) {
                    bridge.onOpenConnections?()
                }

                iconChipButton(
                    systemName: controller.showHorizontalHandoff ? "chevron.up" : "chevron.down",
                    active: false,
                    help: controller.showHorizontalHandoff ? "Hide Quick Handoff" : "Show Quick Handoff"
                ) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        controller.showHorizontalHandoff.toggle()
                    }
                }

                iconChipButton(
                    systemName: bridge.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise",
                    active: false,
                    help: "Force refresh live quotas"
                ) {
                    Task { await bridge.refresh(forceRefresh: true) }
                }

                iconChipButton(
                    systemName: "xmark",
                    active: false,
                    help: "Close & retract into Dynamic Island"
                ) {
                    controller.setLayoutMode(.dynamicIsland)
                }
            }

            if bridge.isClosedDisplayAwake {
                closedDisplayActiveStrip
            }

            sharedGaugeSection

            if controller.showHorizontalHandoff {
                Divider()
                    .overlay(ThemePalette.divider(colorScheme))

                HandoffActionsView(bridge: bridge, compact: false, preferredSource: controller.selectedAgent)
            }

            if let toast = bridge.toastMessage {
                toastBanner(toast)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(minWidth: 420)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            ZStack {
                LiquidGlassSurface(cornerRadius: 22)
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: HUDContentSizeKey.self, value: geo.size)
            }
        )
    }

    @ViewBuilder
    private var sharedGaugeSection: some View {
        if let error = bridge.lastError {
            Text(error)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ThemePalette.hotPink)
                .lineLimit(2)
        }

        if !gaugeEntries.isEmpty {
            HStack(spacing: 10) {
                ForEach(gaugeEntries) { entry in
                    HorizontalGaugeTile(
                        entry: entry,
                        isSelected: controller.selectedAgent == entry.agent,
                        isHovered: controller.hoveredTileID == entry.id,
                        isIslandPinned: bridge.pinnedIslandAgent == entry.agent,
                        showPinControl: availableAgents.count > 1,
                        onHoverChange: { inside in
                            controller.hoveredTileID = inside ? entry.id : (controller.hoveredTileID == entry.id ? nil : controller.hoveredTileID)
                        },
                        onToggleIslandPin: {
                            bridge.togglePinnedIslandAgent(entry.agent)
                        }
                    ) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                            if controller.selectedAgent == entry.agent {
                                controller.selectedAgent = nil
                            } else {
                                controller.selectedAgent = entry.agent
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        } else if bridge.report == nil {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(i18n.t(.loadingSubs))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            VStack(spacing: 6) {
                Text(i18n.t(.noAgentsTitle))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                Text(i18n.t(.noAgentsSub))
                    .font(.system(size: 10))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                Button {
                    bridge.onOpenConnections?()
                } label: {
                    Text(i18n.t(.connectAgentsBtn))
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.iceWhite)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(ThemePalette.skyBlue, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }

        if let sel = controller.selectedAgent,
           let summary = availableAgents.first(where: { $0.agent == sel }) {
            HStack(spacing: 8) {
                Text(summary.displayName)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))

                Text(summary.sourceBadgeLabel)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(summary.isLiveQuota ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.secondaryText(colorScheme))
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(
                        (summary.isLiveQuota ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.skyBlue).opacity(0.14),
                        in: Capsule()
                    )

                if let acct = summary.accountLabel, !acct.isEmpty {
                    Text(acct)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .lineLimit(1)
                } else {
                    Text("\(Formatters.tokens(summary.tokens.totalTokens)) tok · \(summary.sessionCount) sess")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }

                Spacer()

                if availableAgents.count > 1 {
                    let isPinned = bridge.pinnedIslandAgent == summary.agent
                    Button {
                        bridge.togglePinnedIslandAgent(summary.agent)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(isPinned ? i18n.t(.pinnedIsland) : i18n.t(.pinToIsland))
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(isPinned ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme).opacity(0.86))
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(
                            isPinned ? ThemePalette.skyBlue : ThemePalette.chipFill(colorScheme),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isPinned ? ThemePalette.skyHighlight.opacity(0.6) : ThemePalette.chipBorder(colorScheme),
                                lineWidth: 0.6
                            )
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(
                        isPinned
                            ? "Pinned to collapsed Dynamic Island — click to return to Auto"
                            : "Show \(summary.agent.shortLabel) in collapsed Dynamic Island"
                    )
                }

                if let cost = summary.tokens.costUSD, cost > 0 {
                    Text(String(format: "$%.3f", cost))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ThemePalette.hotPink)
                } else if let model = summary.latestSession?.model {
                    Text(model)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.skyBlue)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    // MARK: - Mode 3: Vertical Liquid Glass Dock + Auto-Side Detail Card (Image #2 Style)

    private var verticalDockModeView: some View {
        let selectedSummary = controller.selectedAgent.flatMap { kind in
            availableAgents.first(where: { $0.agent == kind })
        }

        return HStack(alignment: .top, spacing: controller.verticalGap) {
            if controller.dockOnRightSide, let summary = selectedSummary {
                AgentDetailInspectorCard(
                    summary: summary,
                    bridge: bridge,
                    onSwitchMode: { controller.setLayoutMode($0) },
                    onClose: { controller.closeVerticalInspector() }
                )
                .frame(width: controller.verticalInspectorWidth)
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.32) : ThemePalette.skyBlue.opacity(0.16),
                    radius: 20,
                    y: 10
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            verticalDockRail
                .frame(width: controller.verticalDockWidth)
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.30) : ThemePalette.skyBlue.opacity(0.16),
                    radius: 18,
                    y: 9
                )

            if !controller.dockOnRightSide, let summary = selectedSummary {
                AgentDetailInspectorCard(
                    summary: summary,
                    bridge: bridge,
                    onSwitchMode: { controller.setLayoutMode($0) },
                    onClose: { controller.closeVerticalInspector() }
                )
                .frame(width: controller.verticalInspectorWidth)
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.32) : ThemePalette.skyBlue.opacity(0.16),
                    radius: 20,
                    y: 10
                )
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: HUDContentSizeKey.self, value: geo.size)
            }
        )
        .padding(controller.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(response: 0.34, dampingFraction: 0.80), value: controller.selectedAgent)
    }

    private var verticalDockRail: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(ThemePalette.tertiaryText(colorScheme))
                .frame(width: 28, height: 3)
                .padding(.top, 2)
                .padding(.bottom, 2)

            if !availableAgents.isEmpty {
                ForEach(availableAgents) { summary in
                    VerticalDockRow(
                        summary: summary,
                        displayMode: bridge.quotaDisplayMode,
                        isSelected: controller.selectedAgent == summary.agent,
                        isHovered: controller.hoveredTileID == summary.id,
                        onHoverChange: { inside in
                            controller.hoveredTileID = inside ? summary.id : (controller.hoveredTileID == summary.id ? nil : controller.hoveredTileID)
                        }
                    ) {
                        controller.toggleVerticalAgent(summary.agent)
                    }
                }
            } else if bridge.report == nil {
                ProgressView()
                    .controlSize(.small)
                    .padding(.vertical, 18)
            } else {
                Text("None")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .padding(.vertical, 14)
            }

            Divider()
                .overlay(ThemePalette.divider(colorScheme))
                .padding(.horizontal, 4)

            HStack(spacing: 4) {
                sleepChipButton

                iconChipButton(
                    systemName: "camera.viewfinder",
                    active: false,
                    help: screenshotHelpText
                ) {
                    triggerScreenshotOrSettings()
                }
                .contextMenu {
                    Button(i18n.t(.menuScreenshot)) { bridge.onTriggerScreenshot?() }
                    Button(i18n.t(.menuScreenshotChooseShortcut)) { bridge.onOpenScreenshotSettings?() }
                }

                iconChipButton(
                    systemName: HUDLayoutMode.horizontal.systemImage,
                    active: false,
                    help: "Switch to Horizontal Glass Bar"
                ) {
                    controller.setLayoutMode(.horizontal)
                }

                iconChipButton(
                    systemName: "xmark",
                    active: false,
                    help: "Close & retract into Dynamic Island"
                ) {
                    controller.setLayoutMode(.dynamicIsland)
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background {
            ZStack {
                LiquidGlassSurface(cornerRadius: 20)
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Shared Controls

    private func modeQuickButtons(current: HUDLayoutMode) -> some View {
        HStack(spacing: 2) {
            ForEach(HUDLayoutMode.allCases) { mode in
                let selected = current == mode
                Button {
                    controller.setLayoutMode(mode)
                } label: {
                    Image(systemName: mode.systemImage)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(selected ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                        .frame(width: 22, height: 19)
                        .background(
                            selected
                                ? LinearGradient(
                                    colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.85)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : LinearGradient(colors: [.clear, .clear], startPoint: .leading, endPoint: .trailing),
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Layout: \(mode.title)")
            }
        }
        .padding(2)
        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
    }

    private var sleepChipButton: some View {
        let active = bridge.isClosedDisplayAwake
        let emerald = Color(red: 0.16, green: 0.80, blue: 0.56)
        return Button {
            triggerClosedDisplayOrSettings()
        } label: {
            Image(systemName: active ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme).opacity(0.80))
                .frame(width: 23, height: 23)
                .background(
                    active ? emerald : ThemePalette.chipFill(colorScheme),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(
                        active ? emerald.opacity(0.75) : ThemePalette.chipBorder(colorScheme),
                        lineWidth: 0.65
                    )
                )
                .shadow(color: active ? emerald.opacity(0.40) : .clear, radius: 5, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(bridge.isClosedDisplayBusy)
        .help(closedDisplayHelpText)
        .contextMenu {
            closedDisplayContextMenuItems
        }
    }

    private var closedDisplayActiveStrip: some View {
        let emerald = Color(red: 0.16, green: 0.80, blue: 0.56)
        return HStack(spacing: 7) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(emerald)

            if let rem = bridge.closedDisplayRemainingLabel {
                Text(i18n.fmt(.sleepBannerActiveTimedFmt, rem))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)
            } else {
                Text(i18n.t(.sleepBannerActive))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)
            }

            Text(i18n.t(.sleepBannerLockSafeHint))
                .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                .foregroundStyle(ThemePalette.skyBlue)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                .lineLimit(1)

            if let bat = bridge.closedDisplayBatteryPercent, !bridge.closedDisplayOnAC {
                HStack(spacing: 2.5) {
                    Image(systemName: "battery.75")
                        .font(.system(size: 9, weight: .semibold))
                    Text("\(bat)%")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
            }

            Spacer(minLength: 4)

            Button {
                bridge.onLockScreenAndKeepAwake?()
            } label: {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.skyBlue)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(bridge.isClosedDisplayBusy)
            .help(i18n.t(.sleepLockScreenHelp))

            Button {
                bridge.onOpenClosedDisplaySettings?()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(i18n.t(.menuSleepSettings))

            Button {
                bridge.onToggleClosedDisplaySleep?()
            } label: {
                Text(i18n.t(.sleepBannerTurnOff))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.iceWhite)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(emerald, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(bridge.isClosedDisplayBusy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(emerald.opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(emerald.opacity(0.36), lineWidth: 0.7)
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func iconChipButton(
        systemName: String,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme).opacity(0.80))
                .frame(width: 23, height: 23)
                .background(
                    active ? ThemePalette.skyBlue : ThemePalette.chipFill(colorScheme),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(ThemePalette.skyBlue)
            Text(message)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemePalette.skyBlue.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(ThemePalette.skyBlue.opacity(0.35), lineWidth: 0.7)
        )
    }
}
