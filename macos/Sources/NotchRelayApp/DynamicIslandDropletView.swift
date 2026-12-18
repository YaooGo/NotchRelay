import SwiftUI

/// Describes the top display cutout geometry of the target macOS screen.
struct DisplayCutoutGeometry: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// New MacBook Pro floating pill Dynamic Island (e.g. ~59–125pt cutout width).
        case floatingPill
        /// Classic top-edge-attached MacBook Pro notch (~180–220pt cutout width).
        case classicNotch
        /// External monitor or non-notch Mac — renders a subtle virtual top-center pill.
        case virtualPill
    }

    let kind: Kind
    /// Width of the hardware cutout (or virtual pill).
    let pillWidth: CGFloat
    /// Visual height of the pill itself.
    let pillHeight: CGFloat
    /// Distance from screen top edge (`frame.maxY`) to top of the pill.
    let pillTopInset: CGFloat
    /// Total height of the top safe area / menu bar band.
    let topBandHeight: CGFloat

    static let defaultVirtual = DisplayCutoutGeometry(
        kind: .virtualPill,
        pillWidth: 94,
        pillHeight: 26,
        pillTopInset: 7,
        topBandHeight: 38
    )

    /// Vertical center Y of the pill in SwiftUI top-down coordinates (relative to screen top).
    var pillMidY: CGFloat {
        pillTopInset + pillHeight / 2.0
    }

    /// Bottom Y of the pill in SwiftUI top-down coordinates.
    var pillBottomY: CGFloat {
        pillTopInset + pillHeight
    }

    /// Y position where the expanded Liquid Glass card settles below the Dynamic Island pill.
    var expandedCardTopY: CGFloat {
        max(topBandHeight + 10, pillBottomY + 18)
    }
}

/// Real Apple-style metaball liquid-droplet physics rendered with SwiftUI Canvas
/// (`blur` + `alphaThreshold` surface-tension bridge).
///
/// As `progress` animates `0 -> 1`, a liquid droplet swells from the floating Dynamic Island pill,
/// stretches an hourglass meniscus neck under surface tension, snaps free, and morphs smoothly
/// into the floating Liquid Glass HUD card. Reversing `1 -> 0` pulls the droplet back into the pill.
struct LiquidDropletMetaballLayer: View, Animatable {
    var progress: CGFloat
    let cutout: DisplayCutoutGeometry
    let colorScheme: ColorScheme

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        // Only visible during the liquid transition window (stretching out or merging back).
        let clamped = min(max(progress, 0), 1)
        let bridgeOpacity: Double = {
            if clamped <= 0.01 || clamped >= 0.96 { return 0 }
            let fadeIn = min(clamped / 0.14, 1.0)
            let fadeOut = clamped > 0.56 ? max(0, 1.0 - (clamped - 0.56) / 0.36) : 1.0
            return Double(fadeIn * fadeOut)
        }()

        Canvas { context, size in
            guard bridgeOpacity > 0.005 else { return }

            let midX = size.width / 2.0
            let p = clamped

            // Anchor pill hugs the hardware Dynamic Island and swells subtly downward under tension.
            let anchorW = max(cutout.pillWidth + 6, 66)
            let tensionSwell = sin(min(p * 1.45, 1.0) * .pi) * 9.0
            let anchorH = cutout.pillHeight + tensionSwell
            let anchorRect = CGRect(
                x: midX - anchorW / 2.0,
                y: cutout.pillTopInset,
                width: anchorW,
                height: anchorH
            )

            // Droplet starts inside the pill, pulls downward, stretches the liquid neck, then widens.
            let travel = (cutout.expandedCardTopY + 14) - cutout.pillMidY
            let easedP = 1.0 - pow(1.0 - p, 2.6)
            let dropCenterY = cutout.pillMidY + easedP * travel
            let dropW = 46.0 + pow(easedP, 1.45) * 210.0
            let dropH = 22.0 + sin(min(easedP, 1.0) * .pi) * 24.0
            let dropRect = CGRect(
                x: midX - dropW / 2.0,
                y: dropCenterY - dropH / 2.0,
                width: dropW,
                height: dropH
            )

            // Intermediate neck bead bridges the two blobs smoothly before snapping apart around p ~= 0.52.
            let neckStrength = max(0, sin(min(p / 0.62, 1.0) * .pi))
            let neckW = max(14, 30.0 * neckStrength)
            let neckH = max(12, (dropCenterY - cutout.pillMidY) * 0.55)
            let neckRect = CGRect(
                x: midX - neckW / 2.0,
                y: (cutout.pillMidY + dropCenterY) / 2.0 - neckH / 2.0,
                width: neckW,
                height: neckH
            )

            let liquidTint = colorScheme == .dark
                ? ThemePalette.iceWhite.opacity(0.68)
                : ThemePalette.iceWhite.opacity(0.86)

            context.drawLayer { layerCtx in
                layerCtx.addFilter(.alphaThreshold(min: 0.46, color: liquidTint))
                layerCtx.addFilter(.blur(radius: 11))

                layerCtx.fill(
                    Path(roundedRect: anchorRect, cornerRadius: anchorH / 2.0),
                    with: .color(.white)
                )
                if neckStrength > 0.05 {
                    layerCtx.fill(
                        Path(roundedRect: neckRect, cornerRadius: neckW / 2.0),
                        with: .color(.white)
                    )
                }
                layerCtx.fill(
                    Path(roundedRect: dropRect, cornerRadius: dropH / 2.0),
                    with: .color(.white)
                )
            }

            // Soft chromatic halo (Sky Blue -> Hot Pink) riding along the liquid surface.
            context.drawLayer { glowCtx in
                glowCtx.addFilter(.alphaThreshold(min: 0.52, color: ThemePalette.skyBlue.opacity(0.24)))
                glowCtx.addFilter(.blur(radius: 13))
                glowCtx.fill(
                    Path(roundedRect: dropRect.insetBy(dx: 4, dy: 2), cornerRadius: dropH / 2.0),
                    with: .color(.white)
                )
            }
        }
        .opacity(bridgeOpacity)
        .allowsHitTesting(false)
    }
}

