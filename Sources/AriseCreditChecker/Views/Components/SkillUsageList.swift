import SwiftUI

/// Skill usage from the gateway's skill tracker: totals, then one row per
/// skill with its uses, share, and when it was first and last used.
struct SkillUsageList: View {
    let summary: SkillUsageSummary
    var maxItems: Int = 5
    var showsCard = true
    /// Shown on the Overview, where rows can come from several keys.
    var showsAccountCount = false

    var body: some View {
        if showsCard {
            content.ariseCard()
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if summary.isEmpty {
                Text("No skill usage recorded yet")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 10) {
                    MetricCell(label: "Uses", value: fmtInt(summary.totalUses))
                    MetricCell(label: "Skills", value: fmtInt(summary.items.count))
                    MetricCell(label: "Last used", value: fmtRelative(summary.lastUsed))
                }
                Divider().overlay(AriseColors.line)
                VStack(spacing: 10) {
                    ForEach(visibleItems) { item in
                        SkillUsageRow(item: item, showsAccountCount: showsAccountCount)
                    }
                }
                if !hiddenItems.isEmpty {
                    let hiddenUses = hiddenItems.reduce(0) { $0 + $1.uses }
                    Text("+ \(hiddenItems.count) more skill\(hiddenItems.count == 1 ? "" : "s") · \(fmtInt(hiddenUses)) use\(hiddenUses == 1 ? "" : "s")")
                        .font(AriseTypography.caption2)
                        .foregroundStyle(AriseColors.tertiary)
                }
            }
        }
    }

    private var visibleItems: [SkillUsageItem] { Array(summary.items.prefix(max(maxItems, 0))) }
    private var hiddenItems: [SkillUsageItem] { Array(summary.items.dropFirst(max(maxItems, 0))) }
}

struct SkillUsageRow: View {
    let item: SkillUsageItem
    var showsAccountCount = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.skill)
                    .font(AriseTypography.caption.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                Text("\(fmtInt(item.uses)) use\(item.uses == 1 ? "" : "s")")
                    .font(AriseTypography.caption.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                    .monospacedDigit()
                Text(fmtShare(item.share))
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.secondary)
                    .monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
            }
            AriseMiniBar(value: item.share, tint: AriseColors.green)
            Text(detailLine)
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.skill)
        .accessibilityValue("\(fmtInt(item.uses)) uses, \(fmtShare(item.share)) of all uses. \(detailLine)")
    }

    private var detailLine: String {
        var parts: [String] = []
        // The tracker often reports 0 sessions next to real uses, so only
        // show sessions when there is a number worth reading.
        if item.sessions > 0 {
            parts.append("\(fmtInt(item.sessions)) session\(item.sessions == 1 ? "" : "s")")
        }
        let last = fmtRelative(item.lastUsed)
        parts.append("last \(last)")
        // Skip "first" when it would read the same as "last" ("1 hr ago").
        if let firstUsed = item.firstUsed, fmtRelative(firstUsed) != last {
            parts.append("first \(fmtRelative(firstUsed))")
        }
        if showsAccountCount, item.accountCount > 1 {
            parts.append("\(item.accountCount) accounts")
        }
        return parts.joined(separator: " · ")
    }
}
