import AppKit
import SwiftUI

/// Native macOS frosted glass backdrop powered by NSVisualEffectView.
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let cornerRadius: CGFloat

    init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        cornerRadius: CGFloat = 22
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.cornerRadius = cornerRadius
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.isEmphasized = true
        nsView.layer?.isOpaque = false
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}

/// Multi-layer frosted glass surface: live desktop blur + depth tint + top specular sheen + rim light.
/// Used for both the collapsed pill and the expanded Dynamic Island card so they share one glass look.
struct GlassSurface: View {
    var cornerRadius: CGFloat = 22
    var material: NSVisualEffectView.Material = .hudWindow
    var tint: Color = .black.opacity(0.14)
    var highlightStrength: Double = 1.0

    var body: some View {
        ZStack {
            // 1. Live blur of whatever sits behind the panel.
            VisualEffectView(material: material, blendingMode: .behindWindow, cornerRadius: cornerRadius)

            // 2. Depth tint keeps text legible over bright wallpapers.
            tint

            // 3. Vertical sheen: light catches the top edge, bottom settles into shadow.
            LinearGradient(
                colors: [
                    Color.white.opacity(0.16 * highlightStrength),
                    Color.white.opacity(0.04 * highlightStrength),
                    Color.clear,
                    Color.black.opacity(0.16)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // 4. Soft radial glow near the top center, like light refracting through glass.
            RadialGradient(
                colors: [Color.white.opacity(0.16 * highlightStrength), Color.clear],
                center: .top,
                startRadius: 0,
                endRadius: 170
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            // Outer rim light.
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.48 * highlightStrength),
                            Color.white.opacity(0.14 * highlightStrength),
                            Color.white.opacity(0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .overlay(
            // Inner hairline adds the "thick glass" edge feel.
            RoundedRectangle(cornerRadius: max(cornerRadius - 1.5, 0), style: .continuous)
                .inset(by: 1.5)
                .strokeBorder(Color.white.opacity(0.07 * highlightStrength), lineWidth: 0.6)
        )
    }
}
