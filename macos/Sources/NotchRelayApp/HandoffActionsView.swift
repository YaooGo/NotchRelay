import AppKit
import SwiftUI

struct HandoffActionsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var bridge: CoreBridge
    @ObservedObject private var i18n = LanguageManager.shared
    var compact: Bool = false
    var preferredSource: AgentKind? = nil

    private var selectableAgents: [AgentKind] {
        let summaries = bridge.report?.agents ?? []
        let activeKinds = Set(summaries.filter(\.hasActiveQuota).map(\.agent))
        let activeOrdered = AgentKind.allCases.filter { activeKinds.contains($0) }
        if activeOrdered.count >= 2 {
            return activeOrdered
        }
        let availableKinds = Set(summaries.filter(\.available).map(\.agent))
        let availableOrdered = AgentKind.allCases.filter { availableKinds.contains($0) }
        if availableOrdered.count >= 2 {
            return availableOrdered
        }
        return AgentKind.allCases
    }

    private var sourceAgent: AgentKind {
        bridge.resolvedHandoffSource(preferred: preferredSource, available: selectableAgents)
    }

    private var targetAgents: [AgentKind] {
        selectableAgents.filter { $0 != sourceAgent }
    }

    private var sourceSession: SessionMeta? {
        if let summary = bridge.report?.agents.first(where: { $0.agent == sourceAgent }),
           let latest = summary.latestSession {
            return latest
        }
        if let active = bridge.report?.activeSession, active.agent == sourceAgent {
            return active
        }
        return nil
    }

    private var sourceContextCaption: String? {
        guard let session = sourceSession else { return nil }
        if let ws = session.workspace, !ws.isEmpty {
            return Formatters.shortWorkspace(ws)
        }
        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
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

            // Header row: title + Studio + Copy/Terminal mode switch
            HStack(spacing: 6) {
                Text(i18n.t(.quickHandoff))
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                Spacer()

                Button {
                    bridge.onOpenHandoffStudio?(sourceAgent, targetAgents.first)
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

            // Row 1: User-selectable source ("Where I'm currently chatting")
            HStack(spacing: 6) {
                Text(i18n.t(.fromLabel))
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                sourceSelectorStrip

                Spacer(minLength: 4)

                if !compact, let caption = sourceContextCaption {
                    Button {
                        bridge.onOpenHandoffStudio?(sourceAgent, targetAgents.first)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 8))
                            Text(caption)
                                .font(.system(size: 9.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ThemePalette.chipFill(colorScheme).opacity(0.6), in: Capsule())
                        .frame(maxWidth: 150, alignment: .trailing)
                    }
                    .buttonStyle(.plain)
                    .help("\(caption)\nLatest \(sourceAgent.displayName) session · Click to pick another session in Studio")
                }
            }

            // Row 2: User-selectable targets ("Where I want to go")
            HStack(spacing: 6) {
                if !compact {
                    Text(i18n.t(.toLabel))
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                }

                ForEach(targetAgents) { target in
                    let supportsTerm = (target == .codex || target == .claude)
                    let label = targetAgents.count == 1
                        ? "\(sourceAgent.shortLabel) → \(target.shortLabel)"
                        : "→ \(target.shortLabel)"
                    actionButton(
                        title: label,
                        accent: ThemePalette.accentColor(for: target),
                        supportsTerminal: supportsTerm,
                        target: target
                    ) {
                        trigger(sourceAgent, to: target)
                    }
                }

                copySourceButton
            }
        }
    }

    private var sourceSelectorStrip: some View {
        HStack(spacing: 2) {
            ForEach(selectableAgents) { kind in
                let isSelected = (sourceAgent == kind)
                let isActiveChat = (bridge.report?.activeSession?.agent == kind)
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        bridge.selectedHandoffSource = kind
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        if isActiveChat {
                            Circle()
                                .fill(isSelected ? ThemePalette.iceWhite : ThemePalette.accentColor(for: kind))
                                .frame(width: 4.5, height: 4.5)
                        }
                        Text(kind.shortLabel)
                            .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                    .padding(.horizontal, compact ? 7 : 8)
                    .padding(.vertical, 3)
                    .background(
                        isSelected
                            ? AnyShapeStyle(ThemePalette.accentColor(for: kind))
                            : AnyShapeStyle(Color.clear),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(
                    isActiveChat
                        ? "Hand off from \(kind.displayName) (most recent chat)"
                        : "Hand off from \(kind.displayName)"
                )
            }
        }
        .padding(2)
        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
    }

    private var copySourceButton: some View {
        Button {
            Task { await bridge.triggerHandoff(from: sourceAgent, to: nil, openTerminalOverride: false) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.85))
                if !compact {
                    Text(i18n.t(.copy))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 7)
            .padding(.horizontal, compact ? 9 : 11)
            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Copy distilled \(sourceAgent.displayName) session to clipboard")
    }

    private func trigger(_ source: AgentKind, to target: AgentKind) {
        let supportsTerminal = (target == .codex || target == .claude)
        guard supportsTerminal else {
            Task { await bridge.triggerHandoff(from: source, to: target, openTerminalOverride: false) }
            return
        }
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
        accent: Color,
        supportsTerminal: Bool,
        target: AgentKind,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Circle()
                    .fill(accent)
                    .frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)
                if bridge.launchInTerminal {
                    Image(systemName: supportsTerminal ? "terminal" : "doc.on.doc")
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
        .help(
            supportsTerminal
                ? "Hand off \(sourceAgent.shortLabel) → \(target.shortLabel) · ⌥Click to toggle Terminal launch"
                : "Copy \(sourceAgent.shortLabel) → \(target.shortLabel) handoff prompt to clipboard (paste in \(target.displayName))"
        )
    }
}
