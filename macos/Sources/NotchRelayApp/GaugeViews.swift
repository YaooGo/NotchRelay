import SwiftUI

/// Single subscription gauge item displayed in Horizontal Bar and Dynamic Island modes.
/// Plan C layout: spacious open-bottom `5H` main ring + sleek bottom `7d` weekly mini progress bar.
struct GaugeEntry: Identifiable {
    let id: String
    let agent: AgentKind
    let summary: UsageSummary
    let percent: Double
    let usedPercent: Double
    let isWarning: Bool
    let primaryWindowBadge: String
    let secondaryPercent: Double?
    let secondaryUsedPercent: Double?
    let secondaryIsWarning: Bool
    let secondaryLabel: String?
    let label: String
    let subtitle: String
    let isSecondaryWindow: Bool

    static func build(
        from summaries: [UsageSummary],
        windowLabel: String,
        displayMode: QuotaDisplayMode = .remaining
    ) -> [GaugeEntry] {
        var items: [GaugeEntry] = []
        for summary in summaries where summary.hasActiveQuota {
            if let primary = summary.rateLimitPrimary {
                let pLabel = primary.label?.isEmpty == false
                    ? primary.label!
                    : Formatters.windowLabel(minutes: primary.windowMinutes, fallback: windowLabel)
                let pSub = Formatters.countdown(until: primary.resetsAt)
                    ?? (summary.tokens.totalTokens > 0 ? Formatters.tokens(summary.tokens.totalTokens) : "\(summary.sessionCount) sess")
                let used = min(max(primary.usedPercent, 0), 100)

                var secDisplay: Double?
                var secUsed: Double?
                var secWarn = false
                var secLabel: String?
                if let secondary = summary.rateLimitSecondary {
                    let sUsed = min(max(secondary.usedPercent, 0), 100)
                    secUsed = sUsed
                    secDisplay = displayMode.displayPercent(usedPercent: sUsed)
                    secWarn = displayMode.isWarning(usedPercent: sUsed)
                    secLabel = secondary.label?.isEmpty == false
                        ? secondary.label!
                        : Formatters.windowLabel(minutes: secondary.windowMinutes, fallback: "7d")
                }

                items.append(GaugeEntry(
                    id: "\(summary.agent.rawValue)-primary",
                    agent: summary.agent,
                    summary: summary,
                    percent: displayMode.displayPercent(usedPercent: used),
                    usedPercent: used,
                    isWarning: displayMode.isWarning(usedPercent: used),
                    primaryWindowBadge: pLabel.uppercased(),
                    secondaryPercent: secDisplay,
                    secondaryUsedPercent: secUsed,
                    secondaryIsWarning: secWarn,
                    secondaryLabel: secLabel,
                    label: summary.agent.shortLabel,
                    subtitle: pSub,
                    isSecondaryWindow: false
                ))
            } else {
                let used = min(max(summary.budgetUsedPercent, 0), 100)
                let sub: String
                if let cost = summary.tokens.costUSD, cost > 0 {
                    sub = String(format: "$%.2f", cost)
                } else if summary.tokens.totalTokens > 0 {
                    sub = "\(Formatters.tokens(summary.tokens.totalTokens)) tok"
                } else {
                    sub = summary.isLiveQuota ? "live" : "local"
                }
                items.append(GaugeEntry(
                    id: "\(summary.agent.rawValue)-budget",
                    agent: summary.agent,
                    summary: summary,
                    percent: displayMode.displayPercent(usedPercent: used),
                    usedPercent: used,
                    isWarning: displayMode.isWarning(usedPercent: used),
                    primaryWindowBadge: windowLabel.uppercased(),
                    secondaryPercent: nil,
                    secondaryUsedPercent: nil,
                    secondaryIsWarning: false,
                    secondaryLabel: nil,
                    label: summary.agent.shortLabel,
                    subtitle: sub,
                    isSecondaryWindow: false
                ))
            }
        }
        return items
    }
}

/// Spacious Apple Watch–inspired circular progress gauge.
/// When `windowBadge` (e.g. `"5H"`) is set, uses a 280° open-bottom horseshoe arc
/// with the badge seated cleanly in the bottom notch so the primary 5h quota is unmistakable.
struct IconProgressRing: View {
    @Environment(\.colorScheme) private var colorScheme

