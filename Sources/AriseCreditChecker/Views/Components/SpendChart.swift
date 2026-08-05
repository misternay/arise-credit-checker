import SwiftUI

struct SpendChart: View {
    let items: [SpendItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                Text("No model spend reported yet")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .center)
            } else {
                let visibleItems = Array(items.prefix(8))
                let maximum = max(visibleItems.map(\.amount).max() ?? 1, 0.01)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(visibleItems) { item in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(AriseColors.cyan)
                            .frame(maxWidth: .infinity)
                            .frame(height: max(7, CGFloat(item.amount / maximum) * 70))
                            .accessibilityLabel(item.label)
                            .accessibilityValue(fmtMoney(item.amount))
                    }
                }
                .frame(height: 76, alignment: .bottom)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Spend by model")
            }
            if let top = items.first {
                Text("Top model: \(top.label) · \(fmtMoney(top.amount))")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
                    .lineLimit(1)
            }
        }
        .ariseCard()
    }
}