/// Compact trigger hugging the MacBook Pro's floating pill Dynamic Island (or virtual pill on non-notch screens).
struct DynamicIslandPillTrigger: View {
    @Environment(\.colorScheme) private var colorScheme

    let cutout: DisplayCutoutGeometry
    let activeAgent: AgentKind
    let headlinePercent: Double?
    let isExpanded: Bool
    let isHovering: Bool
    let onClick: () -> Void

    var body: some View {
        let pillW = max(cutout.pillWidth + (cutout.kind == .floatingPill ? 10 : 4), 72)
        let pillH = cutout.pillHeight + (cutout.kind == .floatingPill ? 4 : 0)

        ZStack(alignment: .top) {
            // Virtual pill body on non-notch displays; translucent liquid rim around hardware pill on MacBook Pro.
            if cutout.kind == .virtualPill {
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.88))
                    .frame(width: pillW, height: pillH)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        ThemePalette.iceWhite.opacity(0.45),
                                        ThemePalette.skyBlue.opacity(0.55),
                                        ThemePalette.hotPink.opacity(0.45)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                    )
                    .overlay {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [ThemePalette.skyBlue, ThemePalette.hotPink],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 6, height: 6)
                                .shadow(color: ThemePalette.skyBlue.opacity(0.8), radius: 3)

                            Spacer(minLength: 4)

                            if let pct = headlinePercent {
                                Text(String(format: "%.0f%%", min(max(pct, 0), 100)))
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(ThemePalette.iceWhite.opacity(0.92))
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    .shadow(color: Color.black.opacity(0.24), radius: 8, y: 2)
                    .padding(.top, cutout.pillTopInset)
            } else {
                // Hardware floating pill / notch: delicate luminous liquid rim that wraps the cutout cleanly.
                ZStack(alignment: .bottom) {
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.01)) // keeps full hit-area clickable
                        .frame(width: pillW, height: pillH)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            ThemePalette.iceWhite.opacity(isHovering ? 0.80 : 0.36),
                                            ThemePalette.skyBlue.opacity(isHovering ? 0.78 : 0.42),
                                            ThemePalette.hotPink.opacity(isHovering ? 0.68 : 0.30)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    lineWidth: isHovering ? 1.5 : 1.0
                                )
                        )
                        .shadow(
                            color: ThemePalette.skyBlue.opacity(isHovering ? 0.45 : 0.22),
                            radius: isHovering ? 7 : 3,
                            y: 1
                        )

                    // Tiny liquid droplet bead hanging subtly under the pill when collapsed,
                    // swelling downward on hover to signal the water-drop reveal.
                    if !isExpanded {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [ThemePalette.skyBlue, ThemePalette.iceWhite, ThemePalette.hotPink],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: isHovering ? 26 : 18, height: isHovering ? 4.5 : 3.0)
                            .offset(y: isHovering ? 7.5 : 5.0)
                            .opacity(isHovering ? 0.95 : 0.72)
                            .shadow(color: ThemePalette.skyBlue.opacity(0.6), radius: 4, y: 1)
                    }
                }
                .padding(.top, max(0, cutout.pillTopInset - 2))
            }
        }
        .frame(width: max(pillW + 24, 96), height: cutout.topBandHeight + 10, alignment: .top)
        .contentShape(Rectangle())
        .scaleEffect(isHovering && !isExpanded ? CGSize(width: 1.04, height: 1.06) : CGSize(width: 1.0, height: 1.0), anchor: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.68), value: isHovering)
        .onTapGesture {
            onClick()
        }
    }
}
