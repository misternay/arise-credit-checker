import SwiftUI

struct SummaryCard: View {
    let totals: CreditTotals

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(headline)
                        .font(AriseTypography.hero)
                        .foregroundStyle(AriseColors.primary)
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                    Text(subheadline)
                        .font(AriseTypography.footnote)
                        .foregroundStyle(AriseColors.secondary)
                }
                Spacer(minLength: 12)
                if totals.isLoading {
                    Label("Loading", systemImage: "hourglass")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.secondary)
                } else if totals.errorCount > 0 {
                    Label("\(totals.errorCount) error\(totals.errorCount == 1 ? "" : "s")",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.red)
                } else if totals.isUncapped {
                    Label("Uncapped", systemImage: "infinity")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.blue)
                } else if totals.accountCount == 0 {
                    Label("Setup", systemImage: "plus.circle")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.secondary)
                } else {
                    Label("Healthy", systemImage: "circle.fill")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.green)
                }
            }

            if totals.hasBudget {
                AriseProgressBar(value: totals.progress,
                                 tint: AriseColors.cyan,
                                 accessibilityLabel: "Total credit used")
            }

            HStack(spacing: 12) {
                MetricCell(label: "Spent", value: fmtMoney(totals.used))
                MetricCell(label: "Budget", value: totals.hasBudget ? fmtMoney(totals.limit) : "Uncapped")
                MetricCell(label: "Used", value: totals.percentage.map { String(format: "%.1f%%", $0) } ?? "—")
            }
        }
        .ariseCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Total credit summary")
    }

    private var headline: String {
        if let remaining = totals.remaining { return fmtMoney(remaining) }
        if totals.isUncapped { return totals.used > 0 ? fmtMoney(totals.used) : "Uncapped" }
        if totals.accountCount == 0 { return "No accounts" }
        if !totals.isLoading && totals.errorCount > 0 { return "Unavailable" }
        return "Loading…"
    }

    private var subheadline: String {
        if totals.hasBudget { return "remaining across all accounts" }
        if totals.isUncapped { return totals.used > 0 ? "spent across uncapped accounts" : "no spend cap reported" }
        if totals.accountCount == 0 { return "add an account to begin" }
        if !totals.isLoading && totals.errorCount > 0 { return "credit data could not be loaded" }
        return "checking credit across all accounts"
    }
}
