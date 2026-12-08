import Foundation

@main
@MainActor
struct ModelChecks {
    static func main() {
        verifyCappedTotals()
        verifyUncappedTotals()
        verifyFailureTotals()
        verifyProviderFamilies()
        verifyProviderPoolsSplitByFamily()
        verifyPoolsDoNotChangeTotals()
        verifyCriticalSubBudgetDrivesHealth()
        verifyUncappedProviderLimitedByKey()
        verifyOverlappingWindowsAreNotDoubleCounted()
        verifyMergedPoolsAcrossAccounts()
        verifyUncappedSiblingUnboundsFamily()
        verifyUncappedBudgetWithSpendIsListed()
        verifyMergeOnlyCountsKeysThatLimit()
        verifyModelUsageDetails()
        verifyDecodingCostSplit()
        verifyCompactFormatting()
        verifyGatewayDates()
        verifySkillUsageDecoding()
        verifySkillUsageSummary()
        verifySkillUsageStaysOffTheCreditPath()
        print("✓ Model checks passed")
    }

    // MARK: - Skill usage

    private static func verifyGatewayDates() {
        let expected = Date(timeIntervalSince1970: 1_796_740_375)  // 2026-12-08T14:32:55Z
        require(parseGatewayDate("2026-12-08T14:32:55Z") == expected, "plain timestamp")
        require(Swift.abs((parseGatewayDate("2026-12-08T14:32:55.945Z") ?? .distantPast).timeIntervalSince(expected) - 0.945) < 0.001,
                "millisecond timestamp")
        require(Swift.abs((parseGatewayDate("2026-12-08T14:32:55.113643358Z") ?? .distantPast).timeIntervalSince(expected)) < 1,
                "nanosecond timestamp")
        require(parseGatewayDate("2026-12-08T21:32:55+07:00") == expected, "offset timestamp")
        require(parseGatewayDate("yesterday") == nil, "malformed timestamp")
        require(parseGatewayDate("") == nil && parseGatewayDate(nil) == nil, "empty timestamp")
        require(fmtRelative(expected, now: expected.addingTimeInterval(30)) == "just now", "relative: just now")
        require(fmtRelative(nil) == "—", "relative: missing date")
    }

    private static func verifySkillUsageDecoding() {
        let json = """
        {
          "username": "someone",
          "total_uses": 7,
          "skills": [
            {"skill": "skill-a", "uses": 4, "sessions": 0,
             "first_used": "2026-12-08T14:32:55.945Z", "last_used": "2026-12-08T14:34:00Z"},
            {"skill": "skill-b", "uses": 2.0, "first_used": "not a date"},
            "not an object",
            {"uses": 1}
          ]
        }
        """
        guard let response = try? JSONDecoder().decode(SkillUsageResponse.self, from: Data(json.utf8)) else {
            fatalError("Model check failed: skill usage response decodes")
        }
        require(response.totalUses == 7, "total uses")
        require(response.skills?.count == 3, "odd entries are skipped, the rest kept")
        let first = response.skills?[0]
        require(first?.skill == "skill-a" && first?.uses == 4 && first?.sessions == 0, "row fields")
        require(first?.firstUsed != nil && first?.lastUsed != nil, "both timestamp forms decode")
        let second = response.skills?[1]
        require(second?.uses == 2 && second?.firstUsed == nil && second?.lastUsed == nil, "lenient numbers and dates")

        let bare = try? JSONDecoder().decode(SkillUsageResponse.self, from: Data("{}".utf8))
        require(bare != nil && bare?.skills == nil && bare?.totalUses == nil, "an empty object decodes")

        // Absurd numbers must not trap (Int(Double) out of range, Int overflow).
        let corrupt = """
        {"total_uses": 9223372036854775807, "skills": [
          {"skill": "huge-float", "uses": 1e20},
          {"skill": "max-a", "uses": 9223372036854775807},
          {"skill": "max-b", "uses": 9223372036854775807}
        ]}
        """
        let decoded = try? JSONDecoder().decode(SkillUsageResponse.self, from: Data(corrupt.utf8))
        require(decoded?.skills?.first?.uses == nil, "out-of-range float becomes nil")
        let summary = summarizeSkillUsage([decoded].compactMap { $0 })
        require(summary.items.count == 3 && summary.totalUses > 0, "corrupt counts are clamped, not crashed on")
    }

