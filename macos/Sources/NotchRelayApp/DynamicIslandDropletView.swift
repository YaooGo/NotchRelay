import SwiftUI

/// Describes the top display cutout geometry of the target macOS screen.
struct DisplayCutoutGeometry: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// New MacBook Pro floating pill Dynamic Island (~58-59pt x 31-32pt @ top 5.5pt).
        case floatingPill
        /// Classic top-edge-attached MacBook Pro notch (~180-220pt cutout width).
        case classicNotch
        /// External monitor or non-notch Mac — renders a sleek top-center floating pill.
        case virtualPill
    }

    let kind: Kind
    /// Width of the hardware cutout itself (dead-zone in the center of the pill).
    let pillWidth: CGFloat
    /// Visual height of the compact Dynamic Island pill.
    let pillHeight: CGFloat
    /// Distance from screen top edge (`frame.maxY`) to top of the pill.
    let pillTopInset: CGFloat
    /// Total height of the top safe area / menu bar band.
    let topBandHeight: CGFloat

    static let defaultVirtual = DisplayCutoutGeometry(
        kind: .virtualPill,
        pillWidth: 58,
        pillHeight: 32,
        pillTopInset: 5.5,
        topBandHeight: 40
    )

    /// Width of the compact active Dynamic Island capsule (leading ear + camera dead-zone + trailing ear),
    /// matching macOS 27's native Dynamic Island pill proportions (like NetEase Cloud Music)
    /// and giving classic top-edge MacBook notches clean symmetrical side ears.
    var compactPillWidth: CGFloat {
        switch kind {
        case .floatingPill:
            return max(pillWidth + 96, 156)
        case .classicNotch:
            return max(pillWidth + 112, 296)
        case .virtualPill:
            return 148
        }
    }

    /// Center width reserved for the hardware camera cutout.
    var cameraClearanceWidth: CGFloat {
        switch kind {
        case .floatingPill:
            return max(pillWidth + 14, 72)
        case .classicNotch:
            return max(pillWidth + 8, 180)
        case .virtualPill:
            return 16
        }
    }

    var pillBottomY: CGFloat {
        pillTopInset + pillHeight
    }

    /// Y coordinate where the Liquid Glass card rests cleanly underneath the black notch / pill.
    var expandedCardTopY: CGFloat {
        switch kind {
        case .classicNotch:
            return pillBottomY + 10
        case .floatingPill, .virtualPill:
            return pillBottomY + 14
        }
    }
}

/// Authentic top-edge-attached MacBook notch silhouette (macOS 12+ compatible):
/// flush flat top bezel edge with subtle outward concave shoulder fillets and smooth bottom corners.
struct ClassicNotchShape: Shape {
    var topEarRadius: CGFloat = 6
    var bottomRadius: CGFloat = 11

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let tr = min(topEarRadius, w * 0.12, h * 0.35)
        let br = min(bottomRadius, max(0, (w - tr * 2) * 0.35), max(0, h - tr))

        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        // Top-left concave outer shoulder flaring seamlessly into the top screen bezel
        p.addQuadCurve(
            to: CGPoint(x: tr, y: tr),
            control: CGPoint(x: tr, y: 0)
        )
        p.addLine(to: CGPoint(x: tr, y: h - br))
        // Bottom-left rounded corner
        p.addQuadCurve(
            to: CGPoint(x: tr + br, y: h),
            control: CGPoint(x: tr, y: h)
        )
        p.addLine(to: CGPoint(x: w - tr - br, y: h))
        // Bottom-right rounded corner
        p.addQuadCurve(
            to: CGPoint(x: w - tr, y: h - br),
            control: CGPoint(x: w - tr, y: h)
        )
        p.addLine(to: CGPoint(x: w - tr, y: tr))
        // Top-right concave outer shoulder flaring seamlessly into the top screen bezel
        p.addQuadCurve(
            to: CGPoint(x: w, y: 0),
            control: CGPoint(x: w - tr, y: 0)
        )
        p.closeSubpath()
        return p
    }
}

