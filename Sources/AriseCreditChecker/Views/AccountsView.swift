import SwiftUI

struct AccountsView: View {
    @ObservedObject var model: CreditDashboardModel
    @Binding var expandedAccountID: String?
    let onEditAccount: (Account) -> Void
    let onRemoveAccount: (Account) -> Void
    let onAddAccount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Accounts")
                        .font(AriseTypography.screenTitle)
                        .foregroundStyle(AriseColors.primary)
                    Text("Detailed budgets, provider access, and rate limits")
                        .font(AriseTypography.caption)
                        .foregroundStyle(AriseColors.secondary)
                }
                Spacer()
                Button(action: onAddAccount) {
                    Image(systemName: "plus")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(AriseColors.blue)
                .accessibilityLabel("Add account")
            }

            if model.accounts.isEmpty {
                Text("No accounts configured yet.")
                    .font(AriseTypography.footnote)
                    .foregroundStyle(AriseColors.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .ariseCard()
            } else {
                ForEach(model.accounts) { account in
                    AccountCard(account: account,
                                summary: model.accountSummary(for: account),
                                quota: model.quota(for: account),
                                error: model.error(for: account),
                                skillUsage: model.skillUsage(for: account),
                                skillUsageError: model.skillUsageError(for: account),
                                isExpanded: expandedAccountID == account.id,
                                onToggle: {
                                    expandedAccountID = expandedAccountID == account.id ? nil : account.id
                                },
                                onEdit: { onEditAccount(account) },
                                onRemove: { onRemoveAccount(account) })
                }
            }
        }
    }
}
