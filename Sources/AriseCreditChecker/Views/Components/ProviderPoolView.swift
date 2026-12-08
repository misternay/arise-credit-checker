import SwiftUI

/// One provider family (DashScope, Huawei, …): what can still be spent, the
/// provider budgets inside it, and the spend reported for its models.
struct ProviderPoolView: View {
    enum Style {
        /// A standalone card, for the Overview.
        case card
        /// A raised block inside an account's details.
        case inline
    }

    let pool: ProviderPool
    var style: Style = .card

    var body: some View {
        switch style {
        case .card:
            content.ariseCard()
        case .inline:
            content
                .padding(10)
                .background(AriseColors.surfaceRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 9) {
            header

            if pool.hasCappedBudget {
                AriseProgressBar(value: pool.progress,
                                 tint: usageTint(pool.pressure),
                                 accessibilityLabel: "\(pool.name) budget used")
                HStack {
                    Text("\(fmtMoney(pool.used)) of \(fmtMoney(pool.limit))")
                    Spacer()
                    if let reset = pool.resetDate {
                        Text("Resets \(fmtDate(reset))")
                    }
                }
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.secondary)
                .monospacedDigit()
            }

            if !pool.subBudgets.isEmpty {
                VStack(spacing: 8) {
                    if mergesAccounts {
                        // One row per provider; per-account rows live in the Accounts tab.
                        ForEach(summarizeByProvider(pool.subBudgets)) { summary in
                            summaryRow(summary)
                        }
                    } else {
                        ForEach(pool.subBudgets) { subBudget in
                            subBudgetRow(subBudget)
                        }
                    }
                }
                .padding(.top, 2)
            }

            if pool.cappedByKey {
                keyCapNote
            }

            usageSection
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Circle()
                .fill(pool.health.tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(pool.name)
                .font(AriseTypography.headline)
                .foregroundStyle(AriseColors.primary)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(remainingText)
                    .font(AriseTypography.metricSmall)
                    .foregroundStyle(pool.health.tint)
                    .monospacedDigit()
                Text(pool.health.title)
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(pool.name), \(pool.health.title), \(remainingText)")
    }

    private var remainingText: String {
        guard let remaining = pool.remaining else { return "Uncapped" }
        return "\(fmtMoney(remaining)) left"
    }

    private func subBudgetRow(_ subBudget: ProviderSubBudget) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(subBudget.label)
                    .foregroundStyle(AriseColors.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if subBudget.isCapped {
                    Text("\(fmtMoney(subBudget.used)) / \(fmtMoney(subBudget.limit))")
                        .foregroundStyle(AriseColors.secondary)
                        .monospacedDigit()
                    Text(String(format: "%.0f%%", subBudget.percentage ?? 0))
                        .foregroundStyle(usageTint(subBudget.percentage))
                        .monospacedDigit()
                        .frame(minWidth: 34, alignment: .trailing)
                } else {
                    Text("\(fmtMoney(subBudget.used)) spent")
                        .foregroundStyle(AriseColors.secondary)
                        .monospacedDigit()
                }
            }
            .font(AriseTypography.caption)
            if subBudget.isCapped {
                AriseMiniBar(value: (subBudget.percentage ?? 0) / 100,
                             tint: usageTint(subBudget.percentage))
            }
            Text("\(subBudgetRemainingText(subBudget)) · \(fmtDuration(subBudget.resetDuration))")
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.tertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(subBudget.label) budget")
        .accessibilityValue(subBudget.isCapped
            ? "\(fmtMoney(subBudget.used)) of \(fmtMoney(subBudget.limit)) used, \(subBudgetRemainingText(subBudget))"
            : "\(fmtMoney(subBudget.used)) spent, no cap")
    }

    /// True on the Overview when the pool combines several accounts.
    private var mergesAccounts: Bool {
        Set(pool.subBudgets.compactMap(\.scope)).count > 1
    }

    private func summaryRow(_ summary: ProviderBudgetSummary) -> some View {
        // Colour by the fullest account, so one nearly spent key still shows.
        let tint = usageTint(summary.fullest?.percentage ?? summary.percentage)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(summary.provider)
                    .foregroundStyle(AriseColors.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if summary.isCapped {
                    Text("\(fmtMoney(summary.cappedUsed)) / \(fmtMoney(summary.limit))")
                        .foregroundStyle(AriseColors.secondary)
                        .monospacedDigit()
                    Text(String(format: "%.0f%%", summary.percentage ?? 0))
                        .foregroundStyle(tint)
                        .monospacedDigit()
                        .frame(minWidth: 34, alignment: .trailing)
                } else {
                    Text("\(fmtMoney(summary.used)) spent")
                        .foregroundStyle(AriseColors.secondary)
                        .monospacedDigit()
                }
            }
            .font(AriseTypography.caption)
            if summary.isCapped {
                AriseMiniBar(value: (summary.percentage ?? 0) / 100, tint: tint)
            }
            Text(summaryCaption(summary))
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.provider) budgets")
        .accessibilityValue(summary.isCapped
            ? "\(fmtMoney(summary.cappedUsed)) of \(fmtMoney(summary.limit)) used. \(summaryCaption(summary))"
            : "\(fmtMoney(summary.used)) spent. \(summaryCaption(summary))")
    }

