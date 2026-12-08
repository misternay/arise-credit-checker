import SwiftUI

struct OverviewView: View {
    @ObservedObject var model: CreditDashboardModel
    @Binding var expandedAccountID: String?
    let onSelectAccount: (Account) -> Void
    let onAddAccount: () -> Void

    var body: some View {
        let pools = model.providerPools
        VStack(alignment: .leading, spacing: 16) {
            SummaryCard(totals: model.totals)

            if !pools.isEmpty {
                AriseSectionHeader(title: "Provider budgets", detail: "\(pools.count) provider group\(pools.count == 1 ? "" : "s")")
                VStack(spacing: 10) {
                    ForEach(pools) { pool in
                        ProviderPoolView(pool: pool)
                    }
                }
            }

            AriseSectionHeader(title: "Accounts", detail: model.accounts.isEmpty ? nil : "\(model.accounts.count)")
            if model.accounts.isEmpty {
                emptyAccounts
            } else {
                VStack(spacing: 1) {
                    ForEach(model.accounts) { account in
                        AccountSummaryRow(summary: model.accountSummary(for: account)) {
                            onSelectAccount(account)
                        }
                        if account.id != model.accounts.last?.id {
                            Divider().overlay(AriseColors.line).padding(.leading, 30)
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

            if model.totals.errorCount > 0 {
                warningCallout
            }

            if let skills = model.skillUsage {
                AriseSectionHeader(title: "Skill usage", detail: model.accounts.count > 1 ? "all accounts" : nil)
                SkillUsageList(summary: skills, maxItems: 5, showsAccountCount: model.accounts.count > 1)
            }

            AriseSectionHeader(title: "Usage by model", detail: "this budget cycle")
            ModelUsageList(items: model.modelUsage, totals: model.usageTotals)
        }
    }

    private var emptyAccounts: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.2.badge.plus")
                .font(AriseTypography.title2)
                .foregroundStyle(AriseColors.secondary)
                .accessibilityHidden(true)
            Text("Add an account to see credit usage")
                .font(AriseTypography.headline)
                .foregroundStyle(AriseColors.primary)
            Text("Your API key stays in the local macOS settings file.")
                .font(AriseTypography.caption)
                .foregroundStyle(AriseColors.secondary)
                .multilineTextAlignment(.center)
            Button("Add Account…", action: onAddAccount)
                .buttonStyle(.borderedProminent)
                .tint(AriseColors.blue)
                .accessibilityLabel("Add account")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .ariseCard()
    }

    private var warningCallout: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AriseColors.amber)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Some accounts need attention")
                    .font(AriseTypography.footnote.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
                Text("Open Accounts to see the response error and try Refresh again.")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AriseColors.amber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AriseColors.amber.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Some accounts need attention")
    }
}

extension Account: Identifiable {
}
