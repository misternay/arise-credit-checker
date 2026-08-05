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

struct SpendItem: Identifiable {
    let id: String
    let label: String
    let amount: Double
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

    private var pendingRefreshes = 0

    init(settings: Settings = SettingsStore.shared.load(),
         results: [String: Result<QuotaResponse, FetchError>] = [:]) {
        self.settings = settings
        self.results = results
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

    var spendItems: [SpendItem] {
        var items: [String: SpendItem] = [:]
        for account in accounts {
            guard case .success(let quota) = results[account.id] else { continue }
            for budget in quota.budgets ?? [] {
                for usage in budget.perModelUsage ?? [] {
                    let model = usage.model ?? "Unknown model"
                    let provider = usage.provider.map { " · \($0)" } ?? ""
                    let id = "\(account.id):\(model):\(usage.provider ?? "")"
                    let label = "\(model)\(provider)"
                    let amount = (items[id]?.amount ?? 0) + (usage.totalCost ?? 0)
                    items[id] = SpendItem(id: id, label: label, amount: amount)
                }
            }
        }
        return items.values.sorted { $0.amount > $1.amount }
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

    func addAccount(_ account: Account) {
        settings.accounts.append(account)
        SettingsStore.shared.save(settings)
        recordActivity(title: "Account added", detail: account.name, level: .success)
        refreshAll()
    }

    func updateAccount(id: String, name: String, baseURL: String, apiKey: String) {
        guard let index = settings.accounts.firstIndex(where: { $0.id == id }) else { return }
        settings.accounts[index].name = name
        settings.accounts[index].baseURL = baseURL
        if !apiKey.isEmpty { settings.accounts[index].apiKey = apiKey }
        results.removeValue(forKey: id)
        SettingsStore.shared.save(settings)
        recordActivity(title: "Account updated", detail: settings.accounts[index].name, level: .success)
        refreshAll()
    }

    func removeAccount(id: String) {
        let removedName = settings.accounts.first(where: { $0.id == id })?.name
        settings.accounts.removeAll { $0.id == id }
        results.removeValue(forKey: id)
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