/// Open bottom + side contour for `ClassicNotchShape` so hovering highlights the notch perimeter
/// without ever drawing a hairline across the top hardware bezel (`y = 0`).
struct ClassicNotchEdgeStroke: Shape {
    var topEarRadius: CGFloat = 6
    var bottomRadius: CGFloat = 11

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let tr = min(topEarRadius, w * 0.12, h * 0.35)
        let br = min(bottomRadius, max(0, (w - tr * 2) * 0.35), max(0, h - tr))

        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: tr, y: tr), control: CGPoint(x: tr, y: 0))
        p.addLine(to: CGPoint(x: tr, y: h - br))
        p.addQuadCurve(to: CGPoint(x: tr + br, y: h), control: CGPoint(x: tr, y: h))
        p.addLine(to: CGPoint(x: w - tr - br, y: h))
        p.addQuadCurve(to: CGPoint(x: w - tr, y: h - br), control: CGPoint(x: w - tr, y: h))
        p.addLine(to: CGPoint(x: w - tr, y: tr))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - tr, y: 0))
        return p
    }
}

/// True 120fps GPU-accelerated Apple Liquid Glass droplet metaball layer.
///
/// Models 3-stage viscous fluid physics (surface-tension swell -> concave meniscus neck pinch
/// with micro-rebound bead -> volume-conserving jelly bloom) paired with a Fresnel specular glass
/// rim, flowing vertical fluted light ribs, and a gliding caustic belly reflection.
struct LiquidDropletMorphLayer: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skyManager = CircadianSkyManager.shared

    /// Normalized fluid animation progress in `[0, 1]` (0 = inside Dynamic Island pill, 1 = landed card).
    let progress: CGFloat
    let cutout: DisplayCutoutGeometry
    let targetCardSize: CGSize
    var endTopYOverride: CGFloat? = nil

    private struct DropletGeometry {
        let anchorRect: CGRect
        let upperNeckRect: CGRect?
        let lowerNeckRect: CGRect?
        let reboundBeadRect: CGRect?
        let dropRect: CGRect
        let dropCorner: CGFloat
    }

    private func computeGeometry(in size: CGSize, p: CGFloat, inset: CGFloat) -> DropletGeometry {
        let midX = size.width / 2.0
        let cardW = max(targetCardSize.width, 452)
        let cardH = max(targetCardSize.height, 210)

        // Smooth viscous progression channels (volume-conserving vertical pull -> lateral bloom)
        let posT = 1.0 - pow(1.0 - p, 2.55)
        let widthT = pow(p, 1.35) * (3.0 - 2.0 * pow(p, 1.35))
        let heightT = 1.0 - pow(1.0 - p, 2.05)

        // Subtle inverse-coupled damped jelly settle as the droplet lands into the card footprint
        let settlePhase = max(0, (p - 0.56) / 0.44)
        let jelly = sin(settlePhase * .pi * 1.85) * exp(-4.8 * settlePhase) * 0.028

        // 1. Anchor reservoir tucked cleanly behind the black Dynamic Island pill
        let anchorPull = sin(min(p / 0.62, 1.0) * .pi)
        let anchorW = min(cutout.compactPillWidth * 0.76, 134) * (1.0 - 0.14 * anchorPull)
        let anchorH = cutout.pillHeight + anchorPull * 10.0
        let anchorRect = CGRect(
            x: midX - anchorW / 2.0,
            y: cutout.pillTopInset + 1.0,
            width: anchorW,
            height: anchorH
        ).insetBy(dx: inset, dy: inset)

        // 2. Main liquid droplet belly (starts compact & elongated vertically, blooms smoothly into card)
        let startW: CGFloat = 72
        let startH: CGFloat = 34
        let verticalStretch = sin(min(p / 0.58, 1.0) * .pi) * 26.0
        let rawDropW = (startW + (cardW - startW) * widthT) * (1.0 + jelly)
        let rawDropH = (startH + (cardH - startH) * heightT + verticalStretch * (1.0 - widthT)) * (1.0 - jelly * 0.75)

        let startTopY = cutout.pillTopInset + 5.0
        let endTopY = endTopYOverride ?? cutout.expandedCardTopY
        let dropTopY = startTopY + (endTopY - startTopY) * min(1.0, posT * 1.08)

        let dropRect = CGRect(
            x: midX - rawDropW / 2.0,
            y: dropTopY,
            width: rawDropW,
            height: rawDropH
        ).insetBy(dx: inset, dy: inset)

        // 3. Two-part hourglass meniscus neck that stretches, thins, and pinches off cleanly at p ≈ 0.54
        let neckActive = p > 0.015 && p < 0.58
        var upperNeck: CGRect? = nil
        var lowerNeck: CGRect? = nil
        if neckActive {
            let u = min(max((p - 0.015) / 0.565, 0), 1)
            // Thickest right as the drop swells out (u ≈ 0.28), then tapers smoothly to a fine waist
            let waist = pow(sin(u * .pi), 0.78) * (1.0 - 0.42 * u)
            let spanTop = cutout.pillBottomY - 10.0
            let spanBottom = dropTopY + min(rawDropH * 0.34, 34.0)
            let spanH = max(12.0, spanBottom - spanTop)

            let upperW = max(14.0, anchorW * 0.74 * waist)
            upperNeck = CGRect(
                x: midX - upperW / 2.0,
                y: spanTop,
                width: upperW,
                height: spanH * 0.58
            ).insetBy(dx: inset * 0.85, dy: inset * 0.5)

            let lowerW = max(12.0, min(rawDropW * 0.54, anchorW * 0.62) * waist)
            lowerNeck = CGRect(
                x: midX - lowerW / 2.0,
                y: spanTop + spanH * 0.36,
                width: lowerW,
                height: spanH * 0.64
            ).insetBy(dx: inset * 0.85, dy: inset * 0.5)
        }

        // 4. Tiny surface-tension rebound bead snapping back into the pill right after neck pinch
        var beadRect: CGRect? = nil
        if p > 0.44 && p < 0.70 {
            let bu = (p - 0.44) / 0.26
            let beadScale = sin(bu * .pi)
            let beadD = max(6.0, 18.0 * beadScale) - inset * 1.4
            if beadD > 2.0 {
                let beadY = (cutout.pillBottomY + 12.0) - bu * 16.0
                beadRect = CGRect(
                    x: midX - beadD / 2.0,
                    y: beadY - beadD / 2.0,
                    width: beadD,
                    height: beadD
                )
            }
        }

        let dropCorner = max(8.0, min(dropRect.height / 2.0, 36.0 + (1.0 - widthT) * 26.0) - inset)

        return DropletGeometry(
            anchorRect: anchorRect,
            upperNeckRect: upperNeck,
            lowerNeckRect: lowerNeck,
            reboundBeadRect: beadRect,
            dropRect: dropRect,
            dropCorner: dropCorner
        )
    }

    private func metaballMask(p: CGFloat, inset: CGFloat) -> some View {
        Canvas { ctx, size in
            let g = computeGeometry(in: size, p: p, inset: inset)
            ctx.drawLayer { layer in
                layer.addFilter(.alphaThreshold(min: 0.46, color: .white))
                layer.addFilter(.blur(radius: 13))

                if g.anchorRect.width > 2, g.anchorRect.height > 2 {
                    layer.fill(
                        Path(roundedRect: g.anchorRect, cornerRadius: g.anchorRect.height / 2.0),
                        with: .color(.white)
                    )
                }
                if let upper = g.upperNeckRect, upper.width > 2, upper.height > 2 {
                    layer.fill(
                        Path(roundedRect: upper, cornerRadius: min(upper.width, upper.height) / 2.0),
                        with: .color(.white)
                    )
                }
                if let lower = g.lowerNeckRect, lower.width > 2, lower.height > 2 {
                    layer.fill(
                        Path(roundedRect: lower, cornerRadius: min(lower.width, lower.height) / 2.0),
                        with: .color(.white)
                    )
                }
                if let bead = g.reboundBeadRect, bead.width > 2, bead.height > 2 {
                    layer.fill(
                        Path(ellipseIn: bead),
                        with: .color(.white)
                    )
                }
                if g.dropRect.width > 2, g.dropRect.height > 2 {
                    layer.fill(
                        Path(roundedRect: g.dropRect, cornerRadius: g.dropCorner),
                        with: .color(.white)
                    )
                }
            }
        }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        let sky = skyManager.palette
        let isDark = colorScheme == .dark

        // Smooth organic crossfade: instant silky appearance out of the pill, seamless melt into glass card.
        let liquidOpacity: Double = {
            if p <= 0.004 || p >= 0.94 { return 0 }
            let fadeIn = min(p / 0.09, 1.0)
            let fadeOut = p > 0.48 ? max(0, 1.0 - (p - 0.48) / 0.44) : 1.0
            let smoothOut = fadeOut * fadeOut * (3.0 - 2.0 * fadeOut)
            return Double(fadeIn * smoothOut) * 0.97
        }()

        if liquidOpacity > 0.005 {
            ZStack {
                // Pass 1: Luminous Apple Liquid Glass Fresnel outer rim (follows every concave meniscus curve)
                LinearGradient(
                    stops: [
                        .init(color: ThemePalette.iceWhite.opacity(isDark ? 0.62 : 0.92), location: 0.0),
                        .init(color: ThemePalette.skyHighlight.opacity(isDark ? 0.48 : 0.65), location: 0.34),
                        .init(color: sky.midSky.color.opacity(isDark ? 0.30 : 0.45), location: 0.68),
                        .init(color: ThemePalette.iceWhite.opacity(isDark ? 0.44 : 0.78), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .mask { metaballMask(p: p, inset: 0) }

                // Pass 2: Inset translucent Circadian Liquid Core + Flowing Vertical Fluted Glass Ribs + Caustic Glints
                ZStack {
                    if isDark {
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.95), location: 0.0),
                                .init(color: Color(red: 0.04, green: 0.08, blue: 0.14).opacity(0.94), location: 0.24),
                                .init(color: sky.zenith.color.opacity(0.90), location: 0.54),
                                .init(color: sky.midSky.color.opacity(0.86), location: 0.80),
                                .init(color: sky.horizonSun.color.opacity(0.88), location: 1.0)
                            ],
                            startPoint: UnitPoint(x: 0.5, y: 0.0),
                            endPoint: UnitPoint(x: sky.sunX, y: 1.0)
                        )
                    } else {
                        LinearGradient(
                            stops: [
                                .init(color: ThemePalette.iceWhite.opacity(0.96), location: 0.0),
                                .init(color: sky.midSky.color.opacity(0.82), location: 0.52),
                                .init(color: sky.horizonSun.color.opacity(0.84), location: 1.0)
                            ],
                            startPoint: UnitPoint(x: 0.45, y: 0.04),
                            endPoint: UnitPoint(x: sky.sunX, y: 0.96)
                        )
                    }

                    // Flowing vertical fluted glass refraction ribs tying the droplet to the main glass card
                    Canvas { ctx, size in
                        let ribPitch: CGFloat = 11.0
                        let drift = p * 8.0
                        let cols = Int(ceil(size.width / ribPitch))
                        for i in 0...cols {
                            let x = CGFloat(i) * ribPitch + drift.truncatingRemainder(dividingBy: ribPitch)
                            let norm = (x / max(size.width, 1)) - 0.5
                            let centerBoost = max(0.18, 1.0 - abs(norm) * 1.9)
                            let alpha = (isDark ? 0.085 : 0.14) * centerBoost
                            let rect = CGRect(x: x, y: 0, width: 3.2, height: size.height)
                            ctx.fill(Path(rect), with: .color(ThemePalette.iceWhite.opacity(alpha)))
                        }
                    }

                    // Gliding upper-shoulder wet glass specular highlight
                    RadialGradient(
                        colors: [
                            ThemePalette.iceWhite.opacity(isDark ? 0.36 : 0.78),
                            ThemePalette.skyHighlight.opacity(isDark ? 0.12 : 0.22),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.44, y: 0.12 + Double(p) * 0.18),
                        startRadius: 2,
                        endRadius: 145
                    )

                    // Bottom droplet belly lens caustic focus
                    RadialGradient(
                        colors: [
                            sky.horizonSun.color.opacity(isDark ? 0.34 : 0.42),
                            ThemePalette.iceWhite.opacity(isDark ? 0.16 : 0.32),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.50, y: 0.28 + Double(p) * 0.52),
                        startRadius: 4,
                        endRadius: 120
                    )
                }
                .mask { metaballMask(p: p, inset: 1.35) }
            }
            .shadow(
                color: (isDark ? sky.midSky.color : ThemePalette.skyBlue).opacity(0.32 * liquidOpacity),
                radius: 20,
                y: 9
            )
            .opacity(liquidOpacity)
            .allowsHitTesting(false)
        }
    }
}

