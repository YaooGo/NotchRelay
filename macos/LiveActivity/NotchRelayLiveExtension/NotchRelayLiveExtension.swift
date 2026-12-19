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
                .padding(.trailing, 5)
            } compactTrailing: {
                Text("\(context.state.activePercent)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(context.state.activeIsWarning ? hotPink : iceWhite.opacity(0.94))
                    .padding(.leading, 3)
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

    /// Real-sun circadian sky palette for the Dynamic Island's borderless fluted-glass stage.
    private struct IslandSkyColors {
        let zenith: Color
        let midSky: Color
        let horizonSun: Color
        let sunX: Double
    }

    private func islandSky(for rawHour: Double) -> IslandSkyColors {
        struct Stop {
            let h: Double
            let z: (Double, Double, Double)
            let m: (Double, Double, Double)
            let s: (Double, Double, Double)
            let x: Double
        }
        let stops: [Stop] = [
            Stop(h: 0.0,   z: (18, 44, 122),  m: (12, 112, 178), s: (118, 92, 196),  x: 0.50),
            Stop(h: 5.5,   z: (42, 98, 186),  m: (92, 168, 224), s: (255, 132, 44),  x: 0.28),
            Stop(h: 7.5,   z: (58, 158, 226), m: (132, 206, 244), s: (255, 164, 56), x: 0.34),
            Stop(h: 10.0,  z: (16, 152, 214), m: (108, 212, 252), s: (255, 222, 142), x: 0.44),
            Stop(h: 12.5,  z: (5, 147, 198),  m: (96, 214, 255), s: (216, 244, 255), x: 0.50),
            Stop(h: 15.5,  z: (24, 138, 214), m: (116, 198, 242), s: (255, 192, 78), x: 0.62),
            Stop(h: 18.25, z: (26, 78, 192),  m: (68, 136, 222), s: (255, 116, 34),  x: 0.66),
            Stop(h: 20.5,  z: (20, 50, 136),  m: (18, 108, 178), s: (182, 86, 146),  x: 0.54),
            Stop(h: 24.0,  z: (18, 44, 122),  m: (12, 112, 178), s: (118, 92, 196),  x: 0.50),
        ]
        let mod = rawHour.truncatingRemainder(dividingBy: 24.0)
        let hr = mod < 0 ? mod + 24.0 : mod
        func lerpC(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> Color {
            Color(
                red: (a.0 + (b.0 - a.0) * t) / 255.0,
                green: (a.1 + (b.1 - a.1) * t) / 255.0,
                blue: (a.2 + (b.2 - a.2) * t) / 255.0
            )
        }
        for i in 0..<(stops.count - 1) {
            let s0 = stops[i]
            let s1 = stops[i + 1]
            if hr >= s0.h && hr <= s1.h {
                let t = (hr - s0.h) / max(0.001, s1.h - s0.h)
                return IslandSkyColors(
                    zenith: lerpC(s0.z, s1.z, t),
                    midSky: lerpC(s0.m, s1.m, t),
                    horizonSun: lerpC(s0.s, s1.s, t),
                    sunX: s0.x + (s1.x - s0.x) * t
                )
            }
        }
        return IslandSkyColors(zenith: deepCobalt, midSky: skyBlue, horizonSun: warmPeach, sunX: 0.5)
    }

    /// Borderless FluxEdit-inspired fluted frosted glass (长虹磨砂玻璃) light stage synced to real local sun:
    /// Zero inner boxes or borders — pure `#000000` top & side edges dissolve seamlessly into
    /// real-sun time-of-day sky curtains (sunrise orange -> noon sky blue -> sunset orange -> night sapphire).
    private func seamlessFlutedStage(state: NotchRelayIslandAttributes.ContentState) -> some View {
        let visibleGauges = Array(state.gauges.prefix(3))
        let sky = islandSky(for: state.skyHour)

        return ZStack {
            // Borderless ambient light + soft fluted frosted glass refraction (ZERO inner box/border)
            ZStack {
                // 1. Time-of-day sky luminous field rising smoothly from below
                RadialGradient(
                    stops: [
                        .init(color: sky.midSky.opacity(0.62), location: 0.0),
                        .init(color: sky.zenith.opacity(0.52), location: 0.42),
                        .init(color: sky.zenith.opacity(0.14), location: 0.82),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.5, y: 0.88),
                    startRadius: 4,
                    endRadius: 215
                )

                // 2. Real-sun horizon glow (sunrise tangerine -> noon sunlit -> sunset orange -> night moonlight)
                RadialGradient(
                    stops: [
                        .init(color: sky.horizonSun.opacity(0.68), location: 0.0),
                        .init(color: sky.horizonSun.opacity(0.36), location: 0.36),
                        .init(color: sky.midSky.opacity(0.18), location: 0.68),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: UnitPoint(x: sky.sunX, y: 1.12),
                    startRadius: 2,
                    endRadius: 132
                )

                // 3. Soft vertical fluted frosted glass ribs (长虹磨砂玻璃) refracting the sky & sun light
                GeometryReader { geo in
                    let ribCount = 46
                    HStack(spacing: 0) {
                        ForEach(0..<ribCount, id: \.self) { idx in
                            let centerDist = abs(Double(idx) - Double(ribCount - 1) / 2.0) / (Double(ribCount) / 2.0)
                            let falloff = pow(max(0, 1.0 - centerDist), 1.25)
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.16 * falloff), location: 0.0),
                                    .init(color: Color.clear, location: 0.22),
                                    .init(color: sky.midSky.opacity(0.22 * falloff), location: 0.52),
                                    .init(color: iceWhite.opacity(0.14 * falloff), location: 0.68),
                                    .init(color: Color.black.opacity(0.14 * falloff), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: 0.65)
                }
                .allowsHitTesting(false)

                // 4. Creamy frosted mist diffusion softening the center light
                RadialGradient(
                    colors: [
                        iceWhite.opacity(0.14),
                        sky.midSky.opacity(0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.72),
                    startRadius: 4,
                    endRadius: 150
                )
            }
            // Seamless organic vignette dissolving top & left/right edges into pure #000000
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white.opacity(0.28), location: 0.16),
                        .init(color: .white.opacity(0.82), location: 0.48),
                        .init(color: .white, location: 0.80),
                        .init(color: .white.opacity(0.95), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white.opacity(0.55), location: 0.10),
                            .init(color: .white, location: 0.24),
                            .init(color: .white, location: 0.76),
                            .init(color: .white.opacity(0.55), location: 0.90),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
            }
            .allowsHitTesting(false)

            // Foreground: Spacious 5H open-bottom gauges + sleek 7d bottom bars floating directly over light
            if visibleGauges.isEmpty {
                VStack(spacing: 4) {
                    Text("No active subscriptions")
                        .font(.system(size: 13, weight: .regular, design: .serif))
                        .foregroundStyle(iceWhite.opacity(0.88))
                    Text("Run Antigravity, Codex CLI, or Claude Code locally")
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(iceWhite.opacity(0.54))
                }
                .padding(.vertical, 26)
            } else {
                HStack(spacing: 8) {
                    ForEach(visibleGauges) { gauge in
                        glassGaugePod(gauge: gauge, compact: visibleGauges.count >= 4)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 18)
            }
        }
    }

    private func glassGaugePod(gauge: NotchRelayIslandGauge, compact: Bool) -> some View {
        let clamped5h = Double(min(max(gauge.percent, 0), 100)) / 100.0
        let ringColor = accentFor(agentRaw: gauge.agentRaw, isWarning: gauge.isWarning, isSecondary: false)
        let ringSize: CGFloat = compact ? 48 : 54
        let arcSpan: Double = 0.78 // 280° Apple Watch open-bottom gauge arc

        return VStack(spacing: 5) {
            // Open-bottom 280° 5H gauge ring with centered brand emblem & crisp `5H` badge in the bottom notch
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                iceWhite.opacity(0.15),
                                iceWhite.opacity(0.03)
                            ],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: ringSize * 0.56
                        )
                    )
                    .padding(4)

                // Open-bottom track
                Circle()
                    .trim(from: 0, to: arcSpan)
                    .stroke(
                        iceWhite.opacity(0.16),
                        style: StrokeStyle(lineWidth: 4.4, lineCap: .round)
                    )
                    .rotationEffect(.degrees(129.6))

                // Active 5H arc fill
                if clamped5h > 0 {
                    Circle()
                        .trim(from: 0, to: max(0.04, clamped5h * arcSpan))
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: [
                                    ringColor.opacity(0.78),
                                    ringColor,
                                    iceWhite.opacity(0.95)
                                ]),
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(280)
                            ),
                            style: StrokeStyle(lineWidth: 4.4, lineCap: .round)
                        )
                        .rotationEffect(.degrees(129.6))
                        .shadow(color: ringColor.opacity(0.65), radius: 5)
                }

                agentEmblem(agentRaw: gauge.agentRaw, size: compact ? 14 : 16)
                    .foregroundStyle(iceWhite.opacity(0.95))
                    .offset(y: -2)

                // Crisp `5H` badge seated right in the bottom opening of the ring
                Text("5H")
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(gauge.isWarning ? warmPeach : skyGlow)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.55))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(iceWhite.opacity(0.18), lineWidth: 0.5)
                            )
                    )
                    .offset(y: ringSize * 0.44)
            }
            .frame(width: ringSize, height: ringSize)
            .padding(.bottom, 2)

            // Main 5H percentage
            Text("\(gauge.percent)%")
                .font(.system(size: compact ? 16.5 : 18.5, weight: .regular, design: .serif))
                .monospacedDigit()
                .foregroundStyle(gauge.isWarning ? warmPeach : iceWhite)

            // Agent name + 5H reset countdown
            HStack(spacing: 3) {
                Text(gauge.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(iceWhite.opacity(0.90))
                Text("·")
                    .foregroundStyle(iceWhite.opacity(0.38))
                Text(gauge.subtitle)
                    .foregroundStyle(iceWhite.opacity(0.56))
            }
            .font(.system(size: 8.6, design: .monospaced))
            .monospacedDigit()
            .lineLimit(1)

            // Sleek bottom Weekly (7d) mini fuel bar
            if let secPct = gauge.secondaryPercent {
                let secTag = gauge.secondaryLabel ?? "7d"
                let secFraction = Double(min(max(secPct, 0), 100)) / 100.0
                VStack(spacing: 3) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(iceWhite.opacity(0.15))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: gauge.secondaryIsWarning
                                            ? [hotPink, warmPeach]
                                            : [skyBlue, skyGlow],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(5, geo.size.width * CGFloat(secFraction)))
                                .shadow(
                                    color: (gauge.secondaryIsWarning ? hotPink : skyBlue).opacity(0.55),
                                    radius: 3
                                )
                        }
                    }
                    .frame(height: 3.6)

                    HStack {
                        Text(secTag)
                            .foregroundStyle(iceWhite.opacity(0.50))
                        Spacer(minLength: 2)
                        Text("\(secPct)%")
                            .fontWeight(gauge.secondaryIsWarning ? .bold : .medium)
                            .foregroundStyle(gauge.secondaryIsWarning ? warmPeach : iceWhite.opacity(0.76))
                    }
                    .font(.system(size: 8.0, design: .monospaced))
                    .monospacedDigit()
                }
                .frame(width: 68)
                .padding(.top, 2)
            } else {
                VStack(spacing: 3) {
                    Capsule()
                        .fill(iceWhite.opacity(0.12))
                        .frame(height: 3.6)
                    HStack {
                        Text("7d")
                            .foregroundStyle(iceWhite.opacity(0.36))
                        Spacer(minLength: 2)
                        Text("—")
                            .foregroundStyle(iceWhite.opacity(0.36))
                    }
                    .font(.system(size: 8.0, design: .monospaced))
                }
                .frame(width: 68)
                .padding(.top, 2)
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

        return ZStack {
            Circle()
                .fill(iceWhite.opacity(0.08))
                .padding(1.5)
            Circle()
                .stroke(iceWhite.opacity(0.18), lineWidth: 2.1)
                .padding(1.5)
            Circle()
                .trim(from: 0, to: max(0.06, clamped))
                .stroke(color, style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1.5)
            agentEmblem(agentRaw: agentRaw, size: 9.5)
                .foregroundStyle(iceWhite)
        }
        .frame(width: 21, height: 21)
    }

    @ViewBuilder
    private func agentEmblem(agentRaw: String, size: CGFloat) -> some View {
        if agentRaw == "codex" {
            IslandOpenAIBlossomShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.0, size * 0.088), lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        } else {
            Image(systemName: symbolFor(agentRaw: agentRaw))
                .font(.system(size: size * 0.86, weight: .medium))
        }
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

