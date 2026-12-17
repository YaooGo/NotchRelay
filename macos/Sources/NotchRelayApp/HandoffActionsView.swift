import AppKit
import SwiftUI

struct HandoffActionsView: View {
    @ObservedObject var bridge: CoreBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("QUICK HANDOFF")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.48))
                    .tracking(0.9)

                Spacer()

                modeToggle
            }

            HStack(spacing: 6) {
                actionButton(
                    title: "AGY → Codex",
                    color: AgentKind.codex.accentColor,
                    supportsTerminal: true
                ) {
                    let invert = NSEvent.modifierFlags.contains(.option)
                    let openTerm = invert ? !bridge.launchInTerminal : bridge.launchInTerminal
                    Task { await bridge.triggerHandoff(from: .agy, to: .codex, openTerminalOverride: openTerm) }
                }
                actionButton(
                    title: "Codex → Claude",
                    color: AgentKind.claude.accentColor,
                    supportsTerminal: true
                ) {
                    let invert = NSEvent.modifierFlags.contains(.option)
                    let openTerm = invert ? !bridge.launchInTerminal : bridge.launchInTerminal
                    Task { await bridge.triggerHandoff(from: .codex, to: .claude, openTerminalOverride: openTerm) }
                }
            }

            HStack(spacing: 6) {
                actionButton(
                    title: "Claude → AGY",
                    color: AgentKind.agy.accentColor,
                    supportsTerminal: false
                ) {
                    Task { await bridge.triggerHandoff(from: .claude, to: .agy, openTerminalOverride: false) }
                }
                actionButton(
                    title: "Copy Active",
                    systemIcon: "doc.on.doc",
                    color: Color.white.opacity(0.85),
                    supportsTerminal: false
                ) {
                    Task { await bridge.triggerHandoff(from: nil, to: nil, openTerminalOverride: false) }
                }
            }
        }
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
        .background(Color.white.opacity(0.10), in: Capsule())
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
            .foregroundStyle(active ? .black : .white.opacity(0.68))
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(active ? Color.white.opacity(0.92) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func actionButton(
        title: String,
        systemIcon: String? = nil,
        color: Color,
        supportsTerminal: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemIcon {
                    Image(systemName: systemIcon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(color)
                } else {
                    Circle()
                        .fill(color)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                if supportsTerminal && bridge.launchInTerminal {
                    Image(systemName: "terminal")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .padding(.horizontal, 8)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .help(supportsTerminal ? "Click to hand off · ⌥Click to toggle Terminal launch" : "Copy distilled handoff bundle to clipboard")
    }
}