/// Compact Apple-style Dynamic Island live pill content (similar to NetEase Cloud Music on macOS 27).
///
/// Renders a solid `#000000` capsule flush with the hardware cutout:
/// - Leading ear: active subscription's mini circular progress ring + brand icon
/// - Center dead-zone: pure `#000000` seamlessly absorbing the hardware camera pill
/// - Trailing ear: live headline percentage
struct DynamicIslandCompactContent: View {
    let cutout: DisplayCutoutGeometry
    let activeSummary: UsageSummary?
    let availableSummaries: [UsageSummary]
    let fallbackAgent: AgentKind
    var displayMode: QuotaDisplayMode = .remaining

    private var activeAgent: AgentKind {
        activeSummary?.agent ?? fallbackAgent
    }

    private var rawUsedPercent: Double {
        guard let activeSummary else { return 0 }
        let raw = activeSummary.rateLimitPrimary?.usedPercent ?? activeSummary.budgetUsedPercent
        return min(max(raw, 0), 100)
    }

    private var headlinePercent: Double {
        displayMode.displayPercent(usedPercent: rawUsedPercent)
    }

    private var isWarning: Bool {
        displayMode.isWarning(usedPercent: rawUsedPercent)
    }

    var body: some View {
        let isClassicNotch = (cutout.kind == .classicNotch)
        let leadingPad: CGFloat = isClassicNotch ? 13 : 8
        let trailingPad: CGFloat = isClassicNotch ? 13 : 9
        let earWidth = max((cutout.compactPillWidth - cutout.cameraClearanceWidth) / 2.0, 38)

        HStack(spacing: 0) {
            // Leading ear: mini progress ring with brand icon
            HStack(spacing: 4) {
                compactMiniRing
            }
            .padding(.leading, leadingPad)
            .frame(width: earWidth, alignment: .leading)

            // Center dead-zone: sits cleanly over the hardware Dynamic Island / Notch camera cutout
            Color.clear
                .frame(width: cutout.cameraClearanceWidth)

            // Trailing ear: bold tabular percentage
            HStack(spacing: 4) {
                if activeSummary != nil {
                    Text(String(format: "%.0f%%", headlinePercent))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            isWarning
                                ? ThemePalette.pinkHighlight
                                : ThemePalette.iceWhite.opacity(0.95)
                        )
                        .lineLimit(1)
                } else {
                    Text("–")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(ThemePalette.iceWhite.opacity(0.55))
                }
            }
            .padding(.trailing, trailingPad)
            .frame(width: earWidth, alignment: .trailing)
        }
        .frame(width: cutout.compactPillWidth, height: cutout.pillHeight)
    }

    private var compactMiniRing: some View {
        let colors = ThemePalette.ringColors(for: activeAgent, isWarning: isWarning)
        let trimEnd = headlinePercent > 0 ? max(0.06, headlinePercent / 100.0) : 0

        return ZStack {
            Circle()
                .stroke(ThemePalette.iceWhite.opacity(0.18), lineWidth: 2.2)

            if trimEnd > 0 {
                Circle()
                    .trim(from: 0, to: trimEnd)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: colors + [colors[0]]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            AgentBrandIcon(agent: activeAgent, size: 9.5)
                .foregroundStyle(ThemePalette.iceWhite.opacity(0.95))
        }
        .frame(width: 20, height: 20)
    }
}