/// Exact 6-fold interlocking hexagonal OpenAI blossom mark for the Dynamic Island extension.
private struct IslandOpenAIBlossomShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let a: CGFloat = 0.22
        let r: CGFloat = 0.38
        let yc: CGFloat = 0.42
        let xc = -a + r

        let c60: CGFloat = 0.5
        let s60: CGFloat = sqrt(3.0) / 2.0
        let c1x = xc * c60 + yc * s60
        let c1y = -xc * s60 + yc * c60

        let dx = c1x - xc
        let dy = c1y - yc
        let dist = hypot(dx, dy)
        let dirAngle = atan2(dy, dx)
        let halfChordAngle = acos(min(1.0, max(-1.0, dist / (2.0 * r))))
        let endAngle = dirAngle + halfChordAngle

        let outer = hypot(xc, yc) + r
        let scale = (min(rect.width, rect.height) * 0.45) / outer

        let cgPath = CGMutablePath()
        for k in 0..<6 {
            let ang = -CGFloat(k) * (.pi / 3.0)
            var t = CGAffineTransform(translationX: cx, y: cy)
            t = t.scaledBy(x: scale, y: -scale)
            t = t.rotated(by: ang)

            let sub = CGMutablePath()
            sub.move(to: CGPoint(x: -a, y: -a / sqrt(3.0)))
            sub.addLine(to: CGPoint(x: -a, y: yc))
            sub.addArc(
                center: CGPoint(x: xc, y: yc),
                radius: r,
                startAngle: .pi,
                endAngle: endAngle,
                clockwise: true
            )
            cgPath.addPath(sub, transform: t)
        }
        return Path(cgPath)
    }
}