    private func summaryCaption(_ summary: ProviderBudgetSummary) -> String {
        var parts = [
            summary.remaining.map { "\(fmtMoney($0)) left" } ?? "No cap",
            "\(summary.accountCount) account\(summary.accountCount == 1 ? "" : "s")",
        ]
        if let fullest = summary.fullest,
           let percentage = fullest.percentage,
           percentage >= 70,
           let scope = fullest.scope {
            parts.append("\(scope) at \(Int(percentage.rounded()))%")
        }
        return parts.joined(separator: " · ")
    }

    private func subBudgetRemainingText(_ subBudget: ProviderSubBudget) -> String {
        guard let remaining = subBudget.remaining else { return "No cap" }
        return "\(fmtMoney(remaining)) left"
    }

    private var keyCapNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock.fill")
                .foregroundStyle(AriseColors.blue)
                .accessibilityHidden(true)
            Text(keyCapText)
                .foregroundStyle(AriseColors.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(AriseTypography.caption2)
    }

    private var keyCapText: String {
        guard let keyRemaining = pool.keyRemaining else {
            return "The key budget is the tighter limit on some accounts."
        }
        if let nominal = pool.nominalRemaining {
            return "Provider budgets allow \(fmtMoney(nominal)), but the key budget only has \(fmtMoney(keyRemaining)) left."
        }
        if pool.hasCappedBudget {
            return "Some providers here have no budget of their own, so the key budget (\(fmtMoney(keyRemaining)) left) is the limit."
        }
        return "No provider budget. Spend is limited by the key budget (\(fmtMoney(keyRemaining)) left)."
    }

    @ViewBuilder
    private var usageSection: some View {
        if pool.usage.isEmpty {
            // Provider budgets can show spend even when the response has no
            // per-model rows (for example a key without a key-level budget).
            let budgetsShowSpend = pool.subBudgets.contains { $0.used > 0 }
            Text(budgetsShowSpend ? "No per-model breakdown in this response" : "No spend reported this cycle")
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.tertiary)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Spent \(fmtMoney(pool.usage.cost)) · \(fmtInt(pool.usage.requests)) req · \(fmtCompact(pool.usage.tokens)) tokens")
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.secondary)
                    .monospacedDigit()
                ForEach(pool.models) { model in
                    HStack(spacing: 5) {
                        Text(model.model)
                            .foregroundStyle(AriseColors.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let provider = model.provider {
                            Text("· \(provider)")
                                .foregroundStyle(AriseColors.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text("\(fmtMoney(model.totalCost)) · \(fmtShare(model.share))")
                            .foregroundStyle(AriseColors.secondary)
                            .monospacedDigit()
                    }
                    .font(AriseTypography.caption2)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 2)
        }
    }
}
