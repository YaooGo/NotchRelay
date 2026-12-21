import AppKit
import SwiftUI

struct HandoffActionsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var bridge: CoreBridge
    @ObservedObject private var i18n = LanguageManager.shared
    var compact: Bool = false

    private struct HandoffRoute: Identifiable {
        let source: AgentKind
        let target: AgentKind
        let accent: Color

        var id: String { "\(source.rawValue)-\(target.rawValue)" }
        var title: String { "\(source.shortLabel) → \(target.shortLabel)" }
    }

    private var availableKinds: Set<AgentKind> {
        Set((bridge.report?.agents ?? []).filter(\.hasActiveQuota).map(\.agent))
    }

    private var availableRoutes: [HandoffRoute] {
        let candidates: [HandoffRoute] = [
            HandoffRoute(source: .agy, target: .codex, accent: ThemePalette.skyBlue),
            HandoffRoute(source: .codex, target: .claude, accent: ThemePalette.hotPink),
            HandoffRoute(source: .agy, target: .claude, accent: ThemePalette.hotPink),
        ]
        return Array(
            candidates
                .filter { availableKinds.contains($0.source) && availableKinds.contains($0.target) }
                .prefix(2)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let suggestion = bridge.lowQuotaRelaySuggestion, !compact {
                let srcRem = max(0, 100.0 - (suggestion.source.rateLimitPrimary?.usedPercent ?? suggestion.source.budgetUsedPercent))
                let dstRem = max(0, 100.0 - (suggestion.target.rateLimitPrimary?.usedPercent ?? suggestion.target.budgetUsedPercent))
                Button {
                    bridge.onOpenHandoffStudio?(suggestion.source.agent, suggestion.target.agent)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.horizontal.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(ThemePalette.hotPink)
                        Text(i18n.fmt(.lowQuotaBannerFmt, suggestion.source.agent.shortLabel, Int(round(srcRem)), suggestion.target.agent.shortLabel, Int(round(dstRem))))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ThemePalette.primaryText(colorScheme))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(i18n.t(.relayBtn))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ThemePalette.hotPink)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(ThemePalette.hotPink)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        LinearGradient(
                            colors: [ThemePalette.hotPink.opacity(0.18), ThemePalette.skyBlue.opacity(0.14)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(ThemePalette.hotPink.opacity(0.38), lineWidth: 0.7)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Open Context Handoff Studio to migrate your session with preview & notes")
            }

            HStack(spacing: 6) {
                Text(i18n.t(.quickHandoff))
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                Spacer()

                Button {
                    bridge.onOpenHandoffStudio?(nil, nil)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(i18n.t(.studio))
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(ThemePalette.skyBlue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemePalette.skyBlue.opacity(0.32), lineWidth: 0.6))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Open Handoff Studio to pick a specific session, preview context & add a note (⌘K)")

                modeToggle
            }

            HStack(spacing: 6) {
                ForEach(availableRoutes) { route in
                    actionButton(
                        title: route.title,
                        accent: route.accent,
                        supportsTerminal: true
                    ) {
                        trigger(route.source, to: route.target)
                    }
                }

                actionButton(
                    title: compact ? i18n.t(.copy) : i18n.t(.copyActive),
                    systemIcon: "doc.on.doc",
                    accent: ThemePalette.primaryText(colorScheme),
                    supportsTerminal: false
                ) {
                    Task { await bridge.triggerHandoff(from: nil, to: nil, openTerminalOverride: false) }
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
            modePill(label: i18n.t(.copy), icon: "doc.on.doc", active: !bridge.launchInTerminal) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    bridge.launchInTerminal = false
                }
            }
            modePill(label: i18n.t(.terminal), icon: "terminal", active: bridge.launchInTerminal) {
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
            .contentShape(Capsule())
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
            .padding(.vertical, 7)
            .padding(.horizontal, 9)
            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(supportsTerminal ? "Click to hand off · ⌥Click to toggle Terminal launch" : "Copy distilled handoff bundle to clipboard")
    }
}
