import SwiftUI

struct AccountSummaryRow: View {
    let summary: AccountSummary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle()
                    .fill(color(for: summary.health))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.account.name)
                        .font(AriseTypography.headline)
                        .foregroundStyle(AriseColors.primary)
                    Text(subtitle)
                        .font(AriseTypography.caption)
                        .foregroundStyle(AriseColors.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(balance)
                        .font(AriseTypography.metricSmall)
                        .foregroundStyle(color(for: summary.health))
                        .monospacedDigit()
                    Text(summary.health.title)
                        .font(AriseTypography.caption2)
                        .foregroundStyle(AriseColors.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(AriseTypography.badge)
                    .foregroundStyle(AriseColors.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(summary.account.name), \(summary.health.title), \(balance)")
    }

    private var balance: String {
        if let remaining = summary.remaining { return fmtMoney(remaining) }
        if summary.health == .unlimited { return summary.used > 0 ? fmtMoney(summary.used) : "No limit" }
        if summary.health == .error { return "Unavailable" }
        return "Loading…"
    }

    private var subtitle: String {
        if let percentage = summary.percentage {
            let reset = summary.resetDate.map { " · resets \(relativeDate($0))" } ?? ""
            return "\(String(format: "%.1f%%", percentage)) used\(reset)"
        }
        if summary.health == .error { return summary.errorMessage ?? "Could not load account" }
        return summary.health == .unlimited ? "No spend budget" : "Checking credit…"
    }

    private func relativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func color(for health: AccountHealth) -> Color {
        switch health {
        case .healthy: return AriseColors.green
        case .warning: return AriseColors.amber
        case .critical, .error: return AriseColors.red
        case .unlimited: return AriseColors.blue
        case .loading: return AriseColors.secondary
        }
    }
}