    private static func verifySkillUsageSummary() {
        let early = Date(timeIntervalSince1970: 1_000)
        let middle = Date(timeIntervalSince1970: 2_000)
        let late = Date(timeIntervalSince1970: 3_000)
        let first = SkillUsageResponse(totalUses: 6, skills: [
            SkillUsageEntry(skill: "review", uses: 4, sessions: 2, firstUsed: middle, lastUsed: middle),
            SkillUsageEntry(skill: "deploy", uses: 2, sessions: 0, firstUsed: early, lastUsed: early),
            SkillUsageEntry(skill: "  ", uses: 9),
        ])
        let second = SkillUsageResponse(totalUses: nil, skills: [
            SkillUsageEntry(skill: "review", uses: 1, sessions: 1, firstUsed: early, lastUsed: late),
            SkillUsageEntry(skill: "alpha", uses: 2),
        ])
        let summary = summarizeSkillUsage([first, second])
        require(summary.totalUses == 9, "total trusts total_uses, falls back to the row sum")
        require(summary.items.map(\.skill) == ["review", "alpha", "deploy"], "sorted by uses, then name; blanks skipped")
        let review = summary.items[0]
        require(review.uses == 5 && review.sessions == 3, "uses and sessions add up across keys")
        require(review.firstUsed == early && review.lastUsed == late, "earliest first use, latest last use")
        require(review.accountCount == 2, "skill seen on two keys")
        require(close(review.share, 5.0 / 9.0), "share of total uses")
        require(summary.lastUsed == late, "summary last used")
        require(summarizeSkillUsage([]).isEmpty && summarizeSkillUsage([]).totalUses == 0, "no responses")
    }

    private static func verifySkillUsageStaysOffTheCreditPath() {
        let first = Account(id: "a", name: "First", baseURL: "https://example.invalid", apiKey: "k1")
        let second = Account(id: "b", name: "Second", baseURL: "https://example.invalid", apiKey: "k2")
        let usage = SkillUsageResponse(totalUses: 3, skills: [SkillUsageEntry(skill: "review", uses: 3)])
        let model = CreditDashboardModel(settings: Settings(accounts: [first, second], lastRefresh: nil),
                                         results: [first.id: .success(splitQuota()), second.id: .success(splitQuota())],
                                         skillResults: [first.id: .success(usage),
                                                        second.id: .failure(.unavailable("Skill usage is not available for this key"))])
        require(model.totals.errorCount == 0, "a key without skill access is not an account error")
        require(model.skillUsage?.totalUses == 3, "overview merges only keys that answered")
        require(model.skillUsage(for: first)?.items.first?.skill == "review", "per-account summary")
        require(model.skillUsage(for: second) == nil, "no summary for a key without access")
        require(model.skillUsageError(for: second)?.localizedDescription == "Skill usage is not available for this key",
                "quiet unavailable message")

        let none = CreditDashboardModel(settings: Settings(accounts: [first], lastRefresh: nil), results: [:])
        require(none.skillUsage == nil, "no skill section before any tracker answers")
    }

    // MARK: - Provider pools