    let agent: AgentKind
    let percent: Double
    var isWarning: Bool = false
    var windowBadge: String? = nil
    var isSecondaryWindow: Bool = false
    var diameter: CGFloat = 56
    var lineWidth: CGFloat = 4.6
    var iconSize: CGFloat = 17

    private var clamped: Double {
        min(max(percent, 0), 100)
    }

    var body: some View {
        let colors = ThemePalette.ringColors(
            for: agent,
            isWarning: isWarning,
            isSecondaryWindow: isSecondaryWindow,
            scheme: colorScheme
        )
        let isOpenGauge = windowBadge != nil
        let arcSpan: Double = isOpenGauge ? 0.78 : 1.0
        let startRotation: Double = isOpenGauge ? 129.6 : -90.0
        let trimEnd = clamped > 0 ? max(0.035 * arcSpan, (clamped / 100.0) * arcSpan) : 0

        ZStack {
            // Subtle frosted glass center well
            Circle()
                .fill(
                    RadialGradient(
                        colors: colorScheme == .dark
                            ? [ThemePalette.iceWhite.opacity(0.10), ThemePalette.iceWhite.opacity(0.02)]
                            : [ThemePalette.iceWhite.opacity(0.50), ThemePalette.iceWhite.opacity(0.14)],
                        center: .topLeading,
                        startRadius: 2,
                        endRadius: diameter * 0.56
                    )
                )
                .padding(lineWidth * 0.9)

            Circle()
                .trim(from: 0, to: arcSpan)
                .stroke(
                    ThemePalette.ringTrack(colorScheme),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(startRotation))

            if trimEnd > 0 {
                Circle()
                    .trim(from: 0, to: trimEnd)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: colors + [colors[0]]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(isOpenGauge ? 280 : 360)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(startRotation))
                    .shadow(color: colors[0].opacity(0.36), radius: 3.0)
            }

            AgentBrandIcon(agent: agent, size: iconSize)
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
                .offset(y: isOpenGauge ? -1.5 : 0)

            if let badge = windowBadge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 8.0, weight: .bold, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(isWarning ? ThemePalette.hotPink : ThemePalette.skyBlue)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule(style: .continuous)
                            .fill(colorScheme == .dark ? Color.black.opacity(0.55) : ThemePalette.iceWhite.opacity(0.85))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6)
                            )
                    )
                    .offset(y: diameter * 0.43)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Horizontal tile (Plan C): spacious 5H open-bottom gauge ring, bold 5h %, agent · reset, and sleek bottom 7d mini fuel bar.
