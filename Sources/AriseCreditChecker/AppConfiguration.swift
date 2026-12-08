import Foundation

enum AppConfiguration {
    static let appName = "Arise Credit"
    static let defaultBaseURL = "https://inf-bifrost.sandbox.vayu-krungthai.com"
    static let endpoint = "/api/governance/virtual-keys/quota"
    /// Per-key skill usage, the same source the gateway's /check-budget/ page reads.
    static let skillUsageEndpoint = "/v1/skill-tracker/my-usage?format=json"
    static let pollInterval: TimeInterval = 300
}