    /// Synthetic quota with the same shape as the gateway's: a $150 key
    /// budget and provider budgets that add up to $300.
    private static func splitQuota() -> QuotaResponse {
        let usage = [
            PerModelUsage(model: "model-a", provider: "dashscope", totalRequests: 1_000, totalTokens: 288_000_000,
                          totalCost: 37.9, inputCost: 31.7, outputCost: 6.2, additionalCost: 0),
            PerModelUsage(model: "model-b", provider: "huawei", totalRequests: 500, totalTokens: 114_000_000,
                          totalCost: 9, inputCost: 8, outputCost: 1, additionalCost: 0),
            PerModelUsage(model: "model-b", provider: "dashscope", totalRequests: 40, totalTokens: 400_000,
                          totalCost: 0.1, inputCost: 0.06, outputCost: 0.04, additionalCost: 0),
        ]
        return quota(budgets: [budget(id: "key", limit: 150, used: 47, reset: "1M", usage: usage)],
                     providers: [
                         provider("dashscope", budget(id: "ds", limit: 50, used: 38, reset: "1M")),
                         provider("huawei", budget(id: "hw", limit: 100, used: 9, reset: "1M")),
                         provider("dashscope_claude", budget(id: "dsc", limit: 50, used: 0, reset: "1M")),
                         provider("huawei_claude", budget(id: "hwc", limit: 100, used: 0, reset: "1M")),
                     ])
    }

    private static func verifyProviderFamilies() {
        require(ProviderFamily.key(for: "dashscope_claude") == "dashscope", "family of dashscope_claude")
        require(ProviderFamily.key(for: "HUAWEI") == "huawei", "family is case-insensitive")
        require(ProviderFamily.key(for: "_odd") == "odd", "leading underscore")
        require(ProviderFamily.key(for: nil) == ProviderFamily.unknownKey, "missing provider")
        require(ProviderFamily.key(for: "  ") == ProviderFamily.unknownKey, "blank provider")
        require(ProviderFamily.displayName(for: "dashscope") == "DashScope", "DashScope display name")
        require(ProviderFamily.displayName(for: "mistral") == "Mistral", "fallback display name")
    }

    private static func verifyProviderPoolsSplitByFamily() {
        let pools = makeProviderPools(for: splitQuota())
        require(pools.map(\.name) == ["DashScope", "Huawei"], "two pools, sorted by name")

        let dashscope = pools[0]
        require(dashscope.subBudgets.map(\.provider) == ["dashscope", "dashscope_claude"], "DashScope sub-budgets")
        require(close(dashscope.limit, 100), "DashScope limit")
        require(close(dashscope.used, 38), "DashScope used comes from provider budgets")
        require(close(dashscope.remaining, 62), "DashScope remaining")
        require(!dashscope.cappedByKey, "DashScope is not capped by the key")
        require(dashscope.health == .warning, "DashScope health follows its 76% sub-budget, not the 38% family")
        require(close(dashscope.usage.cost, 38), "DashScope model spend")
        require(dashscope.models.map(\.model) == ["model-a", "model-b"], "DashScope models by spend")

        let huawei = pools[1]
        require(close(huawei.nominalRemaining, 191), "Huawei provider budgets alone")
        require(close(huawei.remaining, 103), "Huawei clamped to the key budget")
        require(huawei.cappedByKey, "Huawei is capped by the key")
        require(huawei.health == .healthy, "Huawei health")
        require(close(huawei.usage.cost, 9), "Huawei model spend")
    }

    private static func verifyPoolsDoNotChangeTotals() {
        let account = Account(id: "split", name: "Split", baseURL: "https://example.invalid", apiKey: "test-key")
        let model = makeModel(account: account, result: .success(splitQuota()))
        require(close(model.totals.limit, 150), "totals use the key budget, not provider budgets")
        require(close(model.totals.remaining, 103), "totals remaining unchanged")
        require(model.providerPools.map(\.name) == ["DashScope", "Huawei"], "dashboard pools")
        require(model.providerPools.flatMap(\.subBudgets).allSatisfy { $0.scope == nil },
                "single account rows carry no account label")
    }

    private static func verifyCriticalSubBudgetDrivesHealth() {
        let pools = makeProviderPools(for: quota(budgets: [budget(id: "key", limit: 1_000, used: 100, reset: "1M")],
                                                 providers: [
                                                     provider("dashscope", budget(id: "a", limit: 50, used: 48, reset: "1M")),
                                                     provider("dashscope_claude", budget(id: "b", limit: 500, used: 0, reset: "1M")),
                                                 ]))
        require(pools.count == 1, "one family")
        require(pools[0].health == .critical, "a 96% sub-budget makes the pool critical")
    }

