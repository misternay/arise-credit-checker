import AppKit
import SwiftUI

enum AriseColors {
    static let panel = Color(nsColor: NSColor(calibratedWhite: 0.07, alpha: 1))
    static let surface = Color(nsColor: NSColor(calibratedWhite: 0.105, alpha: 1))
    static let surfaceRaised = Color(nsColor: NSColor(calibratedWhite: 0.14, alpha: 1))
    static let track = Color(nsColor: NSColor(calibratedWhite: 0.16, alpha: 1))
    static let line = Color.white.opacity(0.12)
    static let lineStrong = Color.white.opacity(0.2)
    static let primary = Color.white.opacity(0.94)
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.42)
    static let blue = Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.53, blue: 1, alpha: 1))
    static let cyan = Color(nsColor: NSColor(calibratedRed: 0.33, green: 0.73, blue: 0.78, alpha: 1))
    static let green = Color(nsColor: NSColor(calibratedRed: 0.26, green: 0.83, blue: 0.62, alpha: 1))
    static let amber = Color(nsColor: NSColor(calibratedRed: 0.94, green: 0.71, blue: 0.37, alpha: 1))
    static let red = Color(nsColor: NSColor(calibratedRed: 1, green: 0.42, blue: 0.42, alpha: 1))
}

enum AriseTypography {
    static let hero = Font.system(.title, design: .rounded).weight(.bold)
    static let title2 = Font.title2
    static let screenTitle = Font.system(.title2, design: .rounded).weight(.bold)
    static let sectionTitle = Font.headline
    static let headline = Font.headline
    static let body = Font.body
    static let callout = Font.callout
    static let subheadline = Font.subheadline
    static let footnote = Font.footnote
    static let caption = Font.caption
    static let caption2 = Font.caption2
    static let badge = Font.caption2.weight(.semibold)
    static let metric = Font.system(.body, design: .rounded).weight(.semibold)
    static let metricSmall = Font.system(.callout, design: .rounded).weight(.semibold)
}

struct AriseCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(AriseColors.surface)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AriseColors.line, lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func ariseCard() -> some View { modifier(AriseCardModifier()) }
}

struct AriseProgressBar: View {
    let value: Double
    let tint: Color
    let accessibilityLabel: String

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AriseColors.track)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 7)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int(min(max(value, 0), 1) * 100)) percent")
    }
}

struct AriseStatusBadge: View {
    let health: AccountHealth

    private var tint: Color {
        switch health {
        case .healthy: return AriseColors.green
        case .warning: return AriseColors.amber
        case .critical, .error: return AriseColors.red
        case .unlimited: return AriseColors.blue
        case .loading: return AriseColors.secondary
        }
    }

    var body: some View {
        Label(health.title, systemImage: health == .loading ? "hourglass" : "circle.fill")
            .font(AriseTypography.badge)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityLabel("Status: \(health.title)")
    }
}

struct AriseSectionHeader: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(AriseTypography.sectionTitle)
                .foregroundStyle(AriseColors.primary)
            Spacer()
            if let detail {
                Text(detail)
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct AriseActionRow: View {
    let title: String
    let systemImage: String
    let shortcut: String?
    let tint: Color
    let action: () -> Void

    init(title: String,
         systemImage: String,
         shortcut: String? = nil,
         tint: Color = AriseColors.primary,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .frame(width: 20)
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(AriseTypography.caption)
                        .foregroundStyle(AriseColors.tertiary)
                }
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

extension AccountHealth {
    var tint: Color {
        switch self {
        case .healthy: return AriseColors.green
        case .warning: return AriseColors.amber
        case .critical, .error: return AriseColors.red
        case .unlimited: return AriseColors.blue
        case .loading: return AriseColors.secondary
        }
    }
}

/// A thin bar for secondary rows: provider budgets and model shares.
struct AriseMiniBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AriseColors.track)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// A bar split into coloured segments, for example input vs output cost.
struct AriseSplitBar: View {
    struct Segment: Identifiable {
        let id: String
        let value: Double
        let tint: Color
    }

    let segments: [Segment]

    var body: some View {
        let visible = segments.filter { $0.value > 0 }
        let total = visible.reduce(0) { $0 + $1.value }
        GeometryReader { proxy in
            let usable = max(0, proxy.size.width - 2 * CGFloat(max(visible.count - 1, 0)))
            HStack(spacing: 2) {
                ForEach(visible) { segment in
                    Capsule()
                        .fill(segment.tint)
                        .frame(width: total > 0 ? usable * CGFloat(segment.value / total) : 0)
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Bar colour for a usage percentage: cyan below 70%, amber from 70%, red
/// from 90%, blue when there is no cap to measure against.
func usageTint(_ percentage: Double?) -> Color {
    guard let percentage else { return AriseColors.blue }
    if percentage >= 90 { return AriseColors.red }
    if percentage >= 70 { return AriseColors.amber }
    return AriseColors.cyan
}

struct MetricCell: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(AriseTypography.caption2)
                .foregroundStyle(AriseColors.secondary)
            Text(value)
                .font(AriseTypography.metricSmall)
                .foregroundStyle(AriseColors.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