struct HorizontalGaugeTile: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: GaugeEntry
    let isSelected: Bool
    let isHovered: Bool
    var isIslandPinned: Bool = false
    var showPinControl: Bool = false
    let onHoverChange: (Bool) -> Void
    var onToggleIslandPin: (() -> Void)? = nil
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                IconProgressRing(
                    agent: entry.agent,
                    percent: entry.percent,
                    isWarning: entry.isWarning,
                    windowBadge: entry.primaryWindowBadge,
                    isSecondaryWindow: entry.isSecondaryWindow,
                    diameter: 56,
                    lineWidth: 4.6,
                    iconSize: 16
                )
                .padding(.bottom, 4)

                Text(String(format: "%.0f%%", entry.percent))
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ThemePalette.percentColor(isWarning: entry.isWarning, scheme: colorScheme))

                HStack(spacing: 3) {
                    Text(entry.label)
                        .fontWeight(.semibold)
                        .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.92))
                    Text("·")
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                    Text(entry.subtitle)
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }
                .font(.system(size: 9.8, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)

                // Bottom weekly (7d) mini fuel bar
                if let secPct = entry.secondaryPercent {
                    let secTag = entry.secondaryLabel ?? "7d"
                    let secFraction = min(max(secPct, 0), 100) / 100.0
                    VStack(spacing: 2.5) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(ThemePalette.ringTrack(colorScheme))
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: entry.secondaryIsWarning
                                                ? [ThemePalette.hotPink, Color(red: 1.0, green: 0.69, blue: 0.57)]
                                                : [ThemePalette.skyBlue, ThemePalette.skyHighlight],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(5, geo.size.width * CGFloat(secFraction)))
                            }
                        }
                        .frame(height: 3.6)

                        HStack {
                            Text(secTag)
                                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                            Spacer(minLength: 2)
                            Text(String(format: "%.0f%%", secPct))
                                .fontWeight(entry.secondaryIsWarning ? .bold : .semibold)
                                .foregroundStyle(entry.secondaryIsWarning ? ThemePalette.hotPink : ThemePalette.secondaryText(colorScheme))
                        }
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                    }
                    .frame(width: 74)
                    .padding(.top, 2)
                } else {
                    VStack(spacing: 2.5) {
                        Capsule()
                            .fill(ThemePalette.ringTrack(colorScheme).opacity(0.65))
                            .frame(height: 3.6)
                        HStack {
                            Text("7d")
                                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                            Spacer(minLength: 2)
                            Text("—")
                                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                        }
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                    }
                    .frame(width: 74)
                    .padding(.top, 2)
                }
            }
            .frame(minWidth: 96)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(
                (isSelected || isHovered)
                    ? ThemePalette.selectedRowFill(colorScheme)
                    : Color.clear,
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        isSelected ? ThemePalette.chipBorder(colorScheme) : Color.clear,
                        lineWidth: 0.8
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let onToggleIslandPin, isIslandPinned || (showPinControl && (isHovered || isSelected)) {
                Button(action: onToggleIslandPin) {
                    Image(systemName: isIslandPinned ? "pin.fill" : "pin")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(
                            isIslandPinned
                                ? ThemePalette.iceWhite
                                : ThemePalette.secondaryText(colorScheme)
                        )
                        .frame(width: 20, height: 20)
                        .background(
                            isIslandPinned
                                ? ThemePalette.skyBlue
                                : ThemePalette.chipFill(colorScheme),
                            in: Circle()
                        )
                        .overlay(
                            Circle().strokeBorder(
                                isIslandPinned
                                    ? ThemePalette.skyHighlight.opacity(0.65)
                                    : ThemePalette.chipBorder(colorScheme),
                                lineWidth: 0.7
                            )
                        )
                        .shadow(
                            color: isIslandPinned ? ThemePalette.skyBlue.opacity(0.45) : .clear,
                            radius: 4
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(5)
                .help(
                    isIslandPinned
                        ? "Pinned to collapsed Dynamic Island — click to switch back to Auto"
                        : "Pin \(entry.label) to collapsed Dynamic Island"
                )
                .transition(.scale(scale: 0.75).combined(with: .opacity))
            }
        }
        .onHover(perform: onHoverChange)
    }
}

/// Vertical dock row (Image #2 left rail style): clean 5h ring + bold tabular percentage + slim 7d weekly micro-bar.
struct VerticalDockRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let summary: UsageSummary
    let displayMode: QuotaDisplayMode
    let isSelected: Bool
    let isHovered: Bool
    let onHoverChange: (Bool) -> Void
    let onTap: () -> Void

    private var rawUsedPercent: Double {
        if let primary = summary.rateLimitPrimary {
            return min(max(primary.usedPercent, 0), 100)
        }
        return min(max(summary.budgetUsedPercent, 0), 100)
    }

    private var headlinePercent: Double {
        displayMode.displayPercent(usedPercent: rawUsedPercent)
    }

    private var isWarning: Bool {
        displayMode.isWarning(usedPercent: rawUsedPercent)
    }

    private var secondaryPercent: Double? {
        guard let sec = summary.rateLimitSecondary else { return nil }
        return displayMode.displayPercent(usedPercent: sec.usedPercent)
    }

    private var secondaryIsWarning: Bool {
        guard let sec = summary.rateLimitSecondary else { return false }
        return displayMode.isWarning(usedPercent: sec.usedPercent)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                IconProgressRing(
                    agent: summary.agent,
                    percent: headlinePercent,
                    isWarning: isWarning,
                    diameter: 34,
                    lineWidth: 3.4,
                    iconSize: 13
                )

                Spacer(minLength: 2)

                VStack(alignment: .trailing, spacing: 2.5) {
                    Text(String(format: "%.0f%%", headlinePercent))
                        .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ThemePalette.percentColor(isWarning: isWarning, scheme: colorScheme))

                    if let secPct = secondaryPercent {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(ThemePalette.ringTrack(colorScheme))
                                Capsule()
                                    .fill(secondaryIsWarning ? ThemePalette.hotPink : ThemePalette.skyBlue)
                                    .frame(width: max(4, geo.size.width * CGFloat(min(max(secPct, 0), 100) / 100.0)))
                            }
                        }
                        .frame(width: 34, height: 2.8)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                (isSelected || isHovered)
                    ? ThemePalette.selectedRowFill(colorScheme)
                    : Color.clear,
                in: RoundedRectangle(cornerRadius: 21, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(
                        isSelected ? ThemePalette.chipBorder(colorScheme) : Color.clear,
                        lineWidth: 0.8
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChange)
        .help("\(summary.displayName) — click to inspect details")
    }
}