    private static func verifyUncappedProviderLimitedByKey() {
        let pools = makeProviderPools(for: quota(budgets: [budget(id: "key", limit: 100, used: 60, reset: "1M")],
                                                 providers: [ProviderConfig(provider: "openai",
                                                                            allowedModels: ["*"],
                                                                            blacklistedModels: [],
                                                                            budgets: nil)]))
        require(pools.count == 1, "uncapped provider still gets a pool")
        require(!pools[0].hasCappedBudget, "no provider cap")
        require(close(pools[0].remaining, 40), "limited by key remaining")
        require(pools[0].cappedByKey, "key is the limit")

        let uncapped = makeProviderPools(for: quota(budgets: [],
                                                    providers: [ProviderConfig(provider: "openai",
                                                                               allowedModels: nil,
                                                                               blacklistedModels: nil,
                                                                               budgets: nil)]))
        require(uncapped[0].remaining == nil, "nothing caps the pool")
        require(uncapped[0].health == .unlimited, "uncapped health")
    }

    private static func verifyOverlappingWindowsAreNotDoubleCounted() {
        let daily = budget(id: "daily", limit: 10, used: 5, reset: "1d",
                           usage: [PerModelUsage(model: "m", provider: "huawei", totalRequests: 5, totalTokens: 50, totalCost: 5)])
        let monthly = budget(id: "monthly", limit: 150, used: 47, reset: "1M",
                             usage: [PerModelUsage(model: "m", provider: "huawei", totalRequests: 47, totalTokens: 470, totalCost: 47)])
        let layered = quota(budgets: [daily, monthly],
                            providers: [provider("huawei", budget(id: "hw", limit: 100, used: 47, reset: "1M"))])
        let details = modelUsageDetails(primaryModelUsage(layered))
        require(details.count == 1 && close(details[0].totalCost, 47), "usage comes from the monthly window only")

        let pools = makeProviderPools(for: layered)
        require(close(pools[0].remaining, 5), "the daily key budget is the tightest limit")
        require(pools[0].cappedByKey, "capped by the daily key budget")
    }

    private static func verifyMergedPoolsAcrossAccounts() {
        let first = Account(id: "a", name: "First", baseURL: "https://example.invalid", apiKey: "k1")
        let second = Account(id: "b", name: "Second", baseURL: "https://example.invalid", apiKey: "k2")
        let model = CreditDashboardModel(settings: Settings(accounts: [first, second], lastRefresh: nil),
                                         results: [first.id: .success(splitQuota()), second.id: .success(splitQuota())])
        let pools = model.providerPools
        require(pools.map(\.name) == ["DashScope", "Huawei"], "merged families")
        require(close(pools[0].remaining, 124), "DashScope remaining adds up across keys")
        require(close(pools[1].remaining, 206), "Huawei clamped remaining adds up across keys")
        require(pools[0].subBudgets.count == 4, "every account's provider budgets are listed")
        require(Set(pools[0].subBudgets.map(\.id)).count == 4, "sub-budget ids stay unique")
        require(pools[0].subBudgets.allSatisfy { $0.scope != nil }, "rows are labelled with their account")
        require(close(model.usageTotals.cost, 94), "usage totals add up across keys")

        let summaries = summarizeByProvider(pools[0].subBudgets)
        require(summaries.map(\.provider) == ["dashscope", "dashscope_claude"], "one Overview row per provider")
        let dashscope = summaries[0]
        require(dashscope.accountCount == 2, "row counts its accounts")
        require(close(dashscope.limit, 100) && close(dashscope.cappedUsed, 76), "row adds up limits and spend")
        require(close(dashscope.remaining, 24), "row adds up what is left")
        require(close(dashscope.fullest?.percentage, 76), "row remembers the fullest account")
        require(dashscope.resetDuration == "1M", "shared reset window")
    }

