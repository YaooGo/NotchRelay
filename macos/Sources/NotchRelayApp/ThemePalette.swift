import AppKit
import SwiftUI

/// Layout modes for NotchRelay's floating Liquid Glass HUD.
enum HUDLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case dynamicIsland
    case horizontal
    case vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dynamicIsland: return "Dynamic Island"
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        }
    }

    var shortTitle: String {
        switch self {
        case .dynamicIsland: return "Island"
        case .horizontal: return "Horiz"
        case .vertical: return "Vert"
        }
    }

    var systemImage: String {
        switch self {
        case .dynamicIsland: return "drop.fill"
        case .horizontal: return "rectangle.split.3x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }
}

/// Delicate Apple Liquid Glass color system built around:
/// - Sky Blue (#0593C6)
/// - Ice White (#FCFFFF)
/// - Hot Pink (#D83995)
enum ThemePalette {
    static let skyBlue = Color(red: 5.0 / 255.0, green: 147.0 / 255.0, blue: 198.0 / 255.0)
    static let skyHighlight = Color(red: 106.0 / 255.0, green: 216.0 / 255.0, blue: 255.0 / 255.0)
    static let iceWhite = Color(red: 252.0 / 255.0, green: 255.0 / 255.0, blue: 255.0 / 255.0)
    static let hotPink = Color(red: 216.0 / 255.0, green: 57.0 / 255.0, blue: 149.0 / 255.0)
    static let pinkHighlight = Color(red: 255.0 / 255.0, green: 134.0 / 255.0, blue: 202.0 / 255.0)

    static let nsSkyBlue = NSColor(srgbRed: 5.0 / 255.0, green: 147.0 / 255.0, blue: 198.0 / 255.0, alpha: 1.0)
    static let nsIceWhite = NSColor(srgbRed: 252.0 / 255.0, green: 255.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0)
    static let nsHotPink = NSColor(srgbRed: 216.0 / 255.0, green: 57.0 / 255.0, blue: 149.0 / 255.0, alpha: 1.0)

    static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite
            : Color(red: 0.05, green: 0.14, blue: 0.22)
    }

    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.68)
            : Color(red: 0.05, green: 0.14, blue: 0.22).opacity(0.62)
    }

    static func tertiaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.46)
            : Color(red: 0.05, green: 0.14, blue: 0.22).opacity(0.44)
    }

    static func ringTrack(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.15)
            : Color(red: 0.04, green: 0.16, blue: 0.26).opacity(0.11)
    }

    static func chipFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.13)
            : iceWhite.opacity(0.42)
    }

    static func chipBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.24)
            : iceWhite.opacity(0.72)
    }

    static func selectedRowFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.18)
            : iceWhite.opacity(0.46)
    }

    static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? iceWhite.opacity(0.14)
            : Color(red: 0.05, green: 0.18, blue: 0.28).opacity(0.10)
    }

    static func ringColors(
        for agent: AgentKind,
        isWarning: Bool,
        isSecondaryWindow: Bool = false,
        scheme: ColorScheme = .dark
    ) -> [Color] {
        if isWarning {
            return [hotPink, pinkHighlight]
        }
        if isSecondaryWindow {
            return [skyBlue, hotPink.opacity(0.88)]
        }
        switch agent {
        case .agy:
            return [skyBlue, skyHighlight]
        case .codex:
            if scheme == .dark {
                return [iceWhite, Color(red: 0.78, green: 0.92, blue: 1.0)]
            }
            return [Color(red: 0.14, green: 0.24, blue: 0.36), skyBlue]
        case .claude:
            return [hotPink, pinkHighlight]
        }
    }

    static func accentColor(for agent: AgentKind, isWarning: Bool = false) -> Color {
        if isWarning {
            return hotPink
        }
        switch agent {
        case .agy:
            return skyBlue
        case .codex:
            return Color(red: 0.07, green: 0.66, blue: 0.86)
        case .claude:
            return hotPink
        }
    }

    static func percentColor(isWarning: Bool, scheme: ColorScheme) -> Color {
        if isWarning {
            return scheme == .dark ? pinkHighlight : hotPink
        }
        return primaryText(scheme)
    }
}

/// Crisp custom vector emblems rendered inside each subscription's progress ring.
struct AgentBrandIcon: View {
    let agent: AgentKind
    var size: CGFloat = 18

    var body: some View {
        switch agent {
        case .agy:
            AntigravitySparkleShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.4, size * 0.105), lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        case .codex:
            OpenAIBlossomShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.15, size * 0.082), lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        case .claude:
            ClaudeStarburstShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.5, size * 0.115), lineCap: .round))
                .frame(width: size, height: size)
        }
    }
}

private struct AntigravitySparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.45
        let inner = r * 0.30
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - r))
        p.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + inner, y: cy - inner))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + inner, y: cy + inner))
        p.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - inner, y: cy + inner))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - inner, y: cy - inner))
        p.closeSubpath()
        return p
    }
}

/// Exact 6-fold interlocking hexagonal blossom mark for OpenAI / Codex CLI.
struct OpenAIBlossomShape: Shape {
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

private struct ClaudeStarburstShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.44
        var p = Path()
        for i in 0..<4 {
            let angle = Double(i) * (.pi / 4.0)
            let dx = CGFloat(cos(angle)) * r
            let dy = CGFloat(sin(angle)) * r
            p.move(to: CGPoint(x: cx - dx, y: cy - dy))
            p.addLine(to: CGPoint(x: cx + dx, y: cy + dy))
        }
        return p
    }
}
