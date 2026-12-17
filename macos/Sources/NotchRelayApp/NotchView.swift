import AppKit
import SwiftUI

private struct HUDExpandedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct NotchView: View {
    @ObservedObject var controller: NotchWindowController
    @ObservedObject var bridge: CoreBridge

    private let windowOptions = ["5h", "24h"]

    private var activeAgent: AgentKind {
        bridge.report?.activeSession?.agent ?? .agy
    }

    private var allAgents: [UsageSummary] {
        bridge.report?.agents ?? []
    }

    private func percent(for agent: AgentKind) -> Double {
        guard let summary = allAgents.first(where: { $0.agent == agent }), summary.available else {
            return 0
        }
        return min(max(summary.budgetUsedPercent, 0), 100)
    }

    private var orbTooltip: String {
        let parts = AgentKind.allCases.map { agent -> String in
            if let summary = allAgents.first(where: { $0.agent == agent }), summary.available {
                return String(format: "%@ %.0f%%", agent.shortLabel, min(max(summary.budgetUsedPercent, 0), 100))
            }
            return "\(agent.shortLabel) –"
        }
        return parts.joined(separator: " · ") + "  (Hover to expand · Drag to move)"
    }
    
    var body: some View {
        ZStack(alignment: .top) {
            if controller.isExpanded {
                expandedGlassCard
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.94, anchor: .top).combined(with: .opacity)
                    ))
            } else {
                collapsedGlassPill
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onHover { hovering in
            controller.handleHover(hovering)
        }
        .onPreferenceChange(HUDExpandedHeightKey.self) { height in
            guard height > 0 else { return }
            Task { @MainActor in
                controller.updateExpandedHeight(height)
            }
        }
    }

    // MARK: - Collapsed orb (Apple Watch concentric triple-ring frosted glass)

    private var collapsedGlassPill: some View {
        let orbSize = controller.collapsedSize.width

        return ZStack {
            // Smoked frosted-glass circle that stays crisp on both white and dark screens.
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: orbSize / 2)
            Color(red: 0.05, green: 0.06, blue: 0.09).opacity(0.54)
            LinearGradient(
                colors: [
                    Color.white.opacity(0.18),
                    Color.clear,
                    Color.black.opacity(0.20)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Concentric rings: Outer = AGY (Blue), Middle = Codex (Emerald), Inner = Claude (Coral).
            concentricRing(
                diameter: 35.5,
                lineWidth: 3.3,
                percent: percent(for: .agy),
                colors: [Color(red: 0.35, green: 0.72, blue: 1.0), Color(red: 0.45, green: 0.88, blue: 0.98)],
                trackColor: Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.20)
            )
            concentricRing(
                diameter: 25.5,
                lineWidth: 3.3,
                percent: percent(for: .codex),
                colors: [Color(red: 0.20, green: 0.84, blue: 0.56), Color(red: 0.42, green: 0.94, blue: 0.74)],
                trackColor: Color(red: 0.20, green: 0.84, blue: 0.56).opacity(0.20)
            )
            concentricRing(
                diameter: 15.5,
                lineWidth: 3.3,
                percent: percent(for: .claude),
                colors: [Color(red: 0.98, green: 0.62, blue: 0.34), Color(red: 1.0, green: 0.76, blue: 0.46)],
                trackColor: Color(red: 0.98, green: 0.62, blue: 0.34).opacity(0.20)
            )

            // Tiny center dot indicating the currently active agent.
            Circle()
                .fill(activeAgent.accentColor)
                .frame(width: 4, height: 4)
                .shadow(color: activeAgent.accentColor.opacity(0.85), radius: 2.5)

            // Supports both smooth dragging anywhere on screen and click-to-expand.
            WindowDragArea {
                controller.toggleExpanded()
            }
        }
        .frame(width: orbSize, height: orbSize)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.45),
                            Color.white.opacity(0.14),
                            Color.white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        )
        .contentShape(Circle())
        .help(orbTooltip)
    }

    private func concentricRing(
        diameter: CGFloat,
        lineWidth: CGFloat,
        percent: Double,
        colors: [Color],
        trackColor: Color
    ) -> some View {
        let clamped = min(max(percent, 0), 100)
        let trimEnd = clamped > 0 ? max(0.03, clamped / 100.0) : 0

        return ZStack {
            Circle()
                .stroke(trackColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            if trimEnd > 0 {
                Circle()
                    .trim(from: 0, to: trimEnd)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: colors + [colors[0]]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(0.45), radius: 2)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    // MARK: - Expanded Dynamic Island card

    private var expandedGlassCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Subtle top drag handle indicator
            HStack {
                Spacer()
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 34, height: 3.5)
                Spacer()
            }
            .padding(.top, 2)

            // Header
            HStack(spacing: 7) {
                Circle()
                    .fill(activeAgent.accentColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: activeAgent.accentColor.opacity(0.75), radius: 4)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text("NotchRelay")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        if bridge.demoMode {
                            Text("DEMO")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.yellow.opacity(0.92), in: Capsule())
                        }
                    }

                    if let active = bridge.report?.activeSession {
                        Button {
                            let optionPressed = NSEvent.modifierFlags.contains(.option)
                            bridge.openWorkspace(active.workspace, copyOnly: optionPressed)
                        } label: {
                            HStack(spacing: 4) {
                                if let ws = active.workspace, !ws.isEmpty {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(controller.isHoveringWorkspace ? activeAgent.accentColor : .white.opacity(0.55))
                                }
                                Text("\(Formatters.shortWorkspace(active.workspace)) · \(active.title)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(controller.isHoveringWorkspace ? .white.opacity(0.95) : .white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 1)
                            .padding(.horizontal, 4)
                            .background(
                                controller.isHoveringWorkspace ? Color.white.opacity(0.10) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            controller.isHoveringWorkspace = hovering
                        }
                        .help("Click to open workspace in Finder · ⌥Click to copy path")
                    } else {
                        Text("Drag anywhere to reposition")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                }

                Spacer(minLength: 4)

                windowSwitcher

                Button {
                    controller.togglePinned()
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(controller.isPinned ? activeAgent.accentColor : .white.opacity(0.75))
                        .frame(width: 23, height: 23)
                        .background(
                            controller.isPinned ? activeAgent.accentColor.opacity(0.20) : Color.white.opacity(0.10),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .help(controller.isPinned ? "Unpin HUD (auto-collapse on hover exit)" : "Pin HUD open")

                Button {
                    Task { await bridge.refresh() }
                } label: {
                    Image(systemName: bridge.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 23, height: 23)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Refresh usage")
            }

            if let error = bridge.lastError {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }

            // Per-agent quota rows — every subscription in the report is rendered.
            VStack(spacing: 6) {
                if let agents = bridge.report?.agents, !agents.isEmpty {
                    ForEach(agents) { summary in
                        QuotaRowView(summary: summary)
                    }
                } else {
                    Text("Loading local agent usage…")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                }
            }

            // Quick Handoff Actions
            HandoffActionsView(bridge: bridge)

            // Toast notification banner
            if let toast = bridge.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.25, green: 0.90, blue: 0.62))
                    Text(toast)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.22, green: 0.86, blue: 0.56).opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            }

            Text("Drag to move · Right-click the menu bar icon to tuck into menu bar")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.38))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.top, 8)
        .padding(.horizontal, 13)
        .padding(.bottom, 12)
        .frame(width: controller.expandedSize.width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                GlassSurface(cornerRadius: 22, tint: Color(red: 0.05, green: 0.06, blue: 0.09).opacity(0.44))
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: HUDExpandedHeightKey.self, value: geo.size.height)
            }
        )
    }

    private var windowSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(windowOptions, id: \.self) { option in
                let selected = bridge.windowDuration == option
                Button {
                    guard bridge.windowDuration != option else { return }
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        bridge.windowDuration = option
                    }
                } label: {
                    Text(option)
                        .font(.system(size: 10, weight: selected ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(selected ? .black : .white.opacity(0.74))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(
                            selected ? Color.white.opacity(0.95) : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.12), in: Capsule())
        .help("Switch rolling usage window (5h / 24h)")
    }
}
