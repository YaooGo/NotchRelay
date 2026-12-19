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

    private let windowOptions = ["5h", "24h"]

    private var activeAgent: AgentKind {
        if let sessionAgent = bridge.report?.activeSession?.agent,
           availableAgents.contains(where: { $0.agent == sessionAgent }) {
            return sessionAgent
        }
        return availableAgents.first?.agent ?? .agy
    }

    private var availableAgents: [UsageSummary] {
        (bridge.report?.agents ?? []).filter(\.available)
    }

    private var gaugeEntries: [GaugeEntry] {
        GaugeEntry.build(from: availableAgents, windowLabel: bridge.windowDuration)
    }

    private var headlinePercent: Double? {
        guard let active = availableAgents.first(where: { $0.agent == activeAgent }) ?? availableAgents.first else {
            return nil
        }
        return active.rateLimitPrimary?.usedPercent ?? active.budgetUsedPercent
    }

    var body: some View {
        Group {
            switch controller.layoutMode {
            case .dynamicIsland:
                dynamicIslandModeView
            case .horizontal:
                horizontalDockModeView
            case .vertical:
                verticalDockModeView
            }
        }
        .onPreferenceChange(HUDContentSizeKey.self) { size in
            guard size.width > 40, size.height > 40 else { return }
            Task { @MainActor in
                controller.updateMeasuredSize(size)
            }
        }
    }

    // MARK: - Mode 1: Floating Dynamic Island Pill + Apple Metaball Water-Drop Reveal

    private var dynamicIslandModeView: some View {
        let p = min(max(controller.dropletProgress, 0), 1)
        let cardScaleX = 0.22 + 0.78 * p
        let cardScaleY = 0.20 + 0.80 * p
        let cardOffsetY = -(1.0 - p) * 38.0
        let cardOpacity = Double(min(max((p - 0.16) / 0.56, 0), 1))
        let cardBlur = (1.0 - p) * 7.0

        return ZStack(alignment: .top) {
            // 1. Real Apple-style metaball liquid bridge stretching from the hardware pill.
            LiquidDropletMetaballLayer(
                progress: controller.dropletProgress,
                cutout: controller.cutout,
                colorScheme: colorScheme
            )

            // 2. Liquid Glass card emerging from the water droplet below the Dynamic Island pill.
            if controller.isExpanded || controller.dropletProgress > 0.02 {
                horizontalGlassCard(isIslandCard: true)
                    .padding(.top, controller.cutout.expandedCardTopY)
                    .scaleEffect(x: cardScaleX, y: cardScaleY, anchor: .top)
                    .offset(y: cardOffsetY)
                    .opacity(cardOpacity)
                    .blur(radius: cardBlur)
                    .allowsHitTesting(controller.isExpanded)
                    .shadow(
                        color: colorScheme == .dark
                            ? Color.black.opacity(0.32 * cardOpacity)
                            : ThemePalette.skyBlue.opacity(0.18 * cardOpacity),
                        radius: 22,
                        y: 12
                    )
            }

            // 3. Hardware-aligned floating pill trigger (always clickable / hoverable).
            DynamicIslandPillTrigger(
                cutout: controller.cutout,
                activeAgent: activeAgent,
                headlinePercent: headlinePercent,
                isExpanded: controller.isExpanded,
                isHovering: controller.isHoveringPill
            ) {
                controller.toggleExpanded()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onHover { hovering in
            controller.handleHover(hovering)
        }
    }

    // MARK: - Mode 2: Standalone Horizontal Liquid Glass Capsule (Image #1 Style)

    private var horizontalDockModeView: some View {
        ZStack(alignment: .top) {
            horizontalGlassCard(isIslandCard: false)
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

    private func horizontalGlassCard(isIslandCard: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top bar
            HStack(spacing: 8) {
                // Brand gem + title / workspace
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
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                controller.isHoveringWorkspace ? ThemePalette.chipFill(colorScheme) : Color.clear,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .onHover { controller.isHoveringWorkspace = $0 }
                        .help("Click to open workspace in Finder · ⌥Click to copy path")
                    }
                }

                Spacer(minLength: 6)

                windowSwitcher
                modeQuickButtons(current: isIslandCard ? .dynamicIsland : .horizontal)

                if isIslandCard {
                    iconChipButton(
                        systemName: controller.isPinned ? "pin.fill" : "pin",
                        active: controller.isPinned,
                        help: controller.isPinned ? "Unpin Dynamic Island" : "Pin Dynamic Island open"
                    ) {
                        controller.togglePinned()
                    }
                } else {
                    iconChipButton(
                        systemName: controller.showHorizontalHandoff ? "chevron.up" : "chevron.down",
                        active: false,
                        help: controller.showHorizontalHandoff ? "Hide Quick Handoff" : "Show Quick Handoff"
                    ) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            controller.showHorizontalHandoff.toggle()
                        }
                    }
                }

                iconChipButton(
                    systemName: bridge.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise",
                    active: false,
                    help: "Refresh usage"
                ) {
                    Task { await bridge.refresh() }
                }
            }

            if let error = bridge.lastError {
                Text(error)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ThemePalette.hotPink)
                    .lineLimit(2)
            }

            // Individual Brand-Icon Circular Progress Rings (Image #1 layout)
            if !gaugeEntries.isEmpty {
                HStack(spacing: 10) {
                    ForEach(gaugeEntries) { entry in
                        HorizontalGaugeTile(
                            entry: entry,
                            isSelected: controller.selectedAgent == entry.agent,
                            isHovered: controller.hoveredTileID == entry.id,
                            onHoverChange: { inside in
                                controller.hoveredTileID = inside ? entry.id : (controller.hoveredTileID == entry.id ? nil : controller.hoveredTileID)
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
                    Text("Loading local subscriptions…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                VStack(spacing: 4) {
                    Text("No active local subscriptions detected")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    Text("Use Antigravity, Codex CLI, or Claude Code locally — or toggle Demo Mode.")
                        .font(.system(size: 10))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }

            // Optional inline detail strip when a user clicks a ring tile
            if let sel = controller.selectedAgent,
               let summary = availableAgents.first(where: { $0.agent == sel }) {
                HStack(spacing: 10) {
                    Text(summary.displayName)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    Text("\(Formatters.tokens(summary.tokens.totalTokens)) tok · \(summary.sessionCount) sess")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))

                    Spacer()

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

            // Quick Handoff footer
            if isIslandCard || controller.showHorizontalHandoff {
                Divider()
                    .overlay(ThemePalette.divider(colorScheme))

                HandoffActionsView(bridge: bridge, compact: false)
            }

            if let toast = bridge.toastMessage {
                toastBanner(toast)
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 16)
        .frame(minWidth: 420)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            ZStack {
                LiquidGlassSurface(cornerRadius: 28)
                if !isIslandCard {
                    WindowDragArea()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: HUDContentSizeKey.self, value: geo.size)
            }
        )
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
            // Subtle top drag handle
            Capsule()
                .fill(ThemePalette.tertiaryText(colorScheme))
                .frame(width: 28, height: 3)
                .padding(.top, 2)
                .padding(.bottom, 2)

            if !availableAgents.isEmpty {
                ForEach(availableAgents) { summary in
                    VerticalDockRow(
                        summary: summary,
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

            // Compact bottom controls (switch to Horizontal / Dynamic Island / Refresh)
            HStack(spacing: 6) {
                iconChipButton(
                    systemName: HUDLayoutMode.horizontal.systemImage,
                    active: false,
                    help: "Switch to Horizontal Glass Bar"
                ) {
                    controller.setLayoutMode(.horizontal)
                }

                iconChipButton(
                    systemName: HUDLayoutMode.dynamicIsland.systemImage,
                    active: false,
                    help: "Dock into Dynamic Island"
                ) {
                    controller.setLayoutMode(.dynamicIsland)
                }

                iconChipButton(
                    systemName: bridge.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise",
                    active: false,
                    help: "Refresh usage"
                ) {
                    Task { await bridge.refresh() }
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background {
            ZStack {
                LiquidGlassSurface(cornerRadius: 26)
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: - Shared Controls

    private var windowSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(windowOptions, id: \.self) { option in
                let selected = bridge.windowDuration == option
                Button {
                    guard bridge.windowDuration != option else { return }
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        bridge.windowDuration = option
                    }
                } label: {
                    Text(option)
                        .font(.system(size: 9.5, weight: selected ? .bold : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            selected ? ThemePalette.skyBlue : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
        .help("Switch rolling usage window (5h / 24h)")
    }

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
                }
                .buttonStyle(.plain)
                .help("Layout: \(mode.title)")
            }
        }
        .padding(2)
        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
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