    private static func verifyUncappedSiblingUnboundsFamily() {
        // dashscope is fully spent, but dashscope_claude has no provider cap,
        // so the family can still spend what the key allows.
        let pools = makeProviderPools(for: quota(budgets: [budget(id: "key", limit: 150, used: 47, reset: "1M")],
                                                 providers: [
                                                     provider("dashscope", budget(id: "ds", limit: 50, used: 50, reset: "1M")),
                                                     ProviderConfig(provider: "dashscope_claude",
                                                                    allowedModels: ["*"],
                                                                    blacklistedModels: [],
                                                                    budgets: []),
                                                 ]))
        require(pools.count == 1, "one family")
        let pool = pools[0]
        require(pool.hasUncappedProvider, "uncapped sibling detected")
        require(pool.nominalRemaining == nil, "provider budgets no longer bound the family")
        require(close(pool.remaining, 103), "remaining is what the key allows, not $0")
        require(pool.cappedByKey, "the key is the limit")
        require(pool.hasCappedBudget && pool.subBudgets.count == 1, "the capped sibling still shows its bar and row")
    }

    private static func verifyUncappedBudgetWithSpendIsListed() {
        let pools = makeProviderPools(for: quota(budgets: [],
                                                 providers: [provider("dashscope",
                                                                      budget(id: "open", limit: nil, used: 12, reset: "1M"))]))
        require(pools[0].subBudgets.count == 1, "uncapped budget with spend gets a row")
        let row = pools[0].subBudgets[0]
        require(!row.isCapped && row.remaining == nil && row.percentage == nil, "uncapped row has no cap figures")
        require(close(row.used, 12), "uncapped row keeps its spend")
        require(pools[0].remaining == nil && pools[0].health == .unlimited, "nothing caps the family")
    }

    private static func verifyMergeOnlyCountsKeysThatLimit() {
        // Account A: Huawei is limited by its key (31% used). Account B: its
        // key is 92% used, but Huawei's own $50 budget is tighter than the
        // $80 the key has left, so B's key does not limit Huawei.
        let busyKey = quota(budgets: [budget(id: "key-b", limit: 1_000, used: 920, reset: "1M")],
                            providers: [provider("huawei", budget(id: "hw-b", limit: 50, used: 0, reset: "1M"))])
        let first = Account(id: "a", name: "First", baseURL: "https://example.invalid", apiKey: "k1")
        let second = Account(id: "b", name: "Second", baseURL: "https://example.invalid", apiKey: "k2")
        let mixed = CreditDashboardModel(settings: Settings(accounts: [first, second], lastRefresh: nil),
                                         results: [first.id: .success(splitQuota()), second.id: .success(busyKey)])
        guard let huawei = mixed.providerPools.first(where: { $0.id == "huawei" }) else {
            fatalError("Model check failed: merged Huawei pool missing")
        }
        require(close(huawei.remaining, 153), "merged remaining adds each key's clamped amount")
        require(huawei.cappedByKey, "one account is limited by its key")
        require(huawei.keyRemaining == nil, "no key total when only some keys limit the family")
        require(close(huawei.keyPercentage, 47.0 / 150 * 100), "only the limiting key's usage counts")
        require(huawei.health == .healthy, "a key that does not limit Huawei cannot make it critical")

        let same = CreditDashboardModel(settings: Settings(accounts: [first, second], lastRefresh: nil),
                                        results: [first.id: .success(splitQuota()), second.id: .success(splitQuota())])
        guard let bothLimited = same.providerPools.first(where: { $0.id == "huawei" }) else {
            fatalError("Model check failed: merged Huawei pool missing")
        }
        require(close(bothLimited.keyRemaining, 206), "key total when every key limits the family")
        require(close(bothLimited.nominalRemaining, 382), "provider totals add up")
    }

