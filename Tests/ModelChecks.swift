import Foundation

@main
@MainActor
struct ModelChecks {
    static func main() {
        verifyCappedTotals()
        verifyUncappedTotals()
        verifyFailureTotals()
        print("✓ Model checks passed")
    }

    private static func verifyCappedTotals() {
        let account = Account(id: "capped", name: "Capped", baseURL: "https://example.invalid", apiKey: "test-key")
        let budget = Budget(id: "monthly",
                            maxLimit: 100,
                            resetDuration: "1M",
                            lastReset: nil,
                            currentUsage: 40,
                            overrideAmount: nil,
                            overrideMode: nil,
                            overrideCyclesRemaining: nil,
                            perModelUsage: nil)
        let model = makeModel(account: account, result: .success(quota(budgets: [budget])))
        require(model.totals.remaining == 60, "capped remaining")
        require(model.totals.percentage == 40, "capped percentage")
        require(!model.totals.isUncapped, "capped classification")
        require(!model.totals.isLoading, "capped loading state")
    }

    private static func verifyUncappedTotals() {
        let account = Account(id: "uncapped", name: "Uncapped", baseURL: "https://example.invalid", apiKey: "test-key")
        let budget = Budget(id: "usage",
                            maxLimit: nil,
                            resetDuration: nil,
                            lastReset: nil,
                            currentUsage: 12.5,
                            overrideAmount: nil,
                            overrideMode: nil,
                            overrideCyclesRemaining: nil,
                            perModelUsage: nil)
        let model = makeModel(account: account, result: .success(quota(budgets: [budget])))
        require(model.totals.remaining == nil, "uncapped remaining")
        require(model.totals.used == 12.5, "uncapped usage")
        require(model.totals.isUncapped, "uncapped classification")
        require(!model.totals.isLoading, "uncapped loading state")
    }

    private static func verifyFailureTotals() {
        let account = Account(id: "failed", name: "Failed", baseURL: "https://example.invalid", apiKey: "test-key")
        let model = makeModel(account: account, result: .failure(.other("offline")))
        require(model.totals.errorCount == 1, "failure count")
        require(model.totals.completedAccountCount == 1, "failure completion")
        require(!model.totals.isLoading, "failure loading state")
    }

    private static func makeModel(account: Account,
                                  result: Result<QuotaResponse, FetchError>) -> CreditDashboardModel {
        CreditDashboardModel(settings: Settings(accounts: [account], lastRefresh: nil),
                             results: [account.id: result])
    }

    private static func quota(budgets: [Budget]) -> QuotaResponse {
        QuotaResponse(virtualKeyName: "test",
                      isActive: true,
                      budgets: budgets,
                      rateLimit: nil,
                      providerConfigs: nil,
                      modelConfigs: nil)
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ label: String) {
        guard condition() else { fatalError("Model check failed: \(label)") }
    }
}
