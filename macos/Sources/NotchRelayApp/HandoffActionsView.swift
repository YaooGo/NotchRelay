import SwiftUI

struct HandoffActionsView: View {
    @ObservedObject var bridge: CoreBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("1-CLICK HANDOFF")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .tracking(0.8)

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
                actionButton(title: "Copy Active", color: Color.white.opacity(0.85)) {
                    Task { await bridge.triggerHandoff(from: nil, to: nil) }
                }
            }
        }
    }

    private func actionButton(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
