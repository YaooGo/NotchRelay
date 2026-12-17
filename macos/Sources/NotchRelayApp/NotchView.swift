import AppKit
import SwiftUI

struct NotchView: View {
    @ObservedObject var controller: NotchWindowController
    @ObservedObject var bridge: CoreBridge

    private let windowOptions = ["5h", "24h"]

    private var activeAgent: AgentKind {
        bridge.report?.activeSession?.agent ?? .agy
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
                expandedIsland
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.88, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity)
                    ))
            } else {
                collapsedPill
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onHover { hovering in
            controller.handleHover(hovering)
        }
    }

    private var collapsedPill: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(activeAgent.accentColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: activeAgent.accentColor.opacity(0.8), radius: 3)
                Text(activeAgent.shortLabel)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }

            Spacer(minLength: controller.metrics.hasNotch ? max(controller.metrics.notchWidth - 16, 110) : 18)

            HStack(spacing: 5) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 30, height: 4)
                    Capsule()
                        .fill(activeAgent.accentColor)
                        .frame(width: max(3, 30 * CGFloat(min(max(primaryPercent, 0), 100) / 100.0)), height: 4)
                }
                Text(String(format: "%.0f%%", min(max(primaryPercent, 0), 100)))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color.black)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
        )
        .contentShape(Capsule())
        .onTapGesture {
            controller.toggleExpanded()
        }
    }

    private var expandedIsland: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Circle()
                    .fill(activeAgent.accentColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: activeAgent.accentColor.opacity(0.8), radius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("NotchRelay")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        if bridge.demoMode {
                            Text("DEMO")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.yellow, in: Capsule())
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
                                    .foregroundStyle(controller.isHoveringWorkspace ? .white.opacity(0.92) : .white.opacity(0.6))
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 1)
                            .padding(.horizontal, 4)
                            .background(
                                controller.isHoveringWorkspace ? Color.white.opacity(0.08) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            controller.isHoveringWorkspace = hovering
                        }
                        .help("Click to open workspace in Finder · ⌥Click to copy path")
                    } else {
                        Text("Local AI Agent Quota & Handoff")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                Spacer(minLength: 4)

                windowSwitcher

                Button {
                    Task { await bridge.refresh() }
                } label: {
                    Image(systemName: bridge.isRefreshing ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.09), in: Circle())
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

            // Per-agent quota bars
            VStack(spacing: 6) {
                if let agents = bridge.report?.agents {
                    ForEach(agents) { summary in
                        QuotaRowView(summary: summary)
                    }
                } else {
                    Text("Loading local agent usage…")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                }
            }

            // 1-click Handoff Actions
            HandoffActionsView(bridge: bridge)

            // Toast notification banner
            if let toast = bridge.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.22, green: 0.86, blue: 0.56))
                    Text(toast)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.22, green: 0.86, blue: 0.56).opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.top, controller.metrics.hasNotch ? max(controller.metrics.topInset - 14, 14) : 14)
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: 392)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.06, green: 0.06, blue: 0.08).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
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
                        .font(.system(size: 10, weight: selected ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(selected ? .black : .white.opacity(0.68))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            selected ? Color.white : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.10), in: Capsule())
        .help("Switch rolling usage window (5h / 24h)")
    }
}
