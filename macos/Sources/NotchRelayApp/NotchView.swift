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

    /// Agents with a detected local subscription; falls back to the full list so
    /// the pill never renders empty while usage is loading or when nothing is found.
    private var collapsedAgents: [UsageSummary] {
        let available = allAgents.filter(\.available)
        return available.isEmpty ? allAgents : available
    }

    private var primaryPercent: Double {
        guard let agents = bridge.report?.agents else { return 0 }
        if let active = agents.first(where: { $0.agent == activeAgent }) {
            return active.budgetUsedPercent
        }
        return agents.map(\.budgetUsedPercent).max() ?? 0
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

    // MARK: - Collapsed pill (all available subscriptions at a glance)

    private var collapsedGlassPill: some View {
        HStack(spacing: 7) {
            if collapsedAgents.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(activeAgent.accentColor)
                        .frame(width: 7, height: 7)
                    Text(activeAgent.shortLabel)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.95))
                }
            } else {
                ForEach(Array(collapsedAgents.enumerated()), id: \.element.id) { index, summary in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 0.75, height: 12)
                    }
                    collapsedAgentChip(summary)
                }
            }

            Spacer(minLength: 2)

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.42))
        }
        .padding(.horizontal, 12)
        .frame(width: controller.collapsedSize.width, height: controller.collapsedSize.height)
        .background {
            ZStack {
                GlassSurface(cornerRadius: 17, tint: Color.black.opacity(0.18))
                WindowDragArea {
                    controller.toggleExpanded()
                }
            }
        }
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.42), Color.white.opacity(0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
        )
        .contentShape(Capsule())
    }

    private func collapsedAgentChip(_ summary: UsageSummary) -> some View {
        let isActive = summary.agent == activeAgent
        let pct = min(max(summary.budgetUsedPercent, 0), 100)
        let unavailable = !summary.available

        return HStack(spacing: 4) {
            Circle()
                .fill(unavailable ? Color.white.opacity(0.25) : summary.agent.accentColor)
                .frame(width: 6.5, height: 6.5)
                .shadow(
                    color: summary.agent.accentColor.opacity(isActive ? 0.8 : 0.3),
                    radius: isActive ? 3 : 1.5
                )
            Text(summary.agent.shortLabel)
                .font(.system(size: 10.5, weight: isActive ? .bold : .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(isActive ? 0.97 : 0.76))
            Text(unavailable ? "–" : String(format: "%.0f%%", pct))
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(
                    unavailable
                        ? .white.opacity(0.4)
                        : (pct >= 92 ? Color(red: 1.0, green: 0.60, blue: 0.54) : .white.opacity(isActive ? 0.94 : 0.74))
                )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            isActive ? Color.white.opacity(0.10) : Color.clear,
            in: Capsule()
        )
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
                GlassSurface(cornerRadius: 22, tint: Color.black.opacity(0.16))
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.46), Color.white.opacity(0.12), Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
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
