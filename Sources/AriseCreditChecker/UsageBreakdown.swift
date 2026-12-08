import Foundation

// MARK: - Provider families

/// Groups gateway provider names into billing families, so that
/// `dashscope` and `dashscope_claude` read as one DashScope pool and
/// `huawei` and `huawei_claude` read as one Huawei pool. The family is the
/// part of the provider name before the first underscore, so a provider the
/// app has never seen still lands in a sensible group of its own.
enum ProviderFamily {
    static let unknownKey = "unknown"

    private static let displayNames: [String: String] = [
        "anthropic": "Anthropic",
        "azure": "Azure",
        "bedrock": "Bedrock",
        "dashscope": "DashScope",
        "deepseek": "DeepSeek",
        "gemini": "Gemini",
        "huawei": "Huawei",
        "openai": "OpenAI",
        "vertex": "Vertex AI",
    ]

    static func key(for provider: String?) -> String {
        let raw = (provider ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let prefix = raw.split(separator: "_", omittingEmptySubsequences: true).first else {
            return unknownKey
        }
        return String(prefix)
    }

    static func displayName(for key: String) -> String {
        if let name = displayNames[key] { return name }
        if key == unknownKey { return "Unknown provider" }
        return key.prefix(1).uppercased() + key.dropFirst()
    }
}

// MARK: - Per-model usage

struct ModelUsageDetail: Identifiable, Equatable {
    let id: String
    let model: String
    let provider: String?
    var requests: Int
    var tokens: Int
    var totalCost: Double
    var inputCost: Double
    var outputCost: Double
    var additionalCost: Double
    /// Fraction (0…1) of the spend of the list this row was built in.
    var share: Double

    var costPerRequest: Double? { requests > 0 ? totalCost / Double(requests) : nil }
    var costPerMillionTokens: Double? { tokens > 0 ? totalCost / Double(tokens) * 1_000_000 : nil }
    var hasCostSplit: Bool { inputCost > 0 || outputCost > 0 || additionalCost > 0 }
}

struct UsageTotals: Equatable {
    var requests = 0
    var tokens = 0
    var cost = 0.0
    var inputCost = 0.0
    var outputCost = 0.0
    var additionalCost = 0.0

    var isEmpty: Bool { requests == 0 && tokens == 0 && cost == 0 }
    var costPerRequest: Double? { requests > 0 ? cost / Double(requests) : nil }
    var costPerMillionTokens: Double? { tokens > 0 ? cost / Double(tokens) * 1_000_000 : nil }
    var hasCostSplit: Bool { inputCost > 0 || outputCost > 0 || additionalCost > 0 }

    init() {}

