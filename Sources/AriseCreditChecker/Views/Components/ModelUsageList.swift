import SwiftUI

/// Spend broken down by model: totals for the cycle, the input/output split,
/// and one row per model with its share, requests, tokens and unit costs.
struct ModelUsageList: View {
    let items: [ModelUsageDetail]
    let totals: UsageTotals
    var maxItems: Int = 6
    var showsCard = true

    var body: some View {
        if showsCard {
            content.ariseCard()
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if items.isEmpty {
                Text("No model usage reported yet")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .center)
            } else {
                summary
                Divider().overlay(AriseColors.line)
                VStack(spacing: 12) {
                    ForEach(visibleItems) { item in
                        ModelUsageRow(item: item)
                    }
                }
                if !hiddenItems.isEmpty {
                    let hiddenCost = hiddenItems.reduce(0) { $0 + $1.totalCost }
                    Text("+ \(hiddenItems.count) more model\(hiddenItems.count == 1 ? "" : "s") · \(fmtMoney(hiddenCost))")
                        .font(AriseTypography.caption2)
                        .foregroundStyle(AriseColors.tertiary)
                }
            }
        }
    }

    private var visibleItems: [ModelUsageDetail] { Array(items.prefix(max(maxItems, 0))) }
    private var hiddenItems: [ModelUsageDetail] { Array(items.dropFirst(max(maxItems, 0))) }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                MetricCell(label: "Spent", value: fmtMoney(totals.cost))
                MetricCell(label: "Requests", value: fmtInt(totals.requests))
                MetricCell(label: "Tokens", value: fmtCompact(totals.tokens))
                MetricCell(label: "Per 1M tok", value: fmtMoney(totals.costPerMillionTokens))
            }
            if totals.hasCostSplit {
                VStack(alignment: .leading, spacing: 5) {
                    AriseSplitBar(segments: [
                        .init(id: "input", value: totals.inputCost, tint: AriseColors.cyan),
                        .init(id: "output", value: totals.outputCost, tint: AriseColors.blue),
                        .init(id: "other", value: totals.additionalCost, tint: AriseColors.amber),
                    ])
                    // Two legend items fit on one line at popover width; a
                    // third ("Other") gets its own line so no share is cut off.
                    HStack(spacing: 10) {
                        legend("Input", totals.inputCost, AriseColors.cyan)
                        legend("Output", totals.outputCost, AriseColors.blue)
                        Spacer(minLength: 0)
                    }
                    if totals.additionalCost > 0 {
                        legend("Other", totals.additionalCost, AriseColors.amber)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cost split")
                .accessibilityValue(costSplitDescription)
            }
        }
    }

    private var costSplitDescription: String {
        var parts = [
            "Input \(fmtMoney(totals.inputCost))",
            "Output \(fmtMoney(totals.outputCost))",
        ]
        if totals.additionalCost > 0 { parts.append("Other \(fmtMoney(totals.additionalCost))") }
        return parts.joined(separator: ", ")
    }

    private func legend(_ label: String, _ amount: Double, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text("\(label) \(fmtMoney(amount)) · \(fmtShare(totals.cost > 0 ? amount / totals.cost : nil))")
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}

struct ModelUsageRow: View {
    let item: ModelUsageDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.model)
                    .font(AriseTypography.caption.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let provider = item.provider {
                    Text(provider)
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AriseColors.surfaceRaised, in: Capsule())
                }
                Spacer(minLength: 6)
                Text(fmtMoney(item.totalCost))
                    .font(AriseTypography.caption.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                    .monospacedDigit()
                Text(fmtShare(item.share))
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.secondary)
                    .monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
            }
            AriseMiniBar(value: item.share, tint: AriseColors.cyan)
            Text(statsLine)
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let costLine {
                Text(costLine)
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var statsLine: String {
        var parts = ["\(fmtInt(item.requests)) req", "\(fmtCompact(item.tokens)) tokens"]
        if item.requests > 0, item.tokens > 0 {
            parts.append("\(fmtCompact(item.tokens / item.requests)) tok/req")
        }
        if let perRequest = item.costPerRequest {
            parts.append("\(fmtMoney(perRequest))/req")
        }
        return parts.joined(separator: " · ")
    }

    private var costLine: String? {
        var parts: [String] = []
        if item.hasCostSplit {
            parts.append("in \(fmtMoney(item.inputCost))")
            parts.append("out \(fmtMoney(item.outputCost))")
            if item.additionalCost > 0 { parts.append("other \(fmtMoney(item.additionalCost))") }
        }
        if let perMillion = item.costPerMillionTokens {
            parts.append("\(fmtMoney(perMillion)) / 1M tok")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
