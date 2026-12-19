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
    /// matching macOS 27's native Dynamic Island pill proportions (like NetEase Cloud Music).
    var compactPillWidth: CGFloat {
        switch kind {
        case .floatingPill:
            return max(pillWidth + 96, 156)
        case .classicNotch:
            return max(pillWidth + 88, 260)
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
            return max(pillWidth + 12, 180)
        case .virtualPill:
            return 16
        }
    }

    var pillBottomY: CGFloat {
        pillTopInset + pillHeight
    }

    /// Y coordinate where the Liquid Glass card rests cleanly underneath the floating black pill.
    var expandedCardTopY: CGFloat {
        pillBottomY + 14
    }
}

/// True 120fps GPU-accelerated Apple-style liquid droplet metaball layer.
///
/// Uses a blurred + `alphaThreshold` SwiftUI `Canvas` as a crisp silhouette `.mask` over a
/// luminous Ice White (#FCFFFF) -> Sky Blue (#0593C6) -> Hot Pink (#D83995) gradient, producing
/// authentic concave liquid meniscus shoulders pulling smoothly out from beneath the black pill.
struct LiquidDropletMorphLayer: View {
    /// Linear normalized animation progress in `[0, 1]`.
    let progress: CGFloat
    let cutout: DisplayCutoutGeometry
    let targetCardSize: CGSize

