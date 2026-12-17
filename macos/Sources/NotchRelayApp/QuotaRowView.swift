import SwiftUI

struct QuotaRowView: View {
    let summary: UsageSummary

    private var clampedPercent: Double {
        min(max(summary.budgetUsedPercent, 0), 100)
    }

    private var barColor: Color {
        if clampedPercent >= 85 {
            return Color(red: 1.0, green: 0.34, blue: 0.34)
        }
        return summary.agent.accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(summary.available ? summary.agent.accentColor : Color.gray.opacity(0.4))
                    .frame(width: 7, height: 7)

                Text(summary.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)

                if let plan = summary.planType, !plan.isEmpty {
                    Text(plan.uppercased())
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }

                Spacer()

                Text(rightStatusText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(barColor.gradient)
                        .frame(width: max(4, geo.size.width * CGFloat(clampedPercent / 100.0)))
                }
            }
            .frame(height: 5)

            HStack {
                Text("\(Formatters.tokens(summary.tokens.totalTokens)) tokens · \(summary.sessionCount) sess")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))

                Spacer()

                if let reset = Formatters.countdown(until: summary.rateLimitPrimary?.resetsAt) {
                    Text("resets in \(reset)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                } else if let cost = summary.tokens.costUSD, cost > 0 {
                    Text(String(format: "$%.3f", cost))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                } else {
                    Text("budget \(Formatters.tokens(summary.budgetTokens))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var rightStatusText: String {
        if !summary.available {
            return "not found"
        }
        return String(format: "%.0f%%", clampedPercent)
    }
}
