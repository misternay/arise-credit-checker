import Combine
import Foundation

enum DashboardSection: String, CaseIterable, Identifiable {
    case overview, accounts, activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .accounts: return "Accounts"
        case .activity: return "Activity"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .accounts: return "person.2"
        case .activity: return "waveform.path.ecg"
        }
    }
}

enum AccountHealth: Equatable {
    case healthy, warning, critical, unlimited, loading, error

    var title: String {
        switch self {
        case .healthy: return "Healthy"
        case .warning: return "Warning"
        case .critical: return "Critical"
        case .unlimited: return "Uncapped"
        case .loading: return "Loading"
        case .error: return "Error"
        }
    }
}

struct AccountSummary {
    let account: Account
    let health: AccountHealth
    let used: Double
    let limit: Double
    let remaining: Double?
    let percentage: Double?
    let resetDate: Date?
    let errorMessage: String?

    var progress: Double { min(max((percentage ?? 0) / 100, 0), 1) }
}

struct CreditTotals {
    let used: Double
    let limit: Double
    let remaining: Double?
    let percentage: Double?
    let errorCount: Int
    let accountCount: Int
    let completedAccountCount: Int
    let successfulAccountCount: Int
    let uncappedAccountCount: Int

    var hasBudget: Bool { limit > 0 }
    var progress: Double { min(max((percentage ?? 0) / 100, 0), 1) }
    var isLoading: Bool { completedAccountCount < accountCount }
    var hasSuccessfulData: Bool { successfulAccountCount > 0 }
    var isUncapped: Bool { hasSuccessfulData && !hasBudget }
}

struct ActivityEvent: Identifiable {
    enum Level {
        case success, warning, error
    }

    let id = UUID()
    let date: Date
    let title: String
    let detail: String
    let level: Level
}

@MainActor
final class CreditDashboardModel: ObservableObject {
    @Published private(set) var settings: Settings
    @Published private(set) var results: [String: Result<QuotaResponse, FetchError>] = [:]
    @Published private(set) var activity: [ActivityEvent] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefresh: Date?
    @Published var selectedSection: DashboardSection = .overview
    /// Skill-tracker results per account. Kept apart from `results` so a
    /// key without skill access never counts as an account error or changes
    /// the credit totals.
    @Published private(set) var skillResults: [String: Result<SkillUsageResponse, FetchError>] = [:]

    private var pendingRefreshes = 0
    /// The latest skill request per account; an older reply that lands after
    /// an edit or removal is dropped.
    private var skillRequestTokens: [String: UUID] = [:]

    init(settings: Settings = SettingsStore.shared.load(),
         results: [String: Result<QuotaResponse, FetchError>] = [:],
         skillResults: [String: Result<SkillUsageResponse, FetchError>] = [:]) {
        self.settings = settings
        self.results = results
        self.skillResults = skillResults
        self.lastRefresh = settings.lastRefresh
    }

    var accounts: [Account] { settings.accounts }

    var totals: CreditTotals {
        var used = 0.0
        var limit = 0.0
        var errors = 0
        var completed = 0
        var successful = 0
        var uncapped = 0

        for account in accounts {
            switch results[account.id] {
            case .failure:
                errors += 1
                completed += 1
            case .success(let quota):
                completed += 1
                successful += 1
                let accountLimit = (quota.budgets ?? []).reduce(0) { $0 + $1.effectiveLimit }
                if accountLimit <= 0 { uncapped += 1 }
                for budget in quota.budgets ?? [] {
                    used += budget.currentUsage ?? 0
                    limit += budget.effectiveLimit
                }
            case .none: break
            }
        }

        let remaining = limit > 0 ? max(0, limit - used) : nil
        let percentage = limit > 0 ? used / limit * 100 : nil
        return CreditTotals(used: used,
                            limit: limit,
                            remaining: remaining,
                            percentage: percentage,
                            errorCount: errors,
                            accountCount: accounts.count,
                            completedAccountCount: completed,
                            successfulAccountCount: successful,
                            uncappedAccountCount: uncapped)
    }

    var lastRefreshText: String {
        guard let lastRefresh else { return "Not refreshed yet" }
        return DateFormatter.localizedString(from: lastRefresh,
                                              dateStyle: .none,
                                              timeStyle: .short)
    }

