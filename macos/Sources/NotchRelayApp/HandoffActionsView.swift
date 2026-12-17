import SwiftUI

struct HandoffActionsView: View {
    @ObservedObject var bridge: CoreBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("QUICK HANDOFF")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
                .tracking(0.9)

            HStack(spacing: 6) {
                actionButton(title: "AGY → Codex", color: AgentKind.codex.accentColor) {
                    Task { await bridge.triggerHandoff(from: .agy, to: .codex) }
                }
                actionButton(title: "Codex → Claude", color: AgentKind.claude.accentColor) {
                    Task { await bridge.triggerHandoff(from: .codex, to: .claude) }
                }
            }

            HStack(spacing: 6) {
                actionButton(title: "Claude → AGY", color: AgentKind.agy.accentColor) {
                    Task { await bridge.triggerHandoff(from: .claude, to: .agy) }
                }
                actionButton(title: "Copy Active", systemIcon: "doc.on.doc", color: Color.white.opacity(0.85)) {
                    Task { await bridge.triggerHandoff(from: nil, to: nil) }
                }
            }
        }
    }

    private func actionButton(title: String, systemIcon: String? = nil, color: Color, action: @escaping () -> Void) -> some View {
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
    }
}
