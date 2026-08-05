import Foundation

struct PerModelUsage: Decodable {
    let model: String?
    let provider: String?
    let totalRequests: Int?
    let totalTokens: Int?
    let totalCost: Double?

    enum CodingKeys: String, CodingKey {
        case model, provider
        case totalRequests = "total_requests"
        case totalTokens = "total_tokens"
        case totalCost = "total_cost"
    }
}

struct Budget: Decodable {
    var id: String?
    var maxLimit: Double?
    var resetDuration: String?
    var lastReset: Date?
    var currentUsage: Double?
    var overrideAmount: Double?
    var overrideMode: String?
    var overrideCyclesRemaining: Int?
    var perModelUsage: [PerModelUsage]?

    enum CodingKeys: String, CodingKey {
        case id
        case maxLimit = "max_limit"
        case resetDuration = "reset_duration"
        case lastReset = "last_reset"
        case currentUsage = "current_usage"
        case overrideAmount = "override_amount"
        case overrideMode = "override_mode"
        case overrideCyclesRemaining = "override_cycles_remaining"
        case perModelUsage = "per_model_usage"
    }

    var overrideActive: Bool {
        (overrideAmount ?? 0) > 0 &&
            (overrideMode != "cycles" || (overrideCyclesRemaining ?? 0) > 0)
    }

    var effectiveLimit: Double {
        (maxLimit ?? 0) + (overrideActive ? (overrideAmount ?? 0) : 0)
    }
}

struct RateLimit: Decodable {
    var tokenMax: Double?
    var tokenCurrent: Double?
    var tokenReset: String?
    var requestMax: Double?
    var requestCurrent: Double?
    var requestReset: String?

    enum CodingKeys: String, CodingKey {
        case tokenMax = "token_max_limit"
        case tokenCurrent = "token_current_usage"
        case tokenReset = "token_reset_duration"
        case requestMax = "request_max_limit"
        case requestCurrent = "request_current_usage"
        case requestReset = "request_reset_duration"
    }

    var isEmpty: Bool { tokenMax == nil && requestMax == nil }
}

struct ProviderConfig: Decodable {
    let provider: String?
    let allowedModels: [String]?
    let blacklistedModels: [String]?
    let budgets: [Budget]?

    enum CodingKeys: String, CodingKey {
        case provider
        case allowedModels = "allowed_models"
        case blacklistedModels = "blacklisted_models"
        case budgets
    }
}

struct ModelConfig: Decodable {
    let modelName: String?
    let provider: String?
    let budgets: [Budget]?
    let rateLimit: RateLimit?

    enum CodingKeys: String, CodingKey {
        case modelName = "model_name"
        case provider
        case budgets
        case rateLimit = "rate_limit"
    }
}

struct QuotaResponse: Decodable {
    let virtualKeyName: String?
    let isActive: Bool?
    let budgets: [Budget]?
    let rateLimit: RateLimit?
    let providerConfigs: [ProviderConfig]?
    let modelConfigs: [ModelConfig]?

    enum CodingKeys: String, CodingKey {
        case virtualKeyName = "virtual_key_name"
        case isActive = "is_active"
        case budgets
        case rateLimit = "rate_limit"
        case providerConfigs = "provider_configs"
        case modelConfigs = "model_configs"
    }
}

enum FetchError: Error, LocalizedError {
    case http(Int, String)
    case other(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let reason): return "HTTP \(code) \(reason)"
        case .other(let message): return message
        }
    }
}

struct Account: Codable, Equatable {
    var id: String
    var name: String
    var baseURL: String
    var apiKey: String
}

struct Settings: Codable {
    var accounts: [Account] = []
    var lastRefresh: Date?
}