    /// Provider-family pools (DashScope, Huawei, …) merged across every
    /// account that loaded. When several accounts contribute, each provider
    /// budget row is labelled with its account name.
    var providerPools: [ProviderPool] {
        let loaded = accounts.compactMap { account -> (Account, QuotaResponse)? in
            guard let quota = quota(for: account) else { return nil }
            return (account, quota)
        }
        let labelAccounts = loaded.count > 1
        return mergeProviderPools(loaded.map { account, quota in
            makeProviderPools(for: quota, idPrefix: "\(account.id):").map { pool in
                guard labelAccounts else { return pool }
                var pool = pool
                pool.subBudgets = pool.subBudgets.map { subBudget in
                    var subBudget = subBudget
                    subBudget.scope = account.name
                    return subBudget
                }
                return pool
            }
        })
    }

    /// Per-model usage merged across every account that loaded.
    var modelUsage: [ModelUsageDetail] {
        mergeModelUsageDetails(accounts.flatMap { account -> [ModelUsageDetail] in
            guard let quota = quota(for: account) else { return [] }
            return modelUsageDetails(primaryModelUsage(quota))
        })
    }

    var usageTotals: UsageTotals { UsageTotals(modelUsage) }

    /// Skill usage merged across every account whose skill tracker answered;
    /// `nil` until at least one did.
    var skillUsage: SkillUsageSummary? {
        let responses = accounts.compactMap { account -> SkillUsageResponse? in
            guard case .success(let response) = skillResults[account.id] else { return nil }
            return response
        }
        return responses.isEmpty ? nil : summarizeSkillUsage(responses)
    }

    func skillUsage(for account: Account) -> SkillUsageSummary? {
        guard case .success(let response) = skillResults[account.id] else { return nil }
        return summarizeSkillUsage([response])
    }

    func skillUsageError(for account: Account) -> FetchError? {
        guard case .failure(let error) = skillResults[account.id] else { return nil }
        return error
    }

    func result(for account: Account) -> Result<QuotaResponse, FetchError>? {
        results[account.id]
    }

    func accountSummary(for account: Account) -> AccountSummary {
        guard let result = results[account.id] else {
            return AccountSummary(account: account,
                                  health: .loading,
                                  used: 0,
                                  limit: 0,
                                  remaining: nil,
                                  percentage: nil,
                                  resetDate: nil,
                                  errorMessage: nil)
        }

        switch result {
        case .failure(let error):
            return AccountSummary(account: account,
                                  health: .error,
                                  used: 0,
                                  limit: 0,
                                  remaining: nil,
                                  percentage: nil,
                                  resetDate: nil,
                                  errorMessage: error.localizedDescription)
        case .success(let quota):
            let budgets = quota.budgets ?? []
            let used = budgets.reduce(0) { $0 + ($1.currentUsage ?? 0) }
            let limit = budgets.reduce(0) { $0 + $1.effectiveLimit }
            let resetDate = budgets.compactMap { nextReset(lastReset: $0.lastReset, code: $0.resetDuration) }.min()

            guard limit > 0 else {
                return AccountSummary(account: account,
                                      health: .unlimited,
                                      used: used,
                                      limit: 0,
                                      remaining: nil,
                                      percentage: nil,
                                      resetDate: resetDate,
                                      errorMessage: nil)
            }

            let percentage = used / limit * 100
            let health: AccountHealth = percentage >= 90 ? .critical : (percentage >= 70 ? .warning : .healthy)
            return AccountSummary(account: account,
                                  health: health,
                                  used: used,
                                  limit: limit,
                                  remaining: max(0, limit - used),
                                  percentage: percentage,
                                  resetDate: resetDate,
                                  errorMessage: nil)
        }
    }

    func quota(for account: Account) -> QuotaResponse? {
        guard case .success(let quota) = results[account.id] else { return nil }
        return quota
    }

    func error(for account: Account) -> FetchError? {
        guard case .failure(let error) = results[account.id] else { return nil }
        return error
    }