    private static func verifyModelUsageDetails() {
        let details = modelUsageDetails([
            PerModelUsage(model: "x", provider: "p", totalRequests: 10, totalTokens: 2_000_000, totalCost: 3,
                          inputCost: 2, outputCost: 1, additionalCost: 0),
            PerModelUsage(model: "x", provider: "p", totalRequests: 10, totalTokens: 2_000_000, totalCost: 3,
                          inputCost: 2, outputCost: 1, additionalCost: 0),
            PerModelUsage(model: "y", provider: "p", totalRequests: 0, totalTokens: 0, totalCost: nil,
                          inputCost: 1, outputCost: 1, additionalCost: 2),
        ])
        require(details.map(\.model) == ["x", "y"], "rows merged by model + provider and sorted by spend")
        require(details[0].requests == 20 && close(details[0].totalCost, 6), "merged amounts")
        require(close(details[0].share, 0.6), "share of spend")
        require(close(details[0].costPerRequest, 0.3), "cost per request")
        require(close(details[0].costPerMillionTokens, 1.5), "cost per million tokens")
        require(close(details[1].totalCost, 4), "missing total falls back to the cost split")
        require(details[1].costPerRequest == nil, "no requests, no per-request cost")
        let totals = UsageTotals(details)
        require(totals.requests == 20 && close(totals.cost, 10) && close(totals.additionalCost, 2), "usage totals")
    }

    private static func verifyDecodingCostSplit() {
        let json = """
        {
          "budgets": [{
            "max_limit": 150, "current_usage": 10, "reset_duration": "1M",
            "last_reset": "2026-12-01T00:00:00Z",
            "per_model_usage": [{
              "model": "m", "provider": "dashscope", "total_requests": 3, "total_tokens": 900,
              "total_cost": 1.5, "input_cost": 1.0, "output_cost": 0.4, "additional_cost": 0.1
            }]
          }],
          "provider_configs": [{ "provider": "dashscope", "weight": 0.5, "budgets": [] }]
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let quota = try? decoder.decode(QuotaResponse.self, from: Data(json.utf8)),
              let usage = quota.budgets?.first?.perModelUsage?.first else {
            fatalError("Model check failed: decoding the cost split")
        }
        require(close(usage.inputCost, 1.0) && close(usage.outputCost, 0.4) && close(usage.additionalCost, 0.1),
                "cost split decodes")
        require(close(quota.providerConfigs?.first?.weight, 0.5), "provider weight decodes")
    }

    private static func verifyCompactFormatting() {
        require(fmtCompact(950) == "950", "small counts stay whole")
        require(fmtCompact(1_000) == "1.0K", "thousands")
        require(fmtCompact(392_372) == "392.4K", "hundreds of thousands")
        require(fmtCompact(288_260_425) == "288.3M", "millions")
        require(fmtCompact(999_950) == "1.0M", "rounding moves to the next unit")
        require(fmtShare(0.808) == "80.8%", "share format")
    }

    private static func budget(id: String,
                               limit: Double?,
                               used: Double,
                               reset: String?,
                               usage: [PerModelUsage]? = nil) -> Budget {
        Budget(id: id,
               maxLimit: limit,
               resetDuration: reset,
               lastReset: nil,
               currentUsage: used,
               overrideAmount: nil,
               overrideMode: nil,
               overrideCyclesRemaining: nil,
               perModelUsage: usage)
    }

    private static func provider(_ name: String, _ budget: Budget) -> ProviderConfig {
        ProviderConfig(provider: name, allowedModels: ["*"], blacklistedModels: [], budgets: [budget])
    }

    private static func close(_ value: Double?, _ expected: Double) -> Bool {
        guard let value else { return false }
        return Swift.abs(value - expected) < 1e-9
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

    private static func quota(budgets: [Budget], providers: [ProviderConfig]? = nil) -> QuotaResponse {
        QuotaResponse(virtualKeyName: "test",
                      isActive: true,
                      budgets: budgets,
                      rateLimit: nil,
                      providerConfigs: providers,
                      modelConfigs: nil)
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ label: String) {
        guard condition() else { fatalError("Model check failed: \(label)") }
    }
}
