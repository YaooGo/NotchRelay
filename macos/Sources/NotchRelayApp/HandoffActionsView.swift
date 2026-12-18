import AppKit
import SwiftUI

struct HandoffActionsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var bridge: CoreBridge
    var compact: Bool = false

    private var availableKinds: Set<AgentKind> {
        Set((bridge.report?.agents ?? []).filter(\.available).map(\.agent))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("QUICK HANDOFF")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                    .tracking(0.9)

                Spacer()

                modeToggle
            }

            if compact {
                HStack(spacing: 6) {
                    actionButton(
                        title: "AGY → Codex",
                        accent: ThemePalette.skyBlue,
                        supportsTerminal: true
                    ) {
                        trigger(.agy, to: .codex)
                    }
                    actionButton(
                        title: "Codex → Claude",
                        accent: ThemePalette.hotPink,
                        supportsTerminal: true
                    ) {
                        trigger(.codex, to: .claude)
                    }
                    actionButton(
                        title: "Copy",
                        systemIcon: "doc.on.doc",
                        accent: ThemePalette.primaryText(colorScheme),
                        supportsTerminal: false
                    ) {
                        Task { await bridge.triggerHandoff(from: nil, to: nil, openTerminalOverride: false) }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    actionButton(
                        title: "AGY → Codex",
                        accent: ThemePalette.skyBlue,
                        supportsTerminal: true
                    ) {
                        trigger(.agy, to: .codex)
                    }
                    actionButton(
                        title: "Codex → Claude",
                        accent: ThemePalette.hotPink,
                        supportsTerminal: true
                    ) {
                        trigger(.codex, to: .claude)
                    }
                    actionButton(
                        title: "Copy Active",
                        systemIcon: "doc.on.doc",
                        accent: ThemePalette.primaryText(colorScheme),
                        supportsTerminal: false
                    ) {
                        Task { await bridge.triggerHandoff(from: nil, to: nil, openTerminalOverride: false) }
                    }
                }
            }
        }
    }

    private func trigger(_ source: AgentKind, to target: AgentKind) {
        let invert = NSEvent.modifierFlags.contains(.option)
        let openTerm = invert ? !bridge.launchInTerminal : bridge.launchInTerminal
        Task { await bridge.triggerHandoff(from: source, to: target, openTerminalOverride: openTerm) }
    }

    private var modeToggle: some View {
        HStack(spacing: 2) {
            modePill(label: "Copy", icon: "doc.on.doc", active: !bridge.launchInTerminal) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    bridge.launchInTerminal = false
                }
            }
            modePill(label: "Terminal", icon: "terminal", active: bridge.launchInTerminal) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    bridge.launchInTerminal = true
                }
            }
        }
        .padding(2)
        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
        .help("Copy to clipboard only, or launch Codex / Claude directly in Terminal / iTerm2 (⌥Click inverts)")
    }

    private func modePill(label: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 9, weight: active ? .bold : .medium))
            }
            .foregroundStyle(active ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                active
                    ? LinearGradient(
                        colors: [ThemePalette.skyBlue, ThemePalette.skyBlue.opacity(0.85)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    : LinearGradient(colors: [.clear, .clear], startPoint: .leading, endPoint: .trailing),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    private func actionButton(
        title: String,
        systemIcon: String? = nil,
        accent: Color,
        supportsTerminal: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                if let systemIcon {
                    Image(systemName: systemIcon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accent.opacity(0.85))
                } else {
                    Circle()
                        .fill(accent)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)
                if supportsTerminal && bridge.launchInTerminal {
                    Image(systemName: "terminal")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 7)
            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .help(supportsTerminal ? "Click to hand off · ⌥Click to toggle Terminal launch" : "Copy distilled handoff bundle to clipboard")
    }
}
