import AppKit
import SwiftUI

/// Native macOS frosted backdrop.
/// On macOS 26+ (Tahoe/Liquid Glass), dynamically instantiates Apple's `NSGlassEffectView`
/// via runtime class lookup so the package still compiles cleanly on macOS 15 CI runners.
/// On macOS 14–15, falls back to an airy, appearance-adaptive `NSVisualEffectView`.
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let cornerRadius: CGFloat
    var preferNativeLiquidGlass: Bool = true
    var tintColor: NSColor? = nil

    init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        cornerRadius: CGFloat = 26,
        preferNativeLiquidGlass: Bool = true,
        tintColor: NSColor? = nil
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.cornerRadius = cornerRadius
        self.preferNativeLiquidGlass = preferNativeLiquidGlass
        self.tintColor = tintColor
    }

    func makeNSView(context: Context) -> NSView {
        if preferNativeLiquidGlass,
           let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = glassClass.init(frame: .zero)
            glass.wantsLayer = true
            glass.layer?.isOpaque = false
            configureGlassView(glass)
            return glass
        }

        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let vef = nsView as? NSVisualEffectView {
            vef.material = material
            vef.blendingMode = blendingMode
            vef.state = .active
            vef.layer?.isOpaque = false
            vef.layer?.cornerRadius = cornerRadius
            vef.layer?.cornerCurve = .continuous
            vef.layer?.masksToBounds = true
        } else {
            configureGlassView(nsView)
        }
    }

    private func configureGlassView(_ glass: NSView) {
        if glass.responds(to: Selector(("setCornerRadius:"))) {
            glass.setValue(NSNumber(value: Double(cornerRadius)), forKey: "cornerRadius")
        }
        // Style 0 = regular frosted Liquid Glass lens (crisp refraction + legible content).
        if glass.responds(to: Selector(("setStyle:"))) {
            glass.setValue(NSNumber(value: 0), forKey: "style")
        }
        if glass.responds(to: Selector(("setTintColor:"))) {
            glass.setValue(tintColor, forKey: "tintColor")
        }
    }
}

