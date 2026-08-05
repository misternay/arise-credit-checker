import SwiftUI

struct ActivityView: View {
    let activity: [ActivityEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Activity")
                    .font(AriseTypography.screenTitle)
                    .foregroundStyle(AriseColors.primary)
                Text("This session only; no new history is persisted.")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
            }

            if activity.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(AriseTypography.title2)
                        .foregroundStyle(AriseColors.secondary)
                        .accessibilityHidden(true)
                    Text("No activity yet")
                        .font(AriseTypography.headline)
                        .foregroundStyle(AriseColors.primary)
                    Text("Refreshes and account changes will appear here.")
                        .font(AriseTypography.caption)
                        .foregroundStyle(AriseColors.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .ariseCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(activity) { event in
                        activityRow(event)
                        if event.id != activity.last?.id {
                            Divider().overlay(AriseColors.line).padding(.leading, 38)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(AriseColors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AriseColors.line, lineWidth: 1)
                }
            }
        }
    }

    private func activityRow(_ event: ActivityEvent) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(for: event.level))
                .font(AriseTypography.footnote.weight(.semibold))
                .foregroundStyle(color(for: event.level))
                .frame(width: 28, height: 28)
                .background(color(for: event.level).opacity(0.12), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(AriseTypography.footnote.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                Text(event.detail)
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
                    .lineLimit(2)
                Text(event.date, style: .time)
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.title). \(event.detail). \(event.date.formatted(date: .omitted, time: .shortened))")
    }

    private func icon(for level: ActivityEvent.Level) -> String {
        switch level {
        case .success: return "checkmark"
        case .warning: return "exclamationmark"
        case .error: return "xmark"
        }
    }

    private func color(for level: ActivityEvent.Level) -> Color {
        switch level {
        case .success: return AriseColors.green
        case .warning: return AriseColors.amber
        case .error: return AriseColors.red
        }
    }
}