    init(_ details: [ModelUsageDetail]) {
        for detail in details {
            requests += detail.requests
            tokens += detail.tokens
            cost += detail.totalCost
            inputCost += detail.inputCost
            outputCost += detail.outputCost
            additionalCost += detail.additionalCost
        }
    }
}

/// Approximate length of a Bifrost reset window (`1d`, `1M`, …) in seconds,
/// used only to rank windows against each other.
func approximateDurationSeconds(_ code: String?) -> Double? {
    guard let duration = parseDuration(code) else { return nil }
    let unit: Double
    switch duration.u {
    case "s": unit = 1
    case "m": unit = 60
    case "h": unit = 3_600
    case "d": unit = 86_400
    case "w": unit = 604_800
    case "M": unit = 2_592_000
    case "Y": unit = 31_536_000
    default: return nil
    }
    return unit * Double(duration.n)
}

/// The key budget whose per-model usage the app reports. Each key budget
/// carries per-model usage for its own reset window, and those windows
/// overlap (a daily window sits inside the monthly one), so adding them up
/// would count the same spend twice. The longest window covers the most spend.
func primaryUsageBudget(_ budgets: [Budget]) -> Budget? {
    let candidates = budgets.filter { !($0.perModelUsage ?? []).isEmpty }
    guard var best = candidates.first else { return nil }
    for budget in candidates.dropFirst()
    where (approximateDurationSeconds(budget.resetDuration) ?? 0) > (approximateDurationSeconds(best.resetDuration) ?? 0) {
        best = budget
    }
    return best
}

/// Per-model usage rows of the primary key budget.
func primaryModelUsage(_ quota: QuotaResponse) -> [PerModelUsage] {
    primaryUsageBudget(quota.budgets ?? [])?.perModelUsage ?? []
}

/// Turns raw usage rows into details merged by model + provider, sorted by
/// spend, each carrying its share of the total.
func modelUsageDetails(_ usages: [PerModelUsage]) -> [ModelUsageDetail] {
    mergeModelUsageDetails(usages.map { usage in
        let model = usage.model ?? "Unknown model"
        let input = usage.inputCost ?? 0
        let output = usage.outputCost ?? 0
        let additional = usage.additionalCost ?? 0
        return ModelUsageDetail(id: "\(model)|\(usage.provider ?? "")",
                                model: model,
                                provider: usage.provider,
                                requests: usage.totalRequests ?? 0,
                                tokens: usage.totalTokens ?? 0,
                                totalCost: usage.totalCost ?? (input + output + additional),
                                inputCost: input,
                                outputCost: output,
                                additionalCost: additional,
                                share: 0)
    })
}

/// Merges details that share a model + provider and recomputes each share
/// against the merged total.
func mergeModelUsageDetails(_ details: [ModelUsageDetail]) -> [ModelUsageDetail] {
    var merged: [String: ModelUsageDetail] = [:]
    for detail in details {
        if var existing = merged[detail.id] {
            existing.requests += detail.requests
            existing.tokens += detail.tokens
            existing.totalCost += detail.totalCost
            existing.inputCost += detail.inputCost
            existing.outputCost += detail.outputCost
            existing.additionalCost += detail.additionalCost
            merged[detail.id] = existing
        } else {
            merged[detail.id] = detail
        }
    }
    let total = merged.values.reduce(0) { $0 + $1.totalCost }
    return merged.values
        .map { detail -> ModelUsageDetail in
            var detail = detail
            detail.share = total > 0 ? detail.totalCost / total : 0
            return detail
        }
        .sorted { lhs, rhs in
            lhs.totalCost != rhs.totalCost ? lhs.totalCost > rhs.totalCost : lhs.id < rhs.id
        }
}

// MARK: - Provider pools

struct ProviderSubBudget: Identifiable, Equatable {
    let id: String
    /// Raw gateway provider name, such as `dashscope_claude`.
    let provider: String
    /// Account name, set when the Overview merges several accounts.
    var scope: String?
    let used: Double
    /// Effective limit; 0 for a provider budget that tracks spend without a cap.
    let limit: Double
    let resetDuration: String?
    let resetDate: Date?

    var isCapped: Bool { limit > 0 }
    var remaining: Double? { isCapped ? max(0, limit - used) : nil }
    var percentage: Double? { isCapped ? used / limit * 100 : nil }
    var label: String { scope.map { "\(provider) · \($0)" } ?? provider }
}

/// One provider's budgets added up across several accounts, so the merged
/// Overview shows one row per provider instead of one per provider × account.
struct ProviderBudgetSummary: Identifiable, Equatable {
    let provider: String
    let accountCount: Int
    /// Spend across every account's budget for this provider, capped or not.
    let used: Double
    /// Spend across the capped budgets only, measured against `limit`.
    let cappedUsed: Double
    let limit: Double
    /// Sum of what each capped budget still allows; `nil` when none is capped.
    let remaining: Double?
    /// The capped budget closest to its limit, so a nearly spent account is
    /// not hidden by the total.
    let fullest: ProviderSubBudget?
    /// Shared reset window, or `nil` when the accounts disagree.
    let resetDuration: String?

    var id: String { provider }
    var isCapped: Bool { limit > 0 }
    var percentage: Double? { isCapped ? cappedUsed / limit * 100 : nil }
}

func summarizeByProvider(_ subBudgets: [ProviderSubBudget]) -> [ProviderBudgetSummary] {
    Dictionary(grouping: subBudgets, by: \.provider)
        .map { provider, rows -> ProviderBudgetSummary in
            let capped = rows.filter(\.isCapped)
            let windows = Set(rows.compactMap(\.resetDuration))
            return ProviderBudgetSummary(provider: provider,
                                         accountCount: Set(rows.map { $0.scope ?? "" }).count,
                                         used: rows.reduce(0) { $0 + $1.used },
                                         cappedUsed: capped.reduce(0) { $0 + $1.used },
                                         limit: capped.reduce(0) { $0 + $1.limit },
                                         remaining: capped.isEmpty ? nil : capped.reduce(0) { $0 + ($1.remaining ?? 0) },
                                         fullest: capped.max { ($0.percentage ?? 0) < ($1.percentage ?? 0) },
                                         resetDuration: windows.count == 1 ? windows.first : nil)
        }
        .sorted { $0.provider < $1.provider }
}

/// One provider family's budget: the provider budgets that belong to it, the
/// spend reported for its models, and what can still be spent once the
/// key-level budget is taken into account.
struct ProviderPool: Identifiable {
    /// Family key, such as `dashscope`.
    let id: String
    let name: String
    var subBudgets: [ProviderSubBudget]
    /// Sum of `current_usage` of the binding budget of each provider.
    let used: Double
    /// Sum of the effective limit of the binding budget of each provider.
    let limit: Double
    /// What the provider budgets alone still allow. `nil` when they do not
    /// bound the family: no provider has a capped budget, or at least one
    /// provider in the family has no cap of its own.
    let nominalRemaining: Double?
    /// True when some provider in the family has no capped budget, so only
    /// the key budget limits what that provider can spend.
    let hasUncappedProvider: Bool
    /// `nominalRemaining` clamped to what the key budget still allows. Equal
    /// to the key's remaining when the family has no provider cap, and `nil`
    /// when nothing caps it at all.
    let remaining: Double?
    /// True when the key budget, not the provider budgets, is what limits
    /// further spend in this family.
    let cappedByKey: Bool
    /// What the key budget still allows, when the key is capped.
    let keyRemaining: Double?
    /// Usage percentage of the key budget, when the key is capped.
    let keyPercentage: Double?
    let usage: UsageTotals
    let models: [ModelUsageDetail]
    let resetDate: Date?

