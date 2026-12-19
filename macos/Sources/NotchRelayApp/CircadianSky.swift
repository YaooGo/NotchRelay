import Foundation
import SwiftUI

/// Time-of-day atmosphere presets for NotchRelay's circadian fluted-glass sky.
enum CircadianPreset: String, CaseIterable, Identifiable, Sendable {
    case auto
    case morning
    case noon
    case afternoon
    case sunset
    case night

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .auto: return "Auto (Local Time)"
        case .morning: return "Morning · Sunrise (07:30)"
        case .noon: return "Noon · Clear Sky (12:30)"
        case .afternoon: return "Afternoon · Golden (15:30)"
        case .sunset: return "Sunset · Dusk (18:15)"
        case .night: return "Night · Moonlight (22:30)"
        }
    }

    var fixedHour: Double? {
        switch self {
        case .auto: return nil
        case .morning: return 7.5
        case .noon: return 12.5
        case .afternoon: return 15.5
        case .sunset: return 18.25
        case .night: return 22.5
        }
    }
}

struct SkyRGB: Sendable {
    let r: Double
    let g: Double
    let b: Double

    var color: Color {
        Color(red: r / 255.0, green: g / 255.0, blue: b / 255.0)
    }

    static func lerp(_ a: SkyRGB, _ b: SkyRGB, t: Double) -> SkyRGB {
        let clamped = min(max(t, 0), 1)
        return SkyRGB(
            r: a.r + (b.r - a.r) * clamped,
            g: a.g + (b.g - a.g) * clamped,
            b: a.b + (b.b - a.b) * clamped
        )
    }
}

/// Real-sun circadian sky palette smoothly interpolated across all 24 local hours:
/// - Morning (Sunrise): Golden tangerine-orange horizon -> pale dawn sky blue
/// - Noon: Luminous clear sky azure -> sunlit cyan zenith
/// - Afternoon: Warm cerulean sky -> honey-gold sun wash
/// - Sunset (Dusk): Vivid glowing orange-amber sun -> deep twilight cobalt
/// - Night: Deep sapphire-indigo -> calm moonlit sky blue
struct CircadianSkyPalette: Sendable {
    let zenith: SkyRGB
    let midSky: SkyRGB
    let horizonSun: SkyRGB
    let sunX: Double // 0.22 (east morning) -> 0.50 (noon) -> 0.78 (west sunset)
    let phaseName: String

    private struct Stop {
        let hour: Double
        let zenith: SkyRGB
        let midSky: SkyRGB
        let horizonSun: SkyRGB
        let sunX: Double
    }

    private static let stops: [Stop] = [
        Stop(hour: 0.0,  zenith: SkyRGB(r: 18, g: 44, b: 122),  midSky: SkyRGB(r: 12, g: 112, b: 178), horizonSun: SkyRGB(r: 118, g: 92, b: 196), sunX: 0.50),
        Stop(hour: 5.5,  zenith: SkyRGB(r: 42, g: 98, b: 186),  midSky: SkyRGB(r: 92, g: 168, b: 224), horizonSun: SkyRGB(r: 255, g: 132, b: 44), sunX: 0.24),
        Stop(hour: 7.5,  zenith: SkyRGB(r: 58, g: 158, b: 226), midSky: SkyRGB(r: 132, g: 206, b: 244), horizonSun: SkyRGB(r: 255, g: 164, b: 56), sunX: 0.28),
        Stop(hour: 10.0, zenith: SkyRGB(r: 16, g: 152, b: 214), midSky: SkyRGB(r: 108, g: 212, b: 252), horizonSun: SkyRGB(r: 255, g: 222, b: 142), sunX: 0.40),
        Stop(hour: 12.5, zenith: SkyRGB(r: 5, g: 147, b: 198),  midSky: SkyRGB(r: 96, g: 214, b: 255), horizonSun: SkyRGB(r: 216, g: 244, b: 255), sunX: 0.50),
        Stop(hour: 15.5, zenith: SkyRGB(r: 24, g: 138, b: 214), midSky: SkyRGB(r: 116, g: 198, b: 242), horizonSun: SkyRGB(r: 255, g: 192, b: 78), sunX: 0.66),
        Stop(hour: 18.25, zenith: SkyRGB(r: 26, g: 78, b: 192), midSky: SkyRGB(r: 68, g: 136, b: 222), horizonSun: SkyRGB(r: 255, g: 116, b: 34), sunX: 0.74),
        Stop(hour: 20.5, zenith: SkyRGB(r: 20, g: 50, b: 136),  midSky: SkyRGB(r: 18, g: 108, b: 178), horizonSun: SkyRGB(r: 182, g: 86, b: 146), sunX: 0.56),
        Stop(hour: 24.0, zenith: SkyRGB(r: 18, g: 44, b: 122),  midSky: SkyRGB(r: 12, g: 112, b: 178), horizonSun: SkyRGB(r: 118, g: 92, b: 196), sunX: 0.50),
    ]

    static func currentLocalHour(date: Date = Date()) -> Double {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h = Double(comps.hour ?? 12)
        let m = Double(comps.minute ?? 0)
        return h + m / 60.0
    }

    static func sample(hour rawHour: Double) -> CircadianSkyPalette {
        let h = rawHour.truncatingRemainder(dividingBy: 24.0)
        let hr = h < 0 ? h + 24.0 : h

        let name: String
        switch hr {
        case 5.5..<10.0: name = "Morning"
        case 10.0..<14.5: name = "Noon"
        case 14.5..<17.25: name = "Afternoon"
        case 17.25..<20.25: name = "Sunset"
        default: name = "Night"
        }

        for i in 0..<(stops.count - 1) {
            let s0 = stops[i]
            let s1 = stops[i + 1]
            if hr >= s0.hour && hr <= s1.hour {
                let span = max(0.001, s1.hour - s0.hour)
                let t = (hr - s0.hour) / span
                return CircadianSkyPalette(
                    zenith: SkyRGB.lerp(s0.zenith, s1.zenith, t: t),
                    midSky: SkyRGB.lerp(s0.midSky, s1.midSky, t: t),
                    horizonSun: SkyRGB.lerp(s0.horizonSun, s1.horizonSun, t: t),
                    sunX: s0.sunX + (s1.sunX - s0.sunX) * t,
                    phaseName: name
                )
            }
        }

        let first = stops[0]
        return CircadianSkyPalette(
            zenith: first.zenith,
            midSky: first.midSky,
            horizonSun: first.horizonSun,
            sunX: first.sunX,
            phaseName: name
        )
    }
}

@MainActor
final class CircadianSkyManager: ObservableObject {
    static let shared = CircadianSkyManager()

    private static let presetKey = "notchrelay.circadianPreset"

    @Published var preset: CircadianPreset {
        didSet {
            UserDefaults.standard.set(preset.rawValue, forKey: Self.presetKey)
        }
    }
    @Published private(set) var currentHour: Double

    private var clockTimer: Timer?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.presetKey),
           let saved = CircadianPreset(rawValue: raw) {
            self.preset = saved
        } else {
            self.preset = .auto
        }
        self.currentHour = CircadianSkyPalette.currentLocalHour()

        clockTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHour = CircadianSkyPalette.currentLocalHour()
            }
        }
    }

    var activeHour: Double {
        preset.fixedHour ?? currentHour
    }

    var palette: CircadianSkyPalette {
        CircadianSkyPalette.sample(hour: activeHour)
    }
}