/// Airy Apple Liquid Glass surface with live Circadian Fluted-Glass Sky:
/// - Real-time creamy macOS behind-window frosted blur + native `NSGlassEffectView` lens
/// - Smoothly transitions across local time of day (Morning sunrise orange -> Noon clear azure ->
///   Afternoon golden warmth -> Sunset tangerine-cobalt -> Night sapphire moonlight)
/// - Delicate, softly diffused vertical fluted glass ribs (淡长虹磨砂质感) with zero hard inner borders
struct LiquidGlassSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skyManager = CircadianSkyManager.shared

    var cornerRadius: CGFloat = 20
    var highlightStrength: Double = 1.0

    private static var hasNativeLiquidGlass: Bool {
        NSClassFromString("NSGlassEffectView") != nil
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let nativeGlass = Self.hasNativeLiquidGlass
        let sky = skyManager.palette
        let zenithColor = sky.zenith.color
        let midColor = sky.midSky.color
        let sunColor = sky.horizonSun.color

        ZStack {
            if nativeGlass {
                // macOS 26/27+: Pure native `NSGlassEffectView` with nil tint so translucency
                // and glass frost dynamically track System Settings -> Appearance -> Liquid Glass.
                VisualEffectView(
                    material: isDark ? .hudWindow : .popover,
                    blendingMode: .behindWindow,
                    cornerRadius: cornerRadius,
                    preferNativeLiquidGlass: true,
                    tintColor: nil
                )
            } else {
                // macOS 12–15 fallback: Airy behind-window frosted blur.
                VisualEffectView(
                    material: isDark ? .hudWindow : .popover,
                    blendingMode: .behindWindow,
                    cornerRadius: cornerRadius,
                    preferNativeLiquidGlass: false
                )
            }

            // Sheer legibility veil — kept deliberately translucent on macOS 26/27 so the
            // system Liquid Glass transparency slider shines straight through.
            if isDark {
                Color.black.opacity(nativeGlass ? 0.14 : 0.34)
            } else if !nativeGlass {
                ThemePalette.iceWhite.opacity(0.22)
            }

            // Delicate real-sun Circadian Sky & fluted frosted glass sheen (sheer, non-blocking)
            ZStack {
                if !isDark {
                    LinearGradient(
                        colors: [
                            zenithColor.opacity(nativeGlass ? 0.10 : 0.18),
                            midColor.opacity(nativeGlass ? 0.07 : 0.12),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.68)
                    )
                }

                // Mid-sky luminous bloom rising softly from below
                RadialGradient(
                    stops: [
                        .init(color: midColor.opacity(nativeGlass ? (isDark ? 0.20 : 0.14) : (isDark ? 0.34 : 0.22)), location: 0.0),
                        .init(color: zenithColor.opacity(nativeGlass ? (isDark ? 0.14 : 0.08) : (isDark ? 0.24 : 0.14)), location: 0.46),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: isDark ? UnitPoint(x: 0.5, y: 0.88) : UnitPoint(x: 1.0 - sky.sunX * 0.45, y: 0.36),
                    startRadius: 6,
                    endRadius: isDark ? 255 : 270
                )

                // Subtle real sun horizon glow
                RadialGradient(
                    stops: [
                        .init(color: sunColor.opacity(nativeGlass ? (isDark ? 0.22 : 0.20) : (isDark ? 0.38 : 0.34)), location: 0.0),
                        .init(color: sunColor.opacity(nativeGlass ? (isDark ? 0.10 : 0.09) : (isDark ? 0.18 : 0.16)), location: 0.42),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: UnitPoint(x: sky.sunX, y: 1.08),
                    startRadius: 4,
                    endRadius: isDark ? 195 : 225
                )

                // Whisper-light vertical fluted glass refraction ribs
                GeometryReader { geo in
                    let ribCount = 46
                    let ribScale = nativeGlass ? 0.55 : 0.80
                    HStack(spacing: 0) {
                        ForEach(0..<ribCount, id: \.self) { idx in
                            let centerDist = abs(Double(idx) - Double(ribCount - 1) / 2.0) / (Double(ribCount) / 2.0)
                            let falloff = pow(max(0, 1.0 - centerDist), 1.22) * ribScale
                            LinearGradient(
                                stops: isDark
                                    ? [
                                        .init(color: Color.black.opacity(0.10 * falloff), location: 0.0),
                                        .init(color: Color.clear, location: 0.22),
                                        .init(color: midColor.opacity(0.16 * falloff), location: 0.52),
                                        .init(color: ThemePalette.iceWhite.opacity(0.11 * falloff), location: 0.68),
                                        .init(color: Color.black.opacity(0.08 * falloff), location: 1.0)
                                    ]
                                    : [
                                        .init(color: zenithColor.opacity(0.05 * falloff), location: 0.0),
                                        .init(color: Color.clear, location: 0.25),
                                        .init(color: ThemePalette.iceWhite.opacity(0.20 * falloff), location: 0.55),
                                        .init(color: sunColor.opacity(0.08 * falloff), location: 0.76),
                                        .init(color: Color.clear, location: 1.0)
                                    ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: 0.65)
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white.opacity(isDark ? 0.28 : 0.44), location: 0.20),
                            .init(color: .white.opacity(0.92), location: 0.72),
                            .init(color: .white.opacity(0.88), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white.opacity(0.60), location: 0.10),
                                .init(color: .white, location: 0.22),
                                .init(color: .white, location: 0.78),
                                .init(color: .white.opacity(0.60), location: 0.90),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                }
                .allowsHitTesting(false)
            }
            .allowsHitTesting(false)

            // Subtle top specular highlight (kept minimal when NSGlassEffectView renders its own native bevel)
            if !nativeGlass {
                LinearGradient(
                    colors: [
                        ThemePalette.iceWhite.opacity((isDark ? 0.12 : 0.40) * highlightStrength),
                        ThemePalette.iceWhite.opacity((isDark ? 0.02 : 0.06) * highlightStrength),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.32)
                )
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: nativeGlass
                            ? [
                                ThemePalette.iceWhite.opacity((isDark ? 0.16 : 0.55) * highlightStrength),
                                midColor.opacity((isDark ? 0.10 : 0.18) * highlightStrength),
                                ThemePalette.iceWhite.opacity((isDark ? 0.08 : 0.28) * highlightStrength)
                            ]
                            : [
                                ThemePalette.iceWhite.opacity((isDark ? 0.24 : 0.88) * highlightStrength),
                                midColor.opacity((isDark ? 0.18 : 0.30) * highlightStrength),
                                sunColor.opacity((isDark ? 0.16 : 0.32) * highlightStrength),
                                ThemePalette.iceWhite.opacity((isDark ? 0.10 : 0.40) * highlightStrength)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: nativeGlass ? 0.6 : (isDark ? 0.85 : 1.0)
                )
        )
    }
}

/// Backward-compatible alias for any callers referencing GlassSurface.
typealias GlassSurface = LiquidGlassSurface
