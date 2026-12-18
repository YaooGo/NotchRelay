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

/// Airy Apple Liquid Glass surface:
/// - Real-time optical refraction (`NSGlassEffectView` on macOS 26+ / `.popover` vibrancy on macOS 14–15)
/// - Whisper-light Sky Blue (#0593C6) & Hot Pink (#D83995) chromatic wash
/// - Ice White (#FCFFFF) specular liquid rim highlight that keeps the surface luminous and feather-light
struct LiquidGlassSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    var cornerRadius: CGFloat = 28
    var highlightStrength: Double = 1.0

    var body: some View {
        let isDark = colorScheme == .dark
        let glassTint = isDark
            ? ThemePalette.nsIceWhite.withAlphaComponent(0.05)
            : ThemePalette.nsIceWhite.withAlphaComponent(0.14)

        ZStack {
            VisualEffectView(
                material: .popover,
                blendingMode: .behindWindow,
                cornerRadius: cornerRadius,
                preferNativeLiquidGlass: true,
                tintColor: glassTint
            )

            // Whisper-light frosted veil (keeps wallpaper clearly breathing through).
            LinearGradient(
                colors: isDark
                    ? [
                        ThemePalette.iceWhite.opacity(0.11),
                        ThemePalette.iceWhite.opacity(0.04),
                        ThemePalette.iceWhite.opacity(0.07)
                    ]
                    : [
                        ThemePalette.iceWhite.opacity(0.30),
                        ThemePalette.iceWhite.opacity(0.14),
                        ThemePalette.iceWhite.opacity(0.20)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Delicate Sky Blue (#0593C6) top-left liquid refraction tint.
            RadialGradient(
                colors: [
                    ThemePalette.skyBlue.opacity(isDark ? 0.16 : 0.11),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 4,
                endRadius: 240
            )

            // Delicate Hot Pink (#D83995) bottom-right prismatic tint.
            RadialGradient(
                colors: [
                    ThemePalette.hotPink.opacity(isDark ? 0.12 : 0.08),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 4,
                endRadius: 220
            )

            // Top specular sheen simulating curved liquid surface reflection.
            LinearGradient(
                colors: [
                    ThemePalette.iceWhite.opacity((isDark ? 0.22 : 0.42) * highlightStrength),
                    ThemePalette.iceWhite.opacity((isDark ? 0.04 : 0.08) * highlightStrength),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.45)
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            ThemePalette.iceWhite.opacity((isDark ? 0.52 : 0.86) * highlightStrength),
                            ThemePalette.skyHighlight.opacity((isDark ? 0.18 : 0.26) * highlightStrength),
                            ThemePalette.hotPink.opacity((isDark ? 0.14 : 0.16) * highlightStrength),
                            ThemePalette.iceWhite.opacity((isDark ? 0.14 : 0.36) * highlightStrength)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
    }
}

/// Backward-compatible alias for any callers referencing GlassSurface.
typealias GlassSurface = LiquidGlassSurface
