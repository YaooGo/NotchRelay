import ActivityKit
import NotchRelayIslandKit
import SwiftUI
import WidgetKit

@main
struct NotchRelayLiveBundle: WidgetBundle {
    var body: some Widget {
        NotchRelayLiveActivityWidget()
    }
}

/// Native macOS 27.3 Dynamic Island Live Activity Widget for NotchRelay.
///
/// Features a FluxEdit-inspired borderless fluted-glass light stage:
/// pure `#000000` obsidian top/side edges melting organically into vertical fluted
/// cobalt -> Sky Blue (#0593C6) light pillars and a warm peach / Hot Pink (#D83995) floor aura,
/// with editorial serif percentages and monospaced captions.
struct NotchRelayLiveActivityWidget: Widget {
    private let skyBlue = Color(red: 5.0 / 255.0, green: 147.0 / 255.0, blue: 198.0 / 255.0)
    private let skyGlow = Color(red: 96.0 / 255.0, green: 214.0 / 255.0, blue: 255.0 / 255.0)
    private let deepCobalt = Color(red: 12.0 / 255.0, green: 64.0 / 255.0, blue: 148.0 / 255.0)
    private let iceWhite = Color(red: 252.0 / 255.0, green: 255.0 / 255.0, blue: 255.0 / 255.0)
    private let hotPink = Color(red: 216.0 / 255.0, green: 57.0 / 255.0, blue: 149.0 / 255.0)
    private let warmPeach = Color(red: 255.0 / 255.0, green: 176.0 / 255.0, blue: 146.0 / 255.0)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NotchRelayIslandAttributes.self) { context in
            // Notification Center / Lock Screen banner presentation
            seamlessFlutedStage(state: context.state)
                .background(Color.black)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        HStack(spacing: 2) {
                            Capsule().frame(width: 2.0, height: 6.5)
                            Capsule().frame(width: 2.0, height: 11.5)
                            Capsule().frame(width: 2.0, height: 7.5)
                        }
                        .foregroundStyle(
                            LinearGradient(
                                colors: [iceWhite, skyGlow],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        Text("NotchRelay")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .tracking(0.35)
                            .foregroundStyle(iceWhite.opacity(0.92))

                        if context.state.demoMode {
                            Text("DEMO")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(iceWhite)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(hotPink.opacity(0.85), in: Capsule())
                        }
                    }
                    .padding(.leading, 18)
                    .padding(.top, 12)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(skyGlow.opacity(0.90))
                            .frame(width: 4.5, height: 4.5)
                            .shadow(color: skyBlue.opacity(0.8), radius: 3)
                        Text(headerStatusLabel(state: context.state))
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(iceWhite.opacity(0.74))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(iceWhite.opacity(0.06))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(iceWhite.opacity(0.14), lineWidth: 0.5)
                            )
                    )
                    .padding(.trailing, 18)
                    .padding(.top, 11)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    seamlessFlutedStage(state: context.state)
                }
            } compactLeading: {
                miniGlassRing(
                    agentRaw: context.state.activeAgentRaw,
                    pct: context.state.activePercent,
                    isWarning: context.state.activeIsWarning,
                    secondaryPct: context.state.activeSecondaryPercent,
                    secondaryIsWarning: context.state.activeSecondaryIsWarning
                )
            } compactTrailing: {
                Text("\(context.state.activePercent)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(context.state.activeIsWarning ? hotPink : iceWhite.opacity(0.94))
            } minimal: {
                // Coexists cleanly alongside system Now Playing (e.g. NetEase Cloud Music).
                miniGlassRing(
                    agentRaw: context.state.activeAgentRaw,
                    pct: context.state.activePercent,
                    isWarning: context.state.activeIsWarning,
                    secondaryPct: context.state.activeSecondaryPercent,
                    secondaryIsWarning: context.state.activeSecondaryIsWarning
                )
            }
            .contentMargins(.horizontal, 0, for: .expanded)
            .contentMargins(.bottom, 0, for: .expanded)
            .keylineTint(iceWhite.opacity(0.18))
            .widgetURL(URL(string: "notchrelay://open"))
        }
    }

    private func headerStatusLabel(state: NotchRelayIslandAttributes.ContentState) -> String {
        let modeLabel = state.showsRemaining ? "left" : "used"
        let ws = state.workspace.trimmingCharacters(in: .whitespacesAndNewlines)
        if ws.isEmpty || ws == "NotchRelay" || ws == "No workspace" {
            return "\(state.windowLabel) · \(modeLabel)"
        }
        return "\(modeLabel) · \(ws)"
    }

    /// Seamless borderless FluxEdit light stage:
    /// Pure `#000000` along top/left/right edges dissolving organically into vertical fluted
    /// cobalt -> sky-blue light curtains and a warm peach/pink center glow at the bottom.
    private func seamlessFlutedStage(state: NotchRelayIslandAttributes.ContentState) -> some View {
        let visibleGauges = Array(state.gauges.prefix(4))

        return ZStack {
            ZStack {
                RadialGradient(
                    colors: [
                        skyBlue.opacity(0.56),
                        deepCobalt.opacity(0.46),
                        deepCobalt.opacity(0.16),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.82),
                    startRadius: 6,
                    endRadius: 195
                )

                GeometryReader { geo in
                    let ribCount = 38
                    HStack(spacing: 0) {
                        ForEach(0..<ribCount, id: \.self) { idx in
                            let t = abs(Double(idx) - Double(ribCount - 1) / 2.0) / (Double(ribCount) / 2.0)
                            let falloff = pow(max(0, 1.0 - t), 1.45)
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    skyGlow.opacity(0.18 * falloff),
                                    iceWhite.opacity(0.10 * falloff),
                                    Color.clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .allowsHitTesting(false)

                RadialGradient(
                    colors: [
                        warmPeach.opacity(0.40),
                        hotPink.opacity(0.24),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 1.08),
                    startRadius: 2,
                    endRadius: 112
                )
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white.opacity(0.45), location: 0.24),
                        .init(color: .white, location: 0.62),
                        .init(color: .white.opacity(0.92), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white, location: 0.14),
                            .init(color: .white, location: 0.86),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
            }
            .allowsHitTesting(false)

            if visibleGauges.isEmpty {
                VStack(spacing: 4) {
                    Text("No active subscriptions")
                        .font(.system(size: 13, weight: .regular, design: .serif))
                        .foregroundStyle(iceWhite.opacity(0.88))
                    Text("Run Antigravity, Codex CLI, or Claude Code locally")
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(iceWhite.opacity(0.54))
                }
                .padding(.vertical, 24)
            } else {
                HStack(spacing: 0) {
                    ForEach(visibleGauges) { gauge in
                        glassGaugePod(gauge: gauge, compact: visibleGauges.count >= 4)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 17)
                .padding(.top, 10)
                .padding(.bottom, 18)
            }
        }
    }

    private func glassGaugePod(gauge: NotchRelayIslandGauge, compact: Bool) -> some View {
        let innerClamped = Double(min(max(gauge.percent, 0), 100)) / 100.0
        let innerColor = accentFor(agentRaw: gauge.agentRaw, isWarning: gauge.isWarning, isSecondary: false)
        let hasOuter = gauge.secondaryPercent != nil
        let outerClamped = Double(min(max(gauge.secondaryPercent ?? 0, 0), 100)) / 100.0
        let outerColor = gauge.secondaryIsWarning ? hotPink : skyBlue.opacity(0.92)
        let outerSize: CGFloat = compact ? 44 : 48
        let ringWidth: CGFloat = hasOuter ? 2.8 : 3.0
        let innerSize: CGFloat = hasOuter ? (outerSize - ringWidth * 2 - 5.2) : outerSize

        return VStack(spacing: 5.5) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                iceWhite.opacity(0.14),
                                iceWhite.opacity(0.03)
                            ],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: outerSize * 0.6
                        )
                    )

                // Outer ring (大圈): Weekly (7d) quota
                if hasOuter {
                    Circle()
                        .stroke(iceWhite.opacity(0.11), lineWidth: ringWidth)

                    Circle()
                        .trim(from: 0, to: max(0.04, outerClamped))
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: [
                                    gauge.secondaryIsWarning ? warmPeach : deepCobalt.opacity(0.9),
                                    outerColor,
                                    gauge.secondaryIsWarning ? warmPeach : skyGlow.opacity(0.85)
                                ]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .shadow(color: outerColor.opacity(0.55), radius: 3.5)
                }

                // Inner ring (小圈): 5h quota (or single full ring when no weekly window exists)
                ZStack {
                    Circle()
                        .stroke(iceWhite.opacity(0.14), lineWidth: ringWidth)

                    Circle()
                        .trim(from: 0, to: max(0.04, innerClamped))
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: [skyBlue.opacity(0.85), innerColor, skyBlue.opacity(0.85)]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .shadow(color: innerColor.opacity(0.65), radius: 3.5)

                    Image(systemName: symbolFor(agentRaw: gauge.agentRaw))
                        .font(.system(size: hasOuter ? (compact ? 10.5 : 11.5) : (compact ? 12 : 13.5), weight: .regular))
                        .foregroundStyle(iceWhite.opacity(0.94))
                }
                .frame(width: innerSize, height: innerSize)
            }
            .frame(width: outerSize, height: outerSize)

            Text("\(gauge.percent)%")
                .font(.system(size: compact ? 15.5 : 17.5, weight: .regular, design: .serif))
                .monospacedDigit()
                .foregroundStyle(gauge.isWarning ? warmPeach : iceWhite)

            VStack(spacing: 1.5) {
                if let secPct = gauge.secondaryPercent {
                    let secTag = gauge.secondaryLabel ?? "7d"
                    HStack(spacing: 3) {
                        Text(gauge.title)
                            .foregroundStyle(iceWhite.opacity(0.86))
                        Text("·")
                            .foregroundStyle(iceWhite.opacity(0.42))
                        Text("\(secTag) \(secPct)%")
                            .foregroundStyle(gauge.secondaryIsWarning ? warmPeach : skyGlow.opacity(0.90))
                    }
                    .font(.system(size: compact ? 8.6 : 9.2, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                } else {
                    Text(gauge.title)
                        .font(.system(size: compact ? 8.8 : 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(iceWhite.opacity(0.84))
                        .lineLimit(1)
                }

                Text(gauge.subtitle)
                    .font(.system(size: compact ? 8.0 : 8.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(iceWhite.opacity(0.52))
                    .lineLimit(1)
            }
        }
    }

    private func miniGlassRing(
        agentRaw: String,
        pct: Int,
        isWarning: Bool,
        secondaryPct: Int? = nil,
        secondaryIsWarning: Bool = false
    ) -> some View {
        let clamped = Double(min(max(pct, 0), 100)) / 100.0
        let color = accentFor(agentRaw: agentRaw, isWarning: isWarning, isSecondary: false)
        let hasOuter = secondaryPct != nil
        let outerClamped = Double(min(max(secondaryPct ?? 0, 0), 100)) / 100.0
        let outerColor = secondaryIsWarning ? hotPink : skyBlue.opacity(0.88)

        return ZStack {
            Circle()
                .fill(iceWhite.opacity(0.07))

            if hasOuter {
                Circle()
                    .stroke(iceWhite.opacity(0.12), lineWidth: 1.8)
                Circle()
                    .trim(from: 0, to: max(0.06, outerClamped))
                    .stroke(outerColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            ZStack {
                Circle()
                    .stroke(iceWhite.opacity(0.18), lineWidth: hasOuter ? 1.8 : 2.0)
                Circle()
                    .trim(from: 0, to: max(0.06, clamped))
                    .stroke(color, style: StrokeStyle(lineWidth: hasOuter ? 1.8 : 2.0, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbolFor(agentRaw: agentRaw))
                    .font(.system(size: hasOuter ? 6.5 : 8, weight: .semibold))
                    .foregroundStyle(iceWhite)
            }
            .frame(width: hasOuter ? 15.5 : 20, height: hasOuter ? 15.5 : 20)
        }
        .frame(width: hasOuter ? 21.5 : 20, height: hasOuter ? 21.5 : 20)
    }

    private func symbolFor(agentRaw: String) -> String {
        switch agentRaw {
        case "agy": return "sparkles"
        case "codex": return "cpu"
        case "claude": return "asterisk"
        default: return "circle.grid.2x2"
        }
    }

    private func accentFor(agentRaw: String, isWarning: Bool, isSecondary: Bool) -> Color {
        if isWarning { return hotPink }
        if isSecondary { return hotPink.opacity(0.88) }
        switch agentRaw {
        case "agy": return skyGlow
        case "codex": return iceWhite
        case "claude": return hotPink
        default: return skyGlow
        }
    }
}