/// Side Liquid Glass detail inspector card (Image #2 right panel style).
struct AgentDetailInspectorCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let summary: UsageSummary
    @ObservedObject var bridge: CoreBridge
    let onSwitchMode: (HUDLayoutMode) -> Void
    let onClose: (() -> Void)?

    private var rawUsedPercent: Double {
        if let primary = summary.rateLimitPrimary {
            return min(max(primary.usedPercent, 0), 100)
        }
        return min(max(summary.budgetUsedPercent, 0), 100)
    }

    private var isWarning: Bool {
        bridge.quotaDisplayMode.isWarning(usedPercent: rawUsedPercent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Header
            HStack(spacing: 8) {
                AgentBrandIcon(agent: summary.agent, size: 17)
                    .foregroundStyle(ThemePalette.accentColor(for: summary.agent, isWarning: isWarning))

                Text(summary.displayName)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))

                if let plan = summary.planType, !plan.isEmpty {
                    Text(plan.uppercased())
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                }

                Text(summary.sourceBadgeLabel)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(summary.isLiveQuota ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.secondaryText(colorScheme))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        (summary.isLiveQuota ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.skyBlue).opacity(0.14),
                        in: Capsule()
                    )

                Spacer()

                let isPinned = bridge.pinnedIslandAgent == summary.agent
                Button {
                    bridge.togglePinnedIslandAgent(summary.agent)
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(isPinned ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme).opacity(0.8))
                        .frame(width: 24, height: 22)
                        .background(
                            isPinned ? ThemePalette.skyBlue : ThemePalette.chipFill(colorScheme),
                            in: Capsule()
                        )
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(isPinned ? "Pinned to collapsed Dynamic Island (click for Auto)" : "Pin \(summary.agent.shortLabel) to collapsed Dynamic Island")

                Button {
                    onSwitchMode(.horizontal)
                } label: {
                    Image(systemName: HUDLayoutMode.horizontal.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.8))
                        .frame(width: 24, height: 22)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .help("Switch to Horizontal Bar")

                Button {
                    onSwitchMode(.dynamicIsland)
                } label: {
                    Image(systemName: HUDLayoutMode.dynamicIsland.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ThemePalette.skyBlue)
                        .frame(width: 24, height: 22)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .help("Dock to Dynamic Island")

                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                            .frame(width: 22, height: 22)
                            .background(ThemePalette.chipFill(colorScheme), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Collapse detail card")
                }
            }

            // Subtitle row (latest workspace + model)
            HStack(spacing: 6) {
                if let latest = summary.latestSession {
                    Button {
                        let optionPressed = NSEvent.modifierFlags.contains(.option)
                        bridge.openWorkspace(latest.workspace, copyOnly: optionPressed)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(ThemePalette.skyBlue)
                            Text(Formatters.shortWorkspace(latest.workspace))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Click to open workspace in Finder · ⌥Click to copy path")

                    Spacer()

                    if let model = latest.model, !model.isEmpty {
                        Text(model)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                            .lineLimit(1)
                    }
                } else {
                    Text("Local subscription active")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    Spacer()
                }
            }

            // Rate-limit / quota bars
            VStack(spacing: 6) {
                if let primary = summary.rateLimitPrimary {
                    metricRow(
                        label: "Current \(Formatters.windowLabel(minutes: primary.windowMinutes, fallback: bridge.windowDuration))",
                        usedPercent: primary.usedPercent,
                        rightMeta: Formatters.countdown(until: primary.resetsAt) ?? "rolling",
                        accent: bridge.quotaDisplayMode.isWarning(usedPercent: primary.usedPercent) ? ThemePalette.hotPink : ThemePalette.skyBlue
                    )
                }

                if let secondary = summary.rateLimitSecondary {
                    metricRow(
                        label: "Window \(Formatters.windowLabel(minutes: secondary.windowMinutes, fallback: "7d"))",
                        usedPercent: secondary.usedPercent,
                        rightMeta: Formatters.countdown(until: secondary.resetsAt) ?? "rolling",
                        accent: bridge.quotaDisplayMode.isWarning(usedPercent: secondary.usedPercent) ? ThemePalette.hotPink : ThemePalette.skyBlue.opacity(0.82)
                    )
                }

                if summary.rateLimitPrimary == nil {
                    metricRow(
                        label: "Budget (\(bridge.windowDuration))",
                        usedPercent: summary.budgetUsedPercent,
                        rightMeta: Formatters.tokens(summary.budgetTokens),
                        accent: bridge.quotaDisplayMode.isWarning(usedPercent: summary.budgetUsedPercent) ? ThemePalette.hotPink : ThemePalette.accentColor(for: summary.agent)
                    )
                }
            }

            Divider()
                .overlay(ThemePalette.divider(colorScheme))

            // Tokens sparkline section (Image #2 bottom chart aesthetic)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Tokens")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    Spacer()
                    Text("\(bridge.windowDuration) · \(Formatters.tokens(summary.tokens.totalTokens)) · \(summary.sessionCount) sess")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }

                TokenWaveChart(summary: summary)
                    .frame(height: 38)
            }

            // Compact Quick Handoff
            HandoffActionsView(bridge: bridge, compact: true, preferredSource: summary.agent)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .background {
            ZStack {
                LiquidGlassSurface(cornerRadius: 34)
                WindowDragArea()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
    }

    private func metricRow(label: String, usedPercent: Double, rightMeta: String, accent: Color) -> some View {
        let mode = bridge.quotaDisplayMode
        let displayed = mode.displayPercent(usedPercent: usedPercent)
        let warn = mode.isWarning(usedPercent: usedPercent)
        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 6.5, height: 6.5)
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)
            }
            .frame(width: 96, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ThemePalette.ringTrack(colorScheme))
                    if displayed > 0 {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: warn
                                        ? [ThemePalette.skyBlue, ThemePalette.hotPink]
                                        : [ThemePalette.skyBlue, ThemePalette.skyHighlight],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(5, geo.size.width * CGFloat(displayed / 100.0)))
                    }
                }
            }
            .frame(height: 5)

            Text(String(format: "%.0f%%", displayed))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(warn ? ThemePalette.hotPink : ThemePalette.skyBlue)
                .frame(width: 34, alignment: .trailing)

            Text(rightMeta)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                .frame(width: 58, alignment: .trailing)
                .lineLimit(1)
        }
    }
}

