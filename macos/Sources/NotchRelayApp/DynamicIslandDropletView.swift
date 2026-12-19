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
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skyManager = CircadianSkyManager.shared

    /// Linear normalized animation progress in `[0, 1]`.
    let progress: CGFloat
    let cutout: DisplayCutoutGeometry
    let targetCardSize: CGSize
    var endTopYOverride: CGFloat? = nil

    var body: some View {
        let p = min(max(progress, 0), 1)
        let sky = skyManager.palette
        let isDark = colorScheme == .dark

        // Visible during the entire liquid transition (ooze out -> meniscus pinch -> dissolve into glass).
        let liquidOpacity: Double = {
            if p <= 0.004 || p >= 0.94 { return 0 }
            let fadeIn = min(p / 0.10, 1.0)
            let fadeOut = p > 0.52 ? max(0, 1.0 - (p - 0.52) / 0.40) : 1.0
            return Double(fadeIn * fadeOut) * 0.95
        }()

        if liquidOpacity > 0.005 {
            // Smooth ease-out curve for the droplet descent & bloom.
            let dropEase = 1.0 - pow(1.0 - p, 2.6)
            let cardW = max(targetCardSize.width, 452)
            let cardH = max(targetCardSize.height, 210)

            // Unified Circadian Liquid Glass droplet (obsidian -> sky -> warm sun glow matching Island & HUD)
            ZStack {
                if isDark {
                    LinearGradient(
                        stops: [
                            .init(color: Color.black.opacity(0.96), location: 0.0),
                            .init(color: sky.zenith.color.opacity(0.92), location: 0.38),
                            .init(color: sky.midSky.color.opacity(0.90), location: 0.70),
                            .init(color: sky.horizonSun.color.opacity(0.92), location: 1.0)
                        ],
                        startPoint: UnitPoint(x: 0.5, y: 0.0),
                        endPoint: UnitPoint(x: sky.sunX, y: 1.0)
                    )
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: ThemePalette.iceWhite.opacity(0.96), location: 0.0),
                            .init(color: sky.midSky.color.opacity(0.88), location: 0.48),
                            .init(color: sky.horizonSun.color.opacity(0.90), location: 1.0)
                        ],
                        startPoint: UnitPoint(x: 0.45, y: 0.05),
                        endPoint: UnitPoint(x: sky.sunX, y: 0.96)
                    )
                }

                // Curved liquid glass specular highlight along the stretching droplet shoulder
                RadialGradient(
                    colors: [
                        ThemePalette.iceWhite.opacity(isDark ? 0.34 : 0.72),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.46, y: 0.22),
                    startRadius: 2,
                    endRadius: 150
                )
            }
            .mask {
                Canvas { ctx, size in
                    let midX = size.width / 2.0

                    // 1. Anchor blob tucked right behind the Dynamic Island pill so concave meniscus
                    //    shoulders pull seamlessly out of the island bottom edge.
                    let anchorW = min(cutout.compactPillWidth * 0.78, 132)
                    let neckPull = sin(min(p / 0.74, 1.0) * .pi)
                    let anchorH = cutout.pillHeight + neckPull * 12.0
                    let anchorRect = CGRect(
                        x: midX - anchorW / 2.0,
                        y: cutout.pillTopInset + 1.0,
                        width: anchorW,
                        height: anchorH
                    )

                    // 2. Main liquid droplet oozing down from underneath the Dynamic Island and
                    //    swelling organically into the Horizontal Liquid Glass card's exact footprint.
                    let startW: CGFloat = 86
                    let midBoost = sin(min(p / 0.80, 1.0) * .pi) * 38.0
                    let dropW = startW + (cardW - startW) * pow(dropEase, 1.32) + midBoost * (1.0 - dropEase)
                    let startH: CGFloat = 32
                    let dropH = startH + (cardH - startH) * pow(dropEase, 1.50) + neckPull * 28.0

                    let startTopY = cutout.pillTopInset + 6.0
                    let endTopY = endTopYOverride ?? cutout.expandedCardTopY
                    let dropTopY = startTopY + (endTopY - startTopY) * min(1.0, dropEase * 1.15)

                    let dropRect = CGRect(
                        x: midX - dropW / 2.0,
                        y: dropTopY,
                        width: dropW,
                        height: dropH
                    )

                    // 3. Elastic liquid meniscus bridge connecting the island underside and droplet
                    //    shoulders, pinching off cleanly with surface tension around p ≈ 0.65.
                    let bridgeStrength = max(0, sin(min(p / 0.68, 1.0) * .pi))
                    let bridgeW = max(26, anchorW * 0.90 * bridgeStrength)
                    let bridgeTop = cutout.pillBottomY - 12.0
                    let bridgeBottom = dropTopY + min(dropH * 0.44, 38.0)
                    let bridgeH = max(14, bridgeBottom - bridgeTop)
                    let bridgeRect = CGRect(
                        x: midX - bridgeW / 2.0,
                        y: bridgeTop,
                        width: bridgeW,
                        height: bridgeH
                    )

                    // Crisp GPU metaball merge: blur + alphaThreshold fuses overlapping blobs
                    // into smooth concave liquid shoulders with zero sharp corners.
                    ctx.drawLayer { layer in
                        layer.addFilter(.alphaThreshold(min: 0.45, color: .white))
                        layer.addFilter(.blur(radius: 12))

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
                        let dropCorner = min(dropH / 2.0, 36.0 + (1.0 - dropEase) * 20.0)
                        layer.fill(
                            Path(roundedRect: dropRect, cornerRadius: dropCorner),
                            with: .color(.white)
                        )
                    }
                }
            }
            .shadow(color: sky.midSky.color.opacity(0.38 * liquidOpacity), radius: 18, y: 8)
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