    var body: some View {
        let p = min(max(progress, 0), 1)

        // Visible during the entire liquid transition (ooze out -> bloom -> dissolve into glass).
        let liquidOpacity: Double = {
            if p <= 0.004 || p >= 0.96 { return 0 }
            let fadeIn = min(p / 0.08, 1.0)
            let fadeOut = p > 0.56 ? max(0, 1.0 - (p - 0.56) / 0.36) : 1.0
            return Double(fadeIn * fadeOut) * 0.94
        }()

        if liquidOpacity > 0.005 {
            // Smooth ease-out curve for the droplet descent & bloom.
            let dropEase = 1.0 - pow(1.0 - p, 2.7)
            let cardW = max(targetCardSize.width, 452)
            let cardH = max(targetCardSize.height, 198)

            // Gradient-filled liquid droplet masked by the live metaball Canvas.
            ZStack {
                LinearGradient(
                    colors: [
                        ThemePalette.iceWhite,
                        ThemePalette.skyHighlight,
                        ThemePalette.skyBlue,
                        ThemePalette.hotPink.opacity(0.92)
                    ],
                    startPoint: UnitPoint(x: 0.25, y: 0.05),
                    endPoint: UnitPoint(x: 0.85, y: 0.95)
                )
                // Soft inner top sheen so the droplet looks 3D and glossy like liquid glass.
                RadialGradient(
                    colors: [
                        ThemePalette.iceWhite.opacity(0.75),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.42, y: 0.18),
                    startRadius: 2,
                    endRadius: 120
                )
            }
            .mask {
                Canvas { ctx, size in
                    let midX = size.width / 2.0

                    // 1. Anchor blob tucked right behind the black Dynamic Island pill.
                    //    Its width & slight downward swell create the concave meniscus shoulders!
                    let anchorW = min(cutout.compactPillWidth * 0.72, 114)
                    let neckPull = sin(min(p / 0.72, 1.0) * .pi)
                    let anchorH = cutout.pillHeight + neckPull * 10.0
                    let anchorRect = CGRect(
                        x: midX - anchorW / 2.0,
                        y: cutout.pillTopInset + 1.0,
                        width: anchorW,
                        height: anchorH
                    )

                    // 2. Main liquid droplet oozing down from underneath the black pill,
                    //    starting as a lush cloud/drop (just like Image #1) and expanding
                    //    seamlessly into the Liquid Glass card's exact footprint.
                    let startW: CGFloat = 78
                    let midBoost = sin(min(p / 0.78, 1.0) * .pi) * 34.0
                    let dropW = startW + (cardW - startW) * pow(dropEase, 1.35) + midBoost * (1.0 - dropEase)
                    let startH: CGFloat = 28
                    let dropH = startH + (cardH - startH) * pow(dropEase, 1.55) + neckPull * 24.0

                    let startTopY = cutout.pillTopInset + 6.0
                    let endTopY = cutout.expandedCardTopY
                    let dropTopY = startTopY + (endTopY - startTopY) * min(1.0, dropEase * 1.18)

                    let dropRect = CGRect(
                        x: midX - dropW / 2.0,
                        y: dropTopY,
                        width: dropW,
                        height: dropH
                    )

                    // 3. Meniscus bridge connecting the pill underside and the droplet shoulders
                    //    for p in 0.05...0.64, pinching cleanly off as the card opens.
                    let bridgeStrength = max(0, sin(min(p / 0.66, 1.0) * .pi))
                    let bridgeW = max(24, anchorW * 0.86 * bridgeStrength)
                    let bridgeTop = cutout.pillBottomY - 12.0
                    let bridgeBottom = dropTopY + min(dropH * 0.42, 34.0)
                    let bridgeH = max(14, bridgeBottom - bridgeTop)
                    let bridgeRect = CGRect(
                        x: midX - bridgeW / 2.0,
                        y: bridgeTop,
                        width: bridgeW,
                        height: bridgeH
                    )

                    // Crisp GPU metaball merge: blur + alphaThreshold fuses overlapping shapes
                    // into smooth concave liquid shoulders with zero sharp corners.
                    ctx.drawLayer { layer in
                        layer.addFilter(.alphaThreshold(min: 0.48, color: .white))
                        layer.addFilter(.blur(radius: 15))

                        layer.fill(
                            Path(roundedRect: anchorRect, cornerRadius: anchorH / 2.0),
                            with: .color(.white)
                        )
                        if bridgeStrength > 0.04 {
                            layer.fill(
                                Path(roundedRect: bridgeRect, cornerRadius: min(bridgeW, bridgeH) / 2.0),
                                with: .color(.white)
                            )
                        }
                        let dropCorner = min(dropH / 2.0, 28.0 + (1.0 - dropEase) * 20.0)
                        layer.fill(
                            Path(roundedRect: dropRect, cornerRadius: dropCorner),
                            with: .color(.white)
                        )
                    }
                }
            }
            .shadow(color: ThemePalette.skyBlue.opacity(0.32 * liquidOpacity), radius: 14, y: 6)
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
        let earWidth = max((cutout.compactPillWidth - cutout.cameraClearanceWidth) / 2.0, 38)

        HStack(spacing: 0) {
            // Leading ear: mini progress ring with brand icon
            HStack(spacing: 4) {
                compactMiniRing
            }
            .frame(width: earWidth, alignment: .leading)
            .padding(.leading, 8)

            // Center dead-zone: sits cleanly over the hardware Dynamic Island camera cutout
            Color.clear
                .frame(width: max(cutout.cameraClearanceWidth - 16, 48))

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
            .frame(width: earWidth, alignment: .trailing)
            .padding(.trailing, 9)
        }
        .frame(width: cutout.compactPillWidth, height: cutout.pillHeight)
    }

    private var secondaryPercent: Double? {
        guard let sec = activeSummary?.rateLimitSecondary else { return nil }
        return displayMode.displayPercent(usedPercent: sec.usedPercent)
    }

    private var secondaryIsWarning: Bool {
        guard let sec = activeSummary?.rateLimitSecondary else { return false }
        return displayMode.isWarning(usedPercent: sec.usedPercent)
    }

    private var compactMiniRing: some View {
        let colors = ThemePalette.ringColors(for: activeAgent, isWarning: isWarning)
        let trimEnd = headlinePercent > 0 ? max(0.06, headlinePercent / 100.0) : 0
        let hasOuter = secondaryPercent != nil
        let outerColors = ThemePalette.ringColors(for: activeAgent, isWarning: secondaryIsWarning, isSecondaryWindow: true)
        let outerTrim = (secondaryPercent ?? 0) > 0 ? max(0.06, (secondaryPercent ?? 0) / 100.0) : 0

        return ZStack {
            if hasOuter {
                Circle()
                    .stroke(ThemePalette.iceWhite.opacity(0.14), lineWidth: 1.8)
                if outerTrim > 0 {
                    Circle()
                        .trim(from: 0, to: outerTrim)
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: outerColors + [outerColors[0]]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }
            }

            ZStack {
                Circle()
                    .stroke(ThemePalette.iceWhite.opacity(0.18), lineWidth: hasOuter ? 1.8 : 2.2)

                if trimEnd > 0 {
                    Circle()
                        .trim(from: 0, to: trimEnd)
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: colors + [colors[0]]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: hasOuter ? 1.8 : 2.2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }

                AgentBrandIcon(agent: activeAgent, size: hasOuter ? 7.5 : 9.5)
                    .foregroundStyle(ThemePalette.iceWhite.opacity(0.95))
            }
            .frame(width: hasOuter ? 15.5 : 20, height: hasOuter ? 15.5 : 20)
        }
        .frame(width: hasOuter ? 21.5 : 20, height: hasOuter ? 21.5 : 20)
    }
}