    /// True when at least one provider in the family has a capped budget, so
    /// there is a used-of-limit bar to draw.
    var hasCappedBudget: Bool { limit > 0 }
    var percentage: Double? { limit > 0 ? used / limit * 100 : nil }
    var progress: Double { min(max((percentage ?? 0) / 100, 0), 1) }

    /// The tightest constraint on this family: its fullest provider budget,
    /// or the key budget when that is what binds. A family-wide percentage
    /// would hide a provider budget that is nearly spent.
    var pressure: Double? {
        var values = subBudgets.compactMap(\.percentage)
        if cappedByKey, let keyPercentage { values.append(keyPercentage) }
        return values.max()
    }

    var health: AccountHealth {
        if let remaining, remaining <= 0 { return .critical }
        guard let pressure else { return remaining == nil ? .unlimited : .healthy }
        if pressure >= 90 { return .critical }
        if pressure >= 70 { return .warning }
        return .healthy
    }
}

private struct KeyCap {
    let remaining: Double
    let percentage: Double
}

/// What the key budgets still allow: the smallest remaining amount across the
/// capped key budgets, since every one of them has to have room for a request.
private func keyCap(_ budgets: [Budget]) -> KeyCap? {
    let capped = budgets.filter { $0.effectiveLimit > 0 }
    guard !capped.isEmpty else { return nil }
    let remaining = capped.map { max(0, $0.effectiveLimit - ($0.currentUsage ?? 0)) }.min() ?? 0
    let percentage = capped.map { ($0.currentUsage ?? 0) / $0.effectiveLimit * 100 }.max() ?? 0
    return KeyCap(remaining: remaining, percentage: percentage)
}

/// Splits one key's quota into provider-family pools, sorted by name.
func makeProviderPools(for quota: QuotaResponse, idPrefix: String = "") -> [ProviderPool] {
    struct Accumulator {
        var subBudgets: [ProviderSubBudget] = []
        var used = 0.0
        var limit = 0.0
        var nominalRemaining: Double?
        var hasUncappedProvider = false
        var usages: [PerModelUsage] = []
    }

    var families: [String: Accumulator] = [:]

    for (configIndex, config) in (quota.providerConfigs ?? []).enumerated() {
        let provider = config.provider ?? "unknown"
        let family = ProviderFamily.key(for: provider)
        var accumulator = families[family] ?? Accumulator()

        let budgets = config.budgets ?? []
        for (budgetIndex, budget) in budgets.enumerated() {
            // Capped budgets always get a row; an uncapped one only when it
            // has tracked spend worth showing.
            guard budget.effectiveLimit > 0 || (budget.currentUsage ?? 0) > 0 else { continue }
            let id = "\(idPrefix)\(provider)-\(budget.id ?? "\(configIndex).\(budgetIndex)")"
            accumulator.subBudgets.append(ProviderSubBudget(id: id,
                                                            provider: provider,
                                                            scope: nil,
                                                            used: budget.currentUsage ?? 0,
                                                            limit: max(budget.effectiveLimit, 0),
                                                            resetDuration: budget.resetDuration,
                                                            resetDate: nextReset(lastReset: budget.lastReset,
                                                                                 code: budget.resetDuration)))
        }

        let capped = budgets.filter { $0.effectiveLimit > 0 }
        if capped.isEmpty {
            // Nothing at provider level stops this provider; only the key does.
            accumulator.hasUncappedProvider = true
        }

        // A provider with several budgets (say daily and monthly) can only
        // spend what its tightest budget allows.
        if let binding = capped.min(by: { lhs, rhs in
            max(0, lhs.effectiveLimit - (lhs.currentUsage ?? 0)) < max(0, rhs.effectiveLimit - (rhs.currentUsage ?? 0))
        }) {
            let used = binding.currentUsage ?? 0
            accumulator.used += used
            accumulator.limit += binding.effectiveLimit
            accumulator.nominalRemaining = (accumulator.nominalRemaining ?? 0) + max(0, binding.effectiveLimit - used)
        }

        families[family] = accumulator
    }

    for usage in primaryModelUsage(quota) {
        families[ProviderFamily.key(for: usage.provider), default: Accumulator()].usages.append(usage)
    }

    let cap = keyCap(quota.budgets ?? [])

    return families.map { family, accumulator -> ProviderPool in
        // An uncapped provider can spend whatever the key allows, so the
        // capped siblings no longer bound the family as a whole.
        let nominal = accumulator.hasUncappedProvider ? nil : accumulator.nominalRemaining
        let remaining: Double?
        let cappedByKey: Bool
        switch (nominal, cap) {
        case let (nominal?, cap?):
            remaining = min(nominal, cap.remaining)
            cappedByKey = cap.remaining < nominal
        case let (nominal?, nil):
            remaining = nominal
            cappedByKey = false
        case let (nil, cap?):
            remaining = cap.remaining
            cappedByKey = true
        case (nil, nil):
            remaining = nil
            cappedByKey = false
        }
        let models = modelUsageDetails(accumulator.usages)
        return ProviderPool(id: family,
                            name: ProviderFamily.displayName(for: family),
                            subBudgets: accumulator.subBudgets.sorted { $0.provider < $1.provider },
                            used: accumulator.used,
                            limit: accumulator.limit,
                            nominalRemaining: nominal,
                            hasUncappedProvider: accumulator.hasUncappedProvider,
                            remaining: remaining,
                            cappedByKey: cappedByKey,
                            keyRemaining: cap?.remaining,
                            keyPercentage: cap?.percentage,
                            usage: UsageTotals(models),
                            models: models,
                            resetDate: accumulator.subBudgets.compactMap(\.resetDate).min())
    }
    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

/// Merges the pools of several keys family by family. Amounts add up because
/// every key has its own budgets; a family that is unbounded on any key is
/// unbounded overall.
///
/// Key-budget facts only carry over from the keys that actually limit the
/// family. The merged key note shows totals only when every key limits the
/// family (otherwise it falls back to a generic line), and a key that does
/// not limit the family never raises the merged pool's health.
func mergeProviderPools(_ poolsPerKey: [[ProviderPool]]) -> [ProviderPool] {
    var grouped: [String: [ProviderPool]] = [:]
    for pools in poolsPerKey {
        for pool in pools { grouped[pool.id, default: []].append(pool) }
    }

    func sumUnlessAnyNil(_ values: [Double?]) -> Double? {
        values.contains { $0 == nil } ? nil : values.reduce(0) { $0 + ($1 ?? 0) }
    }

    return grouped.map { family, pools -> ProviderPool in
        if pools.count == 1 { return pools[0] }
        let models = mergeModelUsageDetails(pools.flatMap(\.models))
        let everyKeyLimits = pools.allSatisfy { $0.cappedByKey && $0.keyRemaining != nil }
        return ProviderPool(id: family,
                            name: pools[0].name,
                            subBudgets: pools.flatMap(\.subBudgets),
                            used: pools.reduce(0) { $0 + $1.used },
                            limit: pools.reduce(0) { $0 + $1.limit },
                            nominalRemaining: sumUnlessAnyNil(pools.map(\.nominalRemaining)),
                            hasUncappedProvider: pools.contains { $0.hasUncappedProvider },
                            remaining: sumUnlessAnyNil(pools.map(\.remaining)),
                            cappedByKey: pools.contains { $0.cappedByKey },
                            keyRemaining: everyKeyLimits ? sumUnlessAnyNil(pools.map(\.keyRemaining)) : nil,
                            keyPercentage: pools.filter(\.cappedByKey).compactMap(\.keyPercentage).max(),
                            usage: UsageTotals(models),
                            models: models,
                            resetDate: pools.compactMap(\.resetDate).min())
    }
    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}