    func refreshAll() {
        guard !isRefreshing else { return }
        let accountsToRefresh = accounts
        let refreshDate = Date()
        lastRefresh = refreshDate
        settings.lastRefresh = refreshDate
        SettingsStore.shared.save(settings)

        guard !accountsToRefresh.isEmpty else {
            recordActivity(title: "No accounts configured",
                           detail: "Add an account to begin checking credit.",
                           level: .warning)
            return
        }

        isRefreshing = true
        pendingRefreshes = accountsToRefresh.count
        for account in accountsToRefresh {
            refreshSkillUsage(for: account)
            fetchQuota(baseURL: account.baseURL, apiKey: account.apiKey) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.results[account.id] = result
                    self.pendingRefreshes -= 1
                    guard self.pendingRefreshes == 0 else { return }
                    self.isRefreshing = false
                    let failures = accountsToRefresh.reduce(into: 0) { count, account in
                        if case .failure = self.results[account.id] { count += 1 }
                    }
                    if failures == 0 {
                        self.recordActivity(title: "All accounts refreshed",
                                            detail: "\(accountsToRefresh.count) response\(accountsToRefresh.count == 1 ? "" : "s") parsed successfully.",
                                            level: .success)
                    } else if failures == accountsToRefresh.count {
                        self.recordActivity(title: "Account refresh failed",
                                            detail: "No account could be refreshed.",
                                            level: .error)
                    } else {
                        self.recordActivity(title: "Refresh completed with errors",
                                            detail: "\(failures) account\(failures == 1 ? "" : "s") could not be refreshed.",
                                            level: .warning)
                    }
                }
            }
        }
    }

    /// Fetches skill usage on its own track: it never touches `results`,
    /// `isRefreshing` or the refresh activity line.
    private func refreshSkillUsage(for account: Account) {
        let token = UUID()
        skillRequestTokens[account.id] = token
        fetchSkillUsage(baseURL: account.baseURL, apiKey: account.apiKey) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.skillRequestTokens[account.id] == token else { return }
                self.skillResults[account.id] = result
            }
        }
    }

    private func forgetSkillUsage(for id: String) {
        skillRequestTokens.removeValue(forKey: id)
        skillResults.removeValue(forKey: id)
    }

    func addAccount(_ account: Account) {
        settings.accounts.append(account)
        SettingsStore.shared.save(settings)
        recordActivity(title: "Account added", detail: account.name, level: .success)
        let wasRefreshing = isRefreshing
        refreshAll()
        // refreshAll() is a no-op while a refresh is running; skill usage has
        // its own track, so fetch it for the new key directly in that case.
        if wasRefreshing { refreshSkillUsage(for: account) }
    }

    func updateAccount(id: String, name: String, baseURL: String, apiKey: String) {
        guard let index = settings.accounts.firstIndex(where: { $0.id == id }) else { return }
        settings.accounts[index].name = name
        settings.accounts[index].baseURL = baseURL
        if !apiKey.isEmpty { settings.accounts[index].apiKey = apiKey }
        results.removeValue(forKey: id)
        forgetSkillUsage(for: id)
        SettingsStore.shared.save(settings)
        recordActivity(title: "Account updated", detail: settings.accounts[index].name, level: .success)
        let wasRefreshing = isRefreshing
        refreshAll()
        // Same as addAccount: don't leave the edited key without skill usage
        // until the next poll when a refresh was already in flight.
        if wasRefreshing { refreshSkillUsage(for: settings.accounts[index]) }
    }

    func removeAccount(id: String) {
        let removedName = settings.accounts.first(where: { $0.id == id })?.name
        settings.accounts.removeAll { $0.id == id }
        results.removeValue(forKey: id)
        forgetSkillUsage(for: id)
        SettingsStore.shared.save(settings)
        if let removedName {
            recordActivity(title: "Account removed", detail: removedName, level: .warning)
        }
    }

    func nextAccountID() -> String {
        var number = 1
        while settings.accounts.contains(where: { $0.id == "acc-\(number)" }) {
            number += 1
        }
        return "acc-\(number)"
    }

    private func recordActivity(title: String, detail: String, level: ActivityEvent.Level) {
        activity.insert(ActivityEvent(date: Date(), title: title, detail: detail, level: level), at: 0)
        if activity.count > 20 { activity.removeLast() }
    }
}
