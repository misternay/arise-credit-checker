import SwiftUI

struct CreditPopoverView: View {
    @ObservedObject var model: CreditDashboardModel
    let onAddAccount: () -> Void
    let onEditAccount: (Account) -> Void
    let onRemoveAccount: (Account) -> Void
    let onRefresh: () -> Void
    let onSettings: () -> Void
    let onQuit: () -> Void

    @State private var expandedAccountID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            Divider().overlay(AriseColors.line)

            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(AriseColors.line)
            footer
        }
        .frame(width: 420, height: 720)
        .background(AriseColors.panel)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .font(AriseTypography.sectionTitle)
                .foregroundStyle(AriseColors.blue)
                .frame(width: 28, height: 28)
                .background(AriseColors.blue.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(AppConfiguration.appName)
                    .font(AriseTypography.subheadline.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                Text(headerDetail)
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.secondary)
            }

            Spacer()

            Button(action: onRefresh) {
                Image(systemName: model.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(AriseTypography.headline)
                    .foregroundStyle(AriseColors.primary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(model.isRefreshing)
            .accessibilityLabel(model.isRefreshing ? "Refreshing accounts" : "Refresh accounts")
            .accessibilityHint("Updates credit and usage information")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
    }

    private var headerDetail: String {
        if model.accounts.isEmpty { return "No accounts configured" }
        return "\(model.accounts.count) account\(model.accounts.count == 1 ? "" : "s") · updated \(model.lastRefreshText)"
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(DashboardSection.allCases) { section in
                Button(action: {
                    if reduceMotion {
                        model.selectedSection = section
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            model.selectedSection = section
                        }
                    }
                }) {
                    Label(section.title, systemImage: section.systemImage)
                        .font(AriseTypography.caption.weight(.semibold))
                        .foregroundStyle(model.selectedSection == section ? AriseColors.primary : AriseColors.secondary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(model.selectedSection == section ? AriseColors.surfaceRaised : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.selectedSection == section ? [.isSelected] : [])
                .accessibilityLabel("\(section.title) tab")
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch model.selectedSection {
        case .overview:
            OverviewView(model: model,
                         expandedAccountID: $expandedAccountID,
                         onSelectAccount: { account in
                             expandedAccountID = account.id
                             model.selectedSection = .accounts
                         },
                         onAddAccount: onAddAccount)
        case .accounts:
            AccountsView(model: model,
                         expandedAccountID: $expandedAccountID,
                         onEditAccount: onEditAccount,
                         onRemoveAccount: onRemoveAccount,
                         onAddAccount: onAddAccount)
        case .activity:
            ActivityView(activity: model.activity)
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            AriseActionRow(title: "Add Account…", systemImage: "plus", shortcut: "⌘N", action: onAddAccount)
                .keyboardShortcut("n", modifiers: [.command])
            AriseActionRow(title: "Refresh", systemImage: "arrow.clockwise", shortcut: "⌘R", action: onRefresh)
                .disabled(model.isRefreshing)
            AriseActionRow(title: "Settings…", systemImage: "gearshape", action: onSettings)
            AriseActionRow(title: "Quit", systemImage: "power", shortcut: "⌘Q", tint: AriseColors.secondary, action: onQuit)
                .keyboardShortcut("q", modifiers: [.command])
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
