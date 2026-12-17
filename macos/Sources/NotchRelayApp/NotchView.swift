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

    private var glassBorderGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.34),
                Color.white.opacity(0.14),
                Color.white.opacity(0.07)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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
    }

    private var collapsedGlassPill: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(activeAgent.accentColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: activeAgent.accentColor.opacity(0.75), radius: 3)
                Text(activeAgent.shortLabel)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
            }

            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(width: 0.75, height: 12)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 44, height: 4.5)
                    Capsule()
                        .fill(activeAgent.accentColor)
                        .frame(width: max(4, 44 * CGFloat(min(max(primaryPercent, 0), 100) / 100.0)), height: 4.5)
                }
                Text(String(format: "%.0f%%", min(max(primaryPercent, 0), 100)))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.88))
            }

            Spacer(minLength: 2)

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.38))
        }
        .padding(.horizontal, 13)
        .frame(width: controller.collapsedSize.width, height: controller.collapsedSize.height)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 17)
                Color.black.opacity(0.16)
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(glassBorderGradient, lineWidth: 0.85)
        )
        .contentShape(Capsule())
        .onTapGesture {
            controller.toggleExpanded()
        }
    }

    private var expandedGlassCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Subtle top drag handle indicator
            HStack {
                Spacer()
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 32, height: 3.5)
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

            // Per-agent quota rows
            VStack(spacing: 6) {
                if let agents = bridge.report?.agents {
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
        }
        .padding(.top, 8)
        .padding(.horizontal, 13)
        .padding(.bottom, 13)
        .frame(width: controller.expandedSize.width)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 22)
                LinearGradient(
                    colors: [Color.white.opacity(0.06), Color.black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(glassBorderGradient, lineWidth: 0.9)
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
