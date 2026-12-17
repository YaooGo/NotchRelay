import SwiftUI

struct QuotaRowView: View {
    let summary: UsageSummary

    private var clampedPercent: Double {
        min(max(summary.budgetUsedPercent, 0), 100)
    }

    private var barGradient: LinearGradient {
        if clampedPercent >= 92 {
            return LinearGradient(
                colors: [Color(red: 1.0, green: 0.48, blue: 0.38), Color(red: 0.96, green: 0.34, blue: 0.44)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        switch summary.agent {
        case .agy:
            return LinearGradient(
                colors: [Color(red: 0.35, green: 0.72, blue: 1.0), Color(red: 0.45, green: 0.88, blue: 0.98)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .codex:
            return LinearGradient(
                colors: [Color(red: 0.20, green: 0.84, blue: 0.56), Color(red: 0.42, green: 0.94, blue: 0.74)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .claude:
            return LinearGradient(
                colors: [Color(red: 0.98, green: 0.62, blue: 0.34), Color(red: 1.0, green: 0.76, blue: 0.46)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(summary.available ? summary.agent.accentColor : Color.white.opacity(0.25))
                    .frame(width: 6.5, height: 6.5)

                Text(summary.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))

                if let plan = summary.planType, !plan.isEmpty {
                    Text(plan.uppercased())
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }

                Spacer()

                Text(rightStatusText)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(clampedPercent >= 92 ? Color(red: 1.0, green: 0.62, blue: 0.55) : .white.opacity(0.86))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                    if clampedPercent > 0 {
                        Capsule()
                            .fill(barGradient)
                            .frame(width: max(5, geo.size.width * CGFloat(clampedPercent / 100.0)))
                    }
                }
            }
            .frame(height: 4.5)

            // Provider-reported rolling limit windows (e.g. Codex 5h + 7d), when available.
            if let primary = summary.rateLimitPrimary {
                HStack(spacing: 6) {
                    rateLimitChip(label: Formatters.windowLabel(minutes: primary.windowMinutes, fallback: "5h"), percent: primary.usedPercent)
                    if let secondary = summary.rateLimitSecondary {
                        rateLimitChip(label: Formatters.windowLabel(minutes: secondary.windowMinutes, fallback: "7d"), percent: secondary.usedPercent)
                    }

                    Spacer()

                    if let reset = Formatters.countdown(until: primary.resetsAt) {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 8.5))
                            Text(reset)
                        }
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.66))
                    }
                }
            }

            HStack(spacing: 6) {
                Text("\(Formatters.tokens(summary.tokens.totalTokens)) · \(summary.sessionCount) sess")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.62))

                Spacer()

                if let cost = summary.tokens.costUSD, cost > 0 {
                    Text(String(format: "$%.3f", cost))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.66))
                } else {
                    Text("budget \(Formatters.tokens(summary.budgetTokens))")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.50))
                }
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            Color.white.opacity(summary.available ? 0.075 : 0.04),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(summary.available ? 0.10 : 0.06), lineWidth: 0.7)
        )
        .opacity(summary.available ? 1.0 : 0.62)
    }

    private func rateLimitChip(label: String, percent: Double) -> some View {
        let pct = min(max(percent, 0), 100)
        let hot = pct >= 92
        return HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
            Text(String(format: "%.0f%%", pct))
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(hot ? Color(red: 1.0, green: 0.60, blue: 0.54) : .white.opacity(0.88))
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2)
        .background(Color.white.opacity(0.09), in: Capsule())
    }

    private var rightStatusText: String {
        if !summary.available {
            return "not found"
        }
        return String(format: "%.0f%%", clampedPercent)
    }
}