/// Delicate 20-bar token activity silhouette inspired by Image #2, styled in Sky Blue -> Hot Pink.
private struct TokenWaveChart: View {
    let summary: UsageSummary

    private var heights: [CGFloat] {
        let basePct = max(
            summary.rateLimitPrimary?.usedPercent ?? 0,
            summary.budgetUsedPercent
        )
        let seed = Int((summary.tokens.totalTokens % 997) + Int64(summary.sessionCount * 31) + Int64(basePct * 7))
        let intensity = max(0.18, min(1.0, (basePct / 100.0) * 0.85 + (summary.tokens.totalTokens > 0 ? 0.25 : 0.0)))
        return (0..<20).map { i in
            let wave1 = sin(Double(i) * 0.62 + Double(seed % 11))
            let wave2 = cos(Double(i) * 1.18 + Double(seed % 7))
            let norm = max(0.12, min(1.0, 0.45 + 0.32 * wave1 + 0.23 * wave2))
            return CGFloat(norm * intensity)
        }
    }

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(heights.enumerated()), id: \.offset) { _, h in
                    let isPeak = h >= 0.72
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: isPeak
                                    ? [ThemePalette.hotPink.opacity(0.92), ThemePalette.skyBlue.opacity(0.55)]
                                    : [ThemePalette.skyBlue.opacity(0.85), ThemePalette.skyHighlight.opacity(0.38)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: max(4, geo.size.height * h))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
