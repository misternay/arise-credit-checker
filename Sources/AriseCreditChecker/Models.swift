import Foundation

struct PerModelUsage: Decodable {
    var model: String?
    var provider: String?
    var totalRequests: Int?
    var totalTokens: Int?
    var totalCost: Double?
    var inputCost: Double? = nil
    var outputCost: Double? = nil
    var additionalCost: Double? = nil

    enum CodingKeys: String, CodingKey {
        case model, provider
        case totalRequests = "total_requests"
        case totalTokens = "total_tokens"
        case totalCost = "total_cost"
        case inputCost = "input_cost"
        case outputCost = "output_cost"
        case additionalCost = "additional_cost"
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
    var provider: String?
    var allowedModels: [String]?
    var blacklistedModels: [String]?
    var budgets: [Budget]?
    var weight: Double? = nil

    enum CodingKeys: String, CodingKey {
        case provider
        case allowedModels = "allowed_models"
        case blacklistedModels = "blacklisted_models"
        case budgets
        case weight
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

/// One row of `GET /v1/skill-tracker/my-usage`. Every field is decoded
/// leniently: a missing or malformed value becomes `nil` instead of failing
/// the whole response.
struct SkillUsageEntry: Decodable, Equatable {
    var skill: String?
    var uses: Int?
    var sessions: Int?
    var firstUsed: Date?
    var lastUsed: Date?

    enum CodingKeys: String, CodingKey {
        case skill, uses, sessions
        case firstUsed = "first_used"
        case lastUsed = "last_used"
    }

    init(skill: String?, uses: Int?, sessions: Int? = nil, firstUsed: Date? = nil, lastUsed: Date? = nil) {
        self.skill = skill
        self.uses = uses
        self.sessions = sessions
        self.firstUsed = firstUsed
        self.lastUsed = lastUsed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        skill = try? container.decodeIfPresent(String.self, forKey: .skill)
        uses = Self.lenientInt(container, .uses)
        sessions = Self.lenientInt(container, .sessions)
        // The gateway sends milliseconds ("…55.945Z"), which JSONDecoder's
        // .iso8601 strategy rejects, so dates are parsed from strings here.
        firstUsed = parseGatewayDate((try? container.decodeIfPresent(String.self, forKey: .firstUsed)) ?? nil)
        lastUsed = parseGatewayDate((try? container.decodeIfPresent(String.self, forKey: .lastUsed)) ?? nil)
    }

    private static func lenientInt(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
        // Int(Double) traps outside Int's range, so reject absurd values.
        if let value = try? container.decodeIfPresent(Double.self, forKey: key),
           value.isFinite, Swift.abs(value) < 1e15 {
            return Int(value)
        }
        return nil
    }
}

struct SkillUsageResponse: Decodable, Equatable {
    var username: String?
    var totalUses: Int?
    var skills: [SkillUsageEntry]?

    enum CodingKeys: String, CodingKey {
        case username
        case totalUses = "total_uses"
        case skills
    }

    init(username: String? = nil, totalUses: Int?, skills: [SkillUsageEntry]?) {
        self.username = username
        self.totalUses = totalUses
        self.skills = skills
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        username = try? container.decodeIfPresent(String.self, forKey: .username)
        totalUses = (try? container.decodeIfPresent(Int.self, forKey: .totalUses)) ?? nil
        // Decode row by row so one odd entry does not drop the whole list.
        skills = (try? container.decodeIfPresent([LossySkillEntry].self, forKey: .skills))?
            .compactMap(\.entry)
    }

    private struct LossySkillEntry: Decodable {
        let entry: SkillUsageEntry?

        init(from decoder: Decoder) throws {
            entry = try? SkillUsageEntry(from: decoder)
        }
    }
}

enum FetchError: Error, LocalizedError {
    case http(Int, String)
    case other(String)
    /// The gateway answered but this key has no access to the feature
    /// (HTTP 401/403/404). Shown as a quiet note, not as an account error.
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let reason): return "HTTP \(code) \(reason)"
        case .other(let message): return message
        case .unavailable(let message): return message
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
