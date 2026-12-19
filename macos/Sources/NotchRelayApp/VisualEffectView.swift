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

    var cornerRadius: CGFloat = 28
    var highlightStrength: Double = 1.0

    var body: some View {
        let isDark = colorScheme == .dark
        let sky = skyManager.palette
        let zenithColor = sky.zenith.color
        let midColor = sky.midSky.color
        let sunColor = sky.horizonSun.color
        let glassTint = isDark
            ? ThemePalette.nsIceWhite.withAlphaComponent(0.06)
            : ThemePalette.nsIceWhite.withAlphaComponent(0.18)

        ZStack {
            // Layer 1: Creamy behind-window frosted Gaussian blur (true macOS 毛玻璃 diffusion)
            VisualEffectView(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                cornerRadius: cornerRadius,
                preferNativeLiquidGlass: false
            )

            // Layer 2: Native macOS 26/27 Liquid Glass optical lens overlay when supported
            VisualEffectView(
                material: .popover,
                blendingMode: .behindWindow,
                cornerRadius: cornerRadius,
                preferNativeLiquidGlass: true,
                tintColor: glassTint
            )
            .opacity(isDark ? 0.55 : 0.62)

            // Layer 3: Obsidian smoked glass base in Dark Mode (unified with Dynamic Island) /
            // airy frosted pearl veil in Light Mode
            if isDark {
                ZStack {
                    Color.black.opacity(0.68)
                    RadialGradient(
                        stops: [
                            .init(color: Color.clear, location: 0.0),
                            .init(color: Color.black.opacity(0.28), location: 0.62),
                            .init(color: Color.black.opacity(0.62), location: 1.0)
                        ],
                        center: UnitPoint(x: 0.5, y: 0.65),
                        startRadius: 24,
                        endRadius: 310
                    )
                }
            } else {
                LinearGradient(
                    colors: [
                        ThemePalette.iceWhite.opacity(0.42),
                        ThemePalette.iceWhite.opacity(0.24),
                        ThemePalette.iceWhite.opacity(0.28)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            // Layer 4: Real-sun Circadian Sky & Horizon Glow (unified with Native Dynamic Island)
            ZStack {
                // Upper sky dome (on Dark Mode fades gently into obsidian top just like Dynamic Island)
                if !isDark {
                    LinearGradient(
                        colors: [
                            zenithColor.opacity(0.24),
                            midColor.opacity(0.16),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.68)
                    )
                }

                // Mid-sky luminous bloom rising from below
                RadialGradient(
                    stops: [
                        .init(color: midColor.opacity(isDark ? 0.52 : 0.30), location: 0.0),
                        .init(color: zenithColor.opacity(isDark ? 0.40 : 0.18), location: 0.46),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: isDark ? UnitPoint(x: 0.5, y: 0.86) : UnitPoint(x: 1.0 - sky.sunX * 0.45, y: 0.36),
                    startRadius: 6,
                    endRadius: isDark ? 255 : 270
                )

                // Real sun horizon glow (warm sunrise tangerine in morning, bright zenith at noon,
                // vivid sunset orange in evening, calm moonlight at night)
                RadialGradient(
                    stops: [
                        .init(color: sunColor.opacity(isDark ? 0.56 : 0.48), location: 0.0),
                        .init(color: sunColor.opacity(isDark ? 0.28 : 0.24), location: 0.42),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: UnitPoint(x: sky.sunX, y: 1.08),
                    startRadius: 4,
                    endRadius: isDark ? 195 : 225
                )

                // Vertical fluted frosted glass ribs (unified 46-rib fluted glass across Island & HUD)
                GeometryReader { geo in
                    let ribCount = 46
                    HStack(spacing: 0) {
                        ForEach(0..<ribCount, id: \.self) { idx in
                            let centerDist = abs(Double(idx) - Double(ribCount - 1) / 2.0) / (Double(ribCount) / 2.0)
                            let falloff = pow(max(0, 1.0 - centerDist), 1.22)
                            LinearGradient(
                                stops: isDark
                                    ? [
                                        .init(color: Color.black.opacity(0.16 * falloff), location: 0.0),
                                        .init(color: Color.clear, location: 0.22),
                                        .init(color: midColor.opacity(0.20 * falloff), location: 0.52),
                                        .init(color: ThemePalette.iceWhite.opacity(0.13 * falloff), location: 0.68),
                                        .init(color: Color.black.opacity(0.14 * falloff), location: 1.0)
                                    ]
                                    : [
                                        .init(color: zenithColor.opacity(0.06 * falloff), location: 0.0),
                                        .init(color: Color.clear, location: 0.25),
                                        .init(color: ThemePalette.iceWhite.opacity(0.24 * falloff), location: 0.55),
                                        .init(color: sunColor.opacity(0.09 * falloff), location: 0.76),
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
                            .init(color: .white.opacity(isDark ? 0.30 : 0.48), location: 0.20),
                            .init(color: .white.opacity(0.95), location: 0.72),
                            .init(color: .white.opacity(0.90), location: 1.0)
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

            // Curved top specular highlight simulating thick frosted glass bezel reflection.
            LinearGradient(
                colors: [
                    ThemePalette.iceWhite.opacity((isDark ? 0.14 : 0.46) * highlightStrength),
                    ThemePalette.iceWhite.opacity((isDark ? 0.02 : 0.08) * highlightStrength),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.34)
            )
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            ThemePalette.iceWhite.opacity((isDark ? 0.24 : 0.90) * highlightStrength),
                            midColor.opacity((isDark ? 0.20 : 0.34) * highlightStrength),
                            sunColor.opacity((isDark ? 0.18 : 0.36) * highlightStrength),
                            ThemePalette.iceWhite.opacity((isDark ? 0.10 : 0.42) * highlightStrength)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isDark ? 0.85 : 1.0
                )
        )
    }
}

/// Backward-compatible alias for any callers referencing GlassSurface.
typealias GlassSurface = LiquidGlassSurface
