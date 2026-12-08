import SwiftUI

private struct IdentifiedBudget: Identifiable {
    let id: String
    let ordinal: Int
    let budget: Budget
}

private struct IdentifiedModelConfig: Identifiable {
    let id: String
    let config: ModelConfig
}

private struct ProviderAccessRow: Identifiable {
    let id: String
    let provider: String
    let detail: String
}

struct AccountCard: View {
    let account: Account
    let summary: AccountSummary
    let quota: QuotaResponse?
    let error: FetchError?
    var skillUsage: SkillUsageSummary? = nil
    var skillUsageError: FetchError? = nil
    let isExpanded: Bool
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(color(for: summary.health))
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.name)
                            .font(AriseTypography.headline)
                            .foregroundStyle(AriseColors.primary)
                            .lineLimit(1)
                        Text(account.baseURL)
                            .font(AriseTypography.caption2)
                            .foregroundStyle(AriseColors.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(balance)
                            .font(AriseTypography.metricSmall)
                            .foregroundStyle(color(for: summary.health))
                            .monospacedDigit()
                        Text(summary.health.title)
                            .font(AriseTypography.caption2)
                            .foregroundStyle(AriseColors.secondary)
                    }
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(AriseTypography.badge)
                        .foregroundStyle(AriseColors.tertiary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(account.name), \(summary.health.title), \(balance)")
            .accessibilityValue(isExpanded ? "Details expanded" : "Details collapsed")
            .accessibilityHint("Shows budget, provider, and rate limit details")

            if isExpanded {
                Divider().overlay(AriseColors.line)
                detail
                    .padding(12)
            }
        }
        .background(AriseColors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AriseColors.line, lineWidth: 1)
        }
    }

    private var balance: String {
        if let remaining = summary.remaining { return "\(fmtMoney(remaining)) left" }
        if summary.health == .unlimited { return summary.used > 0 ? "\(fmtMoney(summary.used)) spent" : "Uncapped" }
        if summary.health == .error { return "Unavailable" }
        return "Loading…"
    }

    @ViewBuilder
    private var detail: some View {
        if let error {
            // Skill usage comes from a different endpoint, so it can still
            // load when the quota call fails; the Overview counts it either way.
            VStack(alignment: .leading, spacing: 14) {
                detailError(error)
                skillSection
            }
        } else if let quota {
            VStack(alignment: .leading, spacing: 14) {
                keyStatus(quota)
                budgetSection(quota.budgets ?? [])

                let pools = makeProviderPools(for: quota, idPrefix: "\(account.id):")
                if !pools.isEmpty {
                    detailSection("Provider budgets") {
                        VStack(spacing: 8) {
                            ForEach(pools) { pool in
                                ProviderPoolView(pool: pool, style: .inline)
                            }
                        }
                    }
                }

                skillSection

                let usage = modelUsageDetails(primaryModelUsage(quota))
                if !usage.isEmpty {
                    detailSection("Usage by model") {
                        ModelUsageList(items: usage,
                                       totals: UsageTotals(usage),
                                       maxItems: Int.max,
                                       showsCard: false)
                    }
                }

                if let rateLimit = quota.rateLimit, !rateLimit.isEmpty {
                    rateLimitSection("Rate limits", rateLimit)
                }

                if let providerConfigs = quota.providerConfigs, !providerConfigs.isEmpty {
                    detailSection("Provider access") {
                        ForEach(providerAccessRows(providerConfigs)) { row in
                            detailLine(row.provider, row.detail)
                        }
                    }
                }

                if let modelConfigs = quota.modelConfigs, !modelConfigs.isEmpty {
                    modelSection(modelConfigs)
                }

                actionButtons
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Waiting for the first response…")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var skillSection: some View {
        if let skillUsage {
            detailSection("Skill usage") {
                SkillUsageList(summary: skillUsage, maxItems: 10, showsCard: false)
            }
        } else if let skillUsageError {
            detailSection("Skill usage") {
                Text(skillUsageError.localizedDescription)
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.tertiary)
            }
        }
    }

    private func detailError(_ error: FetchError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Could not load this account", systemImage: "exclamationmark.triangle.fill")
                .font(AriseTypography.footnote.weight(.semibold))
                .foregroundStyle(AriseColors.red)
            Text(error.localizedDescription)
                .font(AriseTypography.caption)
                .foregroundStyle(AriseColors.secondary)
                .textSelection(.enabled)
            actionButtons
        }
    }

    private func keyStatus(_ quota: QuotaResponse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let name = quota.virtualKeyName {
                detailLine("Virtual key", name)
            }
            if let active = quota.isActive {
                HStack {
                    Text("Status")
                        .foregroundStyle(AriseColors.secondary)
                    Spacer()
                    Label(active ? "Active" : "Inactive", systemImage: active ? "checkmark.circle.fill" : "circle")
                        .font(AriseTypography.caption.weight(.semibold))
                        .foregroundStyle(active ? AriseColors.green : AriseColors.amber)
                }
            }
        }
        .font(AriseTypography.caption)
    }

    private func budgetSection(_ budgets: [Budget]) -> some View {
        detailSection(budgets.isEmpty ? "Budget" : (budgets.count == 1 ? "Budget" : "Budgets")) {
            if budgets.isEmpty {
                Text("No spend budget · usage is uncapped")
                    .font(AriseTypography.caption)
                    .foregroundStyle(AriseColors.blue)
            } else {
                ForEach(identifiedBudgets(budgets)) { item in
                    budgetBlock(item.budget, title: budgets.count > 1 ? "Budget \(item.ordinal)" : nil)
                }
            }
        }
    }

    private func budgetBlock(_ budget: Budget, title: String?) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title)
                    .font(AriseTypography.caption.weight(.semibold))
                    .foregroundStyle(AriseColors.primary)
            }
            let limit = budget.effectiveLimit
            let used = budget.currentUsage ?? 0
            let percentage = limit > 0 ? used / limit * 100 : 0
            HStack {
                Text("\(fmtMoney(used)) of \(fmtMoney(limit))")
                    .font(AriseTypography.metricSmall)
                    .foregroundStyle(AriseColors.primary)
                    .monospacedDigit()
                Spacer()
                Text(String(format: "%.1f%%", percentage))
                    .font(AriseTypography.caption2.weight(.medium))
                    .foregroundStyle(color(for: percentage))
                    .monospacedDigit()
            }
            AriseProgressBar(value: limit > 0 ? used / limit : 0,
                             tint: color(for: percentage),
                             accessibilityLabel: "Budget usage")
            HStack {
                Text("\(fmtMoney(max(0, limit - used))) remaining")
                Spacer()
                Text(fmtDuration(budget.resetDuration))
            }
            .font(AriseTypography.caption2)
            .foregroundStyle(AriseColors.secondary)
            if let reset = nextReset(lastReset: budget.lastReset, code: budget.resetDuration) {
                Text("Resets \(fmtDate(reset))")
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.tertiary)
            }
            if budget.overrideActive {
                let cycles = budget.overrideCyclesRemaining.map { " · \($0) cycle\($0 == 1 ? "" : "s") left" } ?? ""
                Text("Includes \(fmtMoney(budget.overrideAmount)) override\(cycles)")
                    .font(AriseTypography.caption2)
                    .foregroundStyle(AriseColors.blue)
            }
        }
    }

    private func detailSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AriseTypography.badge)
                .foregroundStyle(AriseColors.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(AriseColors.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(AriseColors.primary)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .font(AriseTypography.caption)
    }

    private func rateLimitSection(_ title: String, _ rateLimit: RateLimit) -> some View {
        detailSection(title) {
            if let max = rateLimit.tokenMax {
                detailLine("Tokens", "\(fmtInt(Int(rateLimit.tokenCurrent ?? 0))) / \(fmtInt(Int(max))) · \(fmtDuration(rateLimit.tokenReset))")
            }
            if let max = rateLimit.requestMax {
                detailLine("Requests", "\(fmtInt(Int(rateLimit.requestCurrent ?? 0))) / \(fmtInt(Int(max))) · \(fmtDuration(rateLimit.requestReset))")
            }
        }
    }

    private func modelSection(_ configs: [ModelConfig]) -> some View {
        detailSection("Per-model limits") {
            ForEach(identifiedModelConfigs(configs)) { item in
                VStack(alignment: .leading, spacing: 4) {
                    let title = item.config.modelName ?? "Unknown model"
                    Text(title + (item.config.provider.map { " · \($0)" } ?? ""))
                        .font(AriseTypography.caption.weight(.semibold))
                        .foregroundStyle(AriseColors.primary)
                    ForEach(identifiedBudgets(item.config.budgets ?? [])) { budget in
                        let used = budget.budget.currentUsage ?? 0
                        let limit = budget.budget.effectiveLimit
                        detailLine("Budget", "\(fmtMoney(used)) / \(fmtMoney(limit)) · \(fmtDuration(budget.budget.resetDuration))")
                    }
                    if let rateLimit = item.config.rateLimit, !rateLimit.isEmpty {
                        if let max = rateLimit.tokenMax {
                            detailLine("Tokens", "\(fmtInt(Int(rateLimit.tokenCurrent ?? 0))) / \(fmtInt(Int(max)))")
                        }
                        if let max = rateLimit.requestMax {
                            detailLine("Requests", "\(fmtInt(Int(rateLimit.requestCurrent ?? 0))) / \(fmtInt(Int(max)))")
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button("Edit…", action: onEdit)
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("Remove", action: onRemove)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(AriseColors.red)
            Spacer()
        }
        .padding(.top, 2)
    }

    private func color(for percentage: Double) -> Color {
        if percentage >= 90 { return AriseColors.red }
        if percentage >= 70 { return AriseColors.amber }
        return AriseColors.cyan
    }

    private func color(for health: AccountHealth) -> Color {
        switch health {
        case .healthy: return AriseColors.green
        case .warning: return AriseColors.amber
        case .critical, .error: return AriseColors.red
        case .unlimited: return AriseColors.blue
        case .loading: return AriseColors.secondary
        }
    }

    private func identifiedBudgets(_ budgets: [Budget]) -> [IdentifiedBudget] {
        var occurrences: [String: Int] = [:]
        return budgets.enumerated().map { item in
            let budget = item.element
            let baseID = budget.id ?? [
                String(budget.maxLimit ?? -1),
                budget.resetDuration ?? "no-reset",
                String(budget.lastReset?.timeIntervalSince1970 ?? -1),
            ].joined(separator: "-")
            let occurrence = occurrences[baseID, default: 0]
            occurrences[baseID] = occurrence + 1
            return IdentifiedBudget(id: "\(account.id)-budget-\(baseID)-\(occurrence)",
                                    ordinal: item.offset + 1,
                                    budget: budget)
        }
    }

    private func identifiedModelConfigs(_ configs: [ModelConfig]) -> [IdentifiedModelConfig] {
        var occurrences: [String: Int] = [:]
        return configs.map { config in
            let baseID = "\(config.modelName ?? "unknown")-\(config.provider ?? "all")"
            let occurrence = occurrences[baseID, default: 0]
            occurrences[baseID] = occurrence + 1
            return IdentifiedModelConfig(id: "\(account.id)-model-\(baseID)-\(occurrence)", config: config)
        }
    }

    private func providerAccessRows(_ configs: [ProviderConfig]) -> [ProviderAccessRow] {
        var occurrences: [String: Int] = [:]
        return configs.map { config in
            let provider = config.provider ?? "Unknown provider"
            let occurrence = occurrences[provider, default: 0]
            occurrences[provider] = occurrence + 1
            let allowed = (config.allowedModels ?? []).filter { $0 != "*" }
            let allowedText = allowed.isEmpty ? "all models" : allowed.joined(separator: ", ")
            let blocked = (config.blacklistedModels ?? []).filter { !$0.isEmpty }
            let blockedText = blocked.isEmpty ? "" : " · blocked: \(blocked.joined(separator: ", "))"
            let weightText = config.weight.map { weight in
                " · weight \(weight == weight.rounded() ? String(format: "%.0f", weight) : String(format: "%.2f", weight))"
            } ?? ""
            return ProviderAccessRow(id: "\(account.id)-access-\(provider)-\(occurrence)",
                                     provider: provider,
                                     detail: "\(allowedText)\(blockedText)\(weightText)")
        }
    }
}
