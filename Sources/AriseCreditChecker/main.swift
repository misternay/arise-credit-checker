// AriseCreditChecker — a native macOS menu bar app.
//
// Tracks remaining budget across one or more Bifrost virtual keys.
// Each account polls GET {base_url}/api/governance/virtual-keys/quota
// and renders the full Bifrost quota model: budgets (with overrides +
// per-model spend), rate limits, per-provider access, per-model configs.
//
// Built with AppKit: NSStatusItem + NSMenu. Single-file, no dependencies.

import AppKit
import Foundation

// MARK: - Constants

let appName = "Arise Credit"
let defaultBaseURL = "https://inf-bifrost.sandbox.vayu-krungthai.com"
let endpoint = "/api/governance/virtual-keys/quota"
let pollInterval: TimeInterval = 300 // 5 minutes

// MARK: - Bifrost models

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

    /// True when an override is actively adding to the limit right now.
    var overrideActive: Bool {
        (overrideAmount ?? 0) > 0 &&
            (overrideMode != "cycles" || (overrideCyclesRemaining ?? 0) > 0)
    }

    /// `effective_max_limit` if present; else max_limit + active override.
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

    var isEmpty: Bool {
        tokenMax == nil && requestMax == nil
    }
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
        case .other(let m): return m
        }
    }
}

// MARK: - Settings store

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

final class SettingsStore {
    static let shared = SettingsStore()

    private let url: URL = {
        let fm = FileManager.default
        let base = try! fm.url(for: .applicationSupportDirectory,
                               in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("Arise Credit", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }()

    private let queue = DispatchQueue(label: "settings.io")

    func load() -> Settings {
        var s = Settings()
        guard let data = try? Data(contentsOf: url) else { return s }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(Settings.self, from: data) {
            s = decoded
        }
        return s
    }

    func save(_ settings: Settings) {
        queue.async { [url] in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(settings) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

// MARK: - API

func fetchQuota(baseURL: String, apiKey: String,
                completion: @escaping (Result<QuotaResponse, FetchError>) -> Void) {
    let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: trimmed + endpoint) else {
        completion(.failure(.other("invalid URL")))
        return
    }
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.httpMethod = "GET"
    // sk-bf-* keys use Authorization: Bearer; custom keys use x-bf-vk header.
    if apiKey.hasPrefix("sk-bf-") {
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    } else {
        req.setValue(apiKey, forHTTPHeaderField: "x-bf-vk")
    }
    req.setValue("application/json", forHTTPHeaderField: "Accept")

    let task = URLSession.shared.dataTask(with: req) { data, response, error in
        if let error = error {
            completion(.failure(.other(error.localizedDescription)))
            return
        }
        guard let http = response as? HTTPURLResponse else {
            completion(.failure(.other("no response")))
            return
        }
        guard (200...299).contains(http.statusCode) else {
            // Try to extract a Bifrost-style error message.
            var msg = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            if let data = data,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = root["error"] as? [String: Any], let m = err["message"] as? String {
                msg = m
            }
            completion(.failure(.http(http.statusCode, msg)))
            return
        }
        guard let data = data else {
            completion(.failure(.other("empty body")))
            return
        }
        // Detect a non-JSON body (e.g. an HTML login page or web UI served by
        // the wrong host) and give an actionable message instead of a cryptic
        // "parse error". This is the common failure when the gateway URL points
        // at a web frontend instead of the API.
        let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let looksHTML = ct.contains("html") || data.prefix(20).contains(0x3C) /* "<" */
        if looksHTML {
            dumpDebug(data)
            completion(.failure(.other(
                "received HTML, not JSON — the Gateway URL probably points at a web page, not the API"
            )))
            return
        }
        dumpDebug(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let resp = try decoder.decode(QuotaResponse.self, from: data)
            completion(.success(resp))
        } catch {
            completion(.failure(.other("parse error: \(error.localizedDescription)")))
        }
    }
    task.resume()
}

private func dumpDebug(_ data: Data) {
    guard let url = debugDumpURL else { return }
    try? data.write(to: url, options: .atomic)
}

private var debugDumpURL: URL? = {
    let fm = FileManager.default
    guard let base = try? fm.url(for: .applicationSupportDirectory,
                                 in: .userDomainMask, appropriateFor: nil, create: true) else {
        return nil
    }
    let dir = base.appendingPathComponent("Arise Credit", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("last_response.json")
}()

// MARK: - Duration + reset helpers

let durationUnits: [Character: String] = [
    "s": "second", "m": "minute", "h": "hour",
    "d": "day", "w": "week", "M": "month", "Y": "year",
]

func parseDuration(_ code: String?) -> (n: Int, u: Character)? {
    guard let code = code?.trimmingCharacters(in: .whitespaces) else { return nil }
    guard let last = code.last, durationUnits[last] != nil else { return nil }
    let num = String(code.dropLast())
    guard let n = Int(num) else { return nil }
    return (n, last)
}

func fmtDuration(_ code: String?) -> String {
    guard let d = parseDuration(code) else { return code ?? "—" }
    let name = durationUnits[d.u] ?? "cycle"
    return d.n == 1 ? "per \(name)" : "per \(d.n) \(name)s"
}

/// Compute the next reset time given a last-reset and a duration code,
/// rolling forward if the stored last_reset is more than a cycle behind now.
func nextReset(lastReset: Date?, code: String?) -> Date? {
    guard let start = lastReset, let d = parseDuration(code) else { return nil }
    let cal = Calendar.current
    var t = start
    var guardCount = 0
    func step() {
        switch d.u {
        case "M": t = cal.date(byAdding: .month, value: d.n, to: t) ?? t
        case "Y": t = cal.date(byAdding: .year, value: d.n, to: t) ?? t
        default:
            let ms: TimeInterval
            switch d.u {
            case "s": ms = 1
            case "m": ms = 60
            case "h": ms = 3600
            case "d": ms = 86400
            case "w": ms = 604800
            default:  ms = 0
            }
            t = t.addingTimeInterval(ms * TimeInterval(d.n))
        }
    }
    repeat {
        step(); guardCount += 1
    } while t <= Date() && guardCount < 1000
    return t
}

// MARK: - Formatting + status

func fmtMoney(_ v: Double?) -> String {
    guard let v = v, !v.isNaN else { return "—" }
    let abs = Swift.abs(v)
    let dp = abs >= 1 ? 2 : (abs > 0 ? 4 : 2)
    let nf = NumberFormatter()
    nf.numberStyle = .currency
    nf.currencyCode = "USD"
    nf.minimumFractionDigits = 2
    nf.maximumFractionDigits = dp
    return nf.string(from: NSNumber(value: v)) ?? "—"
}

func fmtInt(_ v: Int?) -> String {
    guard let v = v else { return "—" }
    return NumberFormatter.localizedString(from: NSNumber(value: v), number: .decimal)
}

func fmtDate(_ d: Date?) -> String {
    guard let d = d else { return "—" }
    let df = DateFormatter()
    df.dateStyle = .short
    df.timeStyle = .short
    return df.string(from: d)
}

/// Bifrost color scale: green / amber / orange / red.
enum BudgetStatus {
    case onTrack, approach, near, reached, unlimited

    var glyph: String {
        switch self {
        case .onTrack: return "✓"
        case .approach: return "⚠"
        case .near: return "▲"
        case .reached: return "⛔"
        case .unlimited: return "∞"
        }
    }
}

func statusFor(pct: Double) -> BudgetStatus {
    if pct >= 100 { return .reached }
    if pct >= 90 { return .near }
    if pct >= 70 { return .approach }
    return .onTrack
}

func statusGlyph(_ s: BudgetStatus) -> String {
    switch s {
    case .onTrack: return "🟢"
    case .approach: return "🟡"
    case .near: return "🟠"
    case .reached: return "🔴"
    case .unlimited: return "🔵"
    }
}

// MARK: - App

final class CreditChecker {
    private let statusItem: NSStatusItem
    private var settings = SettingsStore.shared.load()
    private var results: [String: Result<QuotaResponse, FetchError>] = [:]

    private var headerItem = NSMenuItem(title: "Loading…", action: nil, keyEquivalent: "")
    private let accountsMenuItem = NSMenuItem(title: "Accounts", action: nil, keyEquivalent: "")
    private let addItem = NSMenuItem(title: "Add account…", action: #selector(onAdd), keyEquivalent: "n")
    private let refreshItem = NSMenuItem(title: "Refresh now", action: #selector(onRefresh), keyEquivalent: "r")
    private let quitItem = NSMenuItem(title: "Quit Arise Credit", action: #selector(onQuit), keyEquivalent: "q")

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "⏳"
        buildMenu()
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        accountsMenuItem.submenu = NSMenu()
        accountsMenuItem.isEnabled = true
        menu.addItem(accountsMenuItem)
        menu.addItem(.separator())

        addItem.target = self
        refreshItem.target = self
        quitItem.target = self
        menu.addItem(addItem)
        menu.addItem(refreshItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)

        statusItem.menu = menu
        render()
    }

    // MARK: actions
    @objc private func onRefresh() { refreshAll() }

    @objc private func onAdd() {
        AccountEditor.present(mode: .add) { [weak self] result in
            guard let self = self, let result = result else { return }
            var id = "acc-1"; var n = 1
            while self.settings.accounts.contains(where: { $0.id == id }) {
                n += 1; id = "acc-\(n)"
            }
            self.settings.accounts.append(Account(id: id, name: result.name, baseURL: result.baseURL, apiKey: result.apiKey))
            SettingsStore.shared.save(self.settings)
            self.refreshAll()
        }
    }

    @objc private func onEdit(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let account = settings.accounts.first(where: { $0.id == id }) else { return }
        AccountEditor.present(mode: .edit(account)) { [weak self] result in
            guard let self = self, let result = result,
                  let idx = self.settings.accounts.firstIndex(where: { $0.id == id }) else { return }
            var updated = self.settings.accounts[idx]
            updated.name = result.name
            updated.baseURL = result.baseURL
            if !result.apiKey.isEmpty { updated.apiKey = result.apiKey }
            self.settings.accounts[idx] = updated
            SettingsStore.shared.save(self.settings)
            self.refreshAll()
        }
    }

    @objc private func onRemove(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let account = settings.accounts.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove “\(account.name)”?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            settings.accounts.removeAll { $0.id == id }
            results.removeValue(forKey: id)
            SettingsStore.shared.save(settings)
            render()
        }
    }

    @objc private func onQuit() { NSApp.terminate(nil) }

    // MARK: polling
    func refreshAll() {
        if settings.accounts.isEmpty { render(); return }
        for account in settings.accounts {
            fetchQuota(baseURL: account.baseURL, apiKey: account.apiKey) { [weak self] result in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    self.results[account.id] = result
                    self.render()
                }
            }
        }
        settings.lastRefresh = Date()
        SettingsStore.shared.save(settings)
    }

    // MARK: render
    func render() {
        renderHeader()
        renderAccounts()
        renderStatusTitle()
    }

    private func renderHeader() {
        if settings.accounts.isEmpty {
            headerItem.title = "No accounts — Add account…"
            return
        }
        var totalUsed: Double = 0, totalLimit: Double = 0
        var hasBudget = false, errors = 0
        for account in settings.accounts {
            switch results[account.id] {
            case .none: break
            case .failure: errors += 1
            case .success(let q):
                for b in q.budgets ?? [] {
                    totalUsed += b.currentUsage ?? 0
                    totalLimit += b.effectiveLimit
                    if b.effectiveLimit > 0 { hasBudget = true }
                }
            }
        }
        var parts: [String] = []
        if hasBudget {
            let rem = max(0, totalLimit - totalUsed)
            let pct = totalLimit > 0 ? totalUsed / totalLimit * 100 : 0
            parts.append("\(fmtMoney(rem)) remaining of \(fmtMoney(totalLimit)) (\(String(format: "%.1f", pct))% used)")
        }
        if errors > 0 { parts.append("\(errors) error\(errors == 1 ? "" : "s")") }
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        headerItem.title = parts.isEmpty ? "Loading…   ·   updated \(ts)"
                                      : parts.joined(separator: " · ") + "   ·   updated \(ts)"
    }

    private func renderAccounts() {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        if settings.accounts.isEmpty {
            let item = NSMenuItem(title: "No accounts yet — use “Add account…”", action: nil, keyEquivalent: "")
            item.isEnabled = false
            submenu.addItem(item)
        } else {
            for account in settings.accounts {
                submenu.addItem(buildAccountRow(for: account))
            }
        }
        accountsMenuItem.submenu = submenu
    }

    private func buildAccountRow(for account: Account) -> NSMenuItem {
        let result = results[account.id]
        let quota: QuotaResponse? = { if case .success(let q) = result { return q } else { return nil } }()
        let err: FetchError? = { if case .failure(let e) = result { return e } else { return nil } }()

        // Headline: status glyph + name + remaining/spent.
        let glyph: String
        let balance: String
        if let err = err {
            glyph = "⚠️"; balance = err.errorDescription ?? "error"
        } else if let quota = quota {
            let used = (quota.budgets ?? []).reduce(0) { $0 + ($1.currentUsage ?? 0) }
            let limit = (quota.budgets ?? []).reduce(0) { $0 + $1.effectiveLimit }
            if limit > 0 {
                let pct = used / limit * 100
                glyph = statusGlyph(statusFor(pct: pct))
                balance = "\(fmtMoney(max(0, limit - used))) left"
            } else if used > 0 {
                glyph = "🔵"; balance = "\(fmtMoney(used)) spent"
            } else {
                glyph = "🟢"; balance = "unlimited"
            }
        } else {
            glyph = "⏳"; balance = "…"
        }
        let head = NSMenuItem(title: "\(glyph)  \(account.name)\t\(balance)", action: nil, keyEquivalent: "")
        head.isEnabled = true

        let detail = NSMenu()
        detail.autoenablesItems = false

        if let err = err {
            addItemToMenu(detail, "Error: \(err.errorDescription ?? "unknown")")
        } else if let quota = quota {
            // Key name + active status
            if let name = quota.virtualKeyName {
                addItemToMenu(detail, "Key: \(name)")
            }
            if let active = quota.isActive {
                addItemToMenu(detail, "Status: \(active ? "● Active" : "○ Inactive")")
            }
            detail.addItem(.separator())

            // Budgets
            let budgets = quota.budgets ?? []
            if budgets.isEmpty {
                addItemToMenu(detail, "Budget: no spend budget (unlimited)")
            } else {
                let label = budgets.count > 1 ? "Budgets" : "Budget"
                addSectionTitle(detail, label)
                for (i, b) in budgets.enumerated() {
                    let title = budgets.count > 1 ? "Budget \(i + 1)" : nil
                    addBudgetBlock(detail, b, title: title)
                    if i < budgets.count - 1 { detail.addItem(.separator()) }
                }
            }

            // Per-provider breakdown
            if let card = providerBreakdown(quota) {
                detail.addItem(.separator())
                addSectionTitle(detail, "By provider")
                for line in card { addItemToMenu(detail, line) }
            }

            // Rate limits
            if let rl = quota.rateLimit, !rl.isEmpty {
                detail.addItem(.separator())
                addSectionTitle(detail, "Rate limits")
                if let m = rl.tokenMax {
                    let pct = m > 0 ? (rl.tokenCurrent ?? 0) / m * 100 : 0
                    addItemToMenu(detail, "Tokens: \(fmtInt(Int(rl.tokenCurrent ?? 0))) / \(fmtInt(Int(m))) (\(String(format: "%.0f", pct))%) \(fmtDuration(rl.tokenReset))")
                }
                if let m = rl.requestMax {
                    let pct = m > 0 ? (rl.requestCurrent ?? 0) / m * 100 : 0
                    addItemToMenu(detail, "Requests: \(fmtInt(Int(rl.requestCurrent ?? 0))) / \(fmtInt(Int(m))) (\(String(format: "%.0f", pct))%) \(fmtDuration(rl.requestReset))")
                }
            }

            // Provider access
            if let pcs = quota.providerConfigs, !pcs.isEmpty {
                detail.addItem(.separator())
                addSectionTitle(detail, "Provider access")
                for pc in pcs {
                    let allowed = (pc.allowedModels ?? []).filter { $0 != "*" }
                    let allowedStr = allowed.isEmpty ? "all models" : allowed.joined(separator: ", ")
                    let blocked = (pc.blacklistedModels ?? []).filter { !$0.isEmpty }
                    let blockedStr = blocked.isEmpty ? "" : "  · blocked: \(blocked.joined(separator: ", "))"
                    addItemToMenu(detail, "\(pc.provider ?? "—"): \(allowedStr)\(blockedStr)")
                }
            }

            // Per-model configs
            if let mcs = quota.modelConfigs, !mcs.isEmpty {
                detail.addItem(.separator())
                addSectionTitle(detail, "Per-model limits")
                for mc in mcs {
                    let title = (mc.modelName ?? "—") + (mc.provider.map { "  ·  \($0)" } ?? "")
                    addItemToMenu(detail, title)
                    if let budgets = mc.budgets {
                        for b in budgets {
                            let used = b.currentUsage ?? 0
                            let limit = b.effectiveLimit
                            let pct = limit > 0 ? used / limit * 100 : 0
                            addItemToMenu(detail, "  budget: \(fmtMoney(used)) / \(fmtMoney(limit)) (\(String(format: "%.1f", pct))%) \(fmtDuration(b.resetDuration))")
                        }
                    }
                    if let rl = mc.rateLimit, !rl.isEmpty {
                        if let m = rl.tokenMax {
                            addItemToMenu(detail, "  tokens: \(fmtInt(Int(rl.tokenCurrent ?? 0))) / \(fmtInt(Int(m)))")
                        }
                        if let m = rl.requestMax {
                            addItemToMenu(detail, "  requests: \(fmtInt(Int(rl.requestCurrent ?? 0))) / \(fmtInt(Int(m)))")
                        }
                    }
                }
            }
        }

        detail.addItem(.separator())
        let editItem = NSMenuItem(title: "Edit…", action: #selector(onEdit), keyEquivalent: "")
        editItem.target = self; editItem.representedObject = account.id
        let removeItem = NSMenuItem(title: "Remove", action: #selector(onRemove), keyEquivalent: "")
        removeItem.target = self; removeItem.representedObject = account.id
        detail.addItem(editItem)
        detail.addItem(removeItem)

        head.submenu = detail
        return head
    }

    private func addSectionTitle(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title.uppercased(), action: nil, keyEquivalent: "")
        item.isEnabled = false
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        item.attributedTitle = NSAttributedString(string: title.uppercased(), attributes: attrs)
        menu.addItem(item)
    }

    private func addItemToMenu(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func addBudgetBlock(_ menu: NSMenu, _ b: Budget, title: String?) {
        let limit = b.effectiveLimit
        let used = b.currentUsage ?? 0
        let pct = limit > 0 ? used / limit * 100 : 0
        let st = statusFor(pct: pct)
        let reset = nextReset(lastReset: b.lastReset, code: b.resetDuration)

        if let title = title {
            addItemToMenu(menu, title)
        }
        addItemToMenu(menu, "\(st.glyph) \(fmtMoney(used)) of \(fmtMoney(limit)) \(fmtDuration(b.resetDuration))")
        addItemToMenu(menu, "  remaining: \(fmtMoney(max(0, limit - used)))  ·  \(String(format: "%.1f", pct))% used")
        if let reset = reset {
            addItemToMenu(menu, "  resets: \(fmtDate(reset))")
        }
        if b.overrideActive {
            let cycles = b.overrideCyclesRemaining.map { " (\($0) cycle\($0 > 1 ? "s" : "") left)" } ?? ""
            addItemToMenu(menu, "  includes \(fmtMoney(b.overrideAmount)) override\(cycles)")
        }

        // per-model spend table
        let models = (b.perModelUsage ?? []).sorted { ($0.totalCost ?? 0) > ($1.totalCost ?? 0) }
        if !models.isEmpty {
            for m in models {
                let parts: [String] = [
                    "    \(m.model ?? "—")",
                    m.provider ?? "all",
                    "\(fmtInt(m.totalRequests)) req",
                    fmtMoney(m.totalCost),
                ]
                addItemToMenu(menu, parts.joined(separator: "  ·  "))
            }
        }
    }

    /// Per-provider rows: provider budget (if any) merged with actual per-provider
    /// spend from the main budgets' per_model_usage.
    private func providerBreakdown(_ quota: QuotaResponse) -> [String]? {
        var rows: [String: (budget: Budget?, logSpend: Double)] = [:]
        for pc in quota.providerConfigs ?? [] {
            let b = (pc.budgets ?? [])?.first
            rows[pc.provider ?? "—"] = (budget: b, logSpend: 0)
        }
        for b in quota.budgets ?? [] {
            for m in b.perModelUsage ?? [] {
                guard let p = m.provider else { continue }
                if rows[p] == nil { rows[p] = (budget: nil, logSpend: 0) }
                rows[p]?.logSpend += m.totalCost ?? 0
            }
        }
        guard !rows.isEmpty else { return nil }

        return rows.sorted { a, z in
            let spendA = a.value.budget?.currentUsage ?? a.value.logSpend
            let spendZ = z.value.budget?.currentUsage ?? z.value.logSpend
            return spendZ > spendA
        }.map { (provider, r) in
            if let b = r.budget {
                let used = b.currentUsage ?? 0
                let limit = b.effectiveLimit
                let pct = limit > 0 ? used / limit * 100 : 0
                return "\(provider): \(fmtMoney(used)) / \(fmtMoney(limit)) (\(String(format: "%.0f", pct))%)"
            } else {
                return "\(provider): \(fmtMoney(r.logSpend)) spent this cycle"
            }
        }
    }

    private func renderStatusTitle() {
        if settings.accounts.isEmpty {
            statusItem.button?.title = "🔑"
            return
        }
        var totalUsed: Double = 0, totalLimit: Double = 0
        var hasBudget = false, errors = 0
        for account in settings.accounts {
            switch results[account.id] {
            case .none: break
            case .failure: errors += 1
            case .success(let q):
                for b in q.budgets ?? [] {
                    totalUsed += b.currentUsage ?? 0
                    totalLimit += b.effectiveLimit
                    if b.effectiveLimit > 0 { hasBudget = true }
                }
            }
        }
        if hasBudget {
            let rem = max(0, totalLimit - totalUsed)
            statusItem.button?.title = fmtMoney(rem) + (errors > 0 ? " ⚠️" : "")
        } else if errors > 0 {
            statusItem.button?.title = "⚠️"
        } else {
            statusItem.button?.title = "…"
        }
    }
}

// MARK: - Account editor (native sheet)

final class AccountEditor: NSObject, NSWindowDelegate {
    enum Mode { case add; case edit(Account) }

    private let window: NSWindow
    private let nameField = NSTextField()
    private let urlField = NSTextField()
    private let keyField = NSSecureTextField()
    private let mode: Mode
    private let completion: (Result?) -> Void

    struct Result { let name, baseURL, apiKey: String }
    private static var assocKey: UInt8 = 0

    private init(mode: Mode, completion: @escaping (Result?) -> Void) {
        self.mode = mode
        self.completion = completion
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.center()
        super.init()
        window.delegate = self
        build()
    }

    static func present(mode: Mode, completion: @escaping (Result?) -> Void) {
        let editor = AccountEditor(mode: mode, completion: completion)
        editor.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        objc_setAssociatedObject(editor.window, &assocKey, editor, .OBJC_ASSOCIATION_RETAIN)
    }

    private func build() {
        let content = NSView(frame: window.contentView!.bounds)
        content.autoresizingMask = [.width, .height]
        window.contentView = content

        let (initialName, initialURL, keyPlaceholder, title): (String, String, String, String) = {
            switch mode {
            case .add: return ("", defaultBaseURL, "sk-bf-…", "Add account")
            case .edit(let a): return (a.name, a.baseURL, "leave blank to keep current", "Edit account")
            }
        }()

        window.title = title
        nameField.stringValue = initialName
        nameField.placeholderString = "Work, Personal, Staging…"
        urlField.stringValue = initialURL
        urlField.placeholderString = "https://…"
        keyField.placeholderString = keyPlaceholder

        let stack = NSStackView(views: [
            labeledRow("Name", nameField),
            labeledRow("Gateway URL", urlField),
            labeledRow("Virtual key", keyField),
        ])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        let buttons = NSStackView(views: [saveButton(), cancelButton()])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(buttons)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
    }

    private func labeledRow(_ label: String, _ field: NSControl) -> NSView {
        let lbl = NSTextField(labelWithString: label)
        lbl.font = .systemFont(ofSize: 11, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        field.translatesAutoresizingMaskIntoConstraints = false
        let row = NSStackView(views: [lbl, field])
        row.orientation = .horizontal
        row.spacing = 12
        field.widthAnchor.constraint(equalToConstant: 280).isActive = true
        return row
    }

    private func saveButton() -> NSButton {
        let b = NSButton(title: "Save", target: self, action: #selector(save))
        b.keyEquivalent = "\r"; b.bezelStyle = .rounded
        return b
    }
    private func cancelButton() -> NSButton {
        let b = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        b.keyEquivalent = "\u{1b}"; b.bezelStyle = .rounded
        return b
    }

    @objc private func save() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let key = keyField.stringValue
        let finalName = name.isEmpty ? "Account" : name
        let finalURL = url.isEmpty ? defaultBaseURL : url
        if case .add = mode, key.trimmingCharacters(in: .whitespaces).isEmpty {
            flash(keyField); return
        }
        finish(Result(name: finalName, baseURL: finalURL, apiKey: key))
    }
    @objc private func cancel() { finish(nil) }

    private func finish(_ result: Result?) {
        completion(result)
        window.close()
        objc_setAssociatedObject(window, &AccountEditor.assocKey, nil, .OBJC_ASSOCIATION_RETAIN)
        NSApp.hide(nil)
    }

    private func flash(_ field: NSTextField) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            field.animator().backgroundColor = NSColor(calibratedRed: 1, green: 0.4, blue: 0.4, alpha: 0.4)
        } completionHandler: {
            field.backgroundColor = NSColor.textBackgroundColor
        }
    }
}

// MARK: - App entry point

final class AppDelegate: NSObject, NSApplicationDelegate {
    let checker = CreditChecker()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.checker.refreshAll()
        }
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.checker.refreshAll()
        }
        if let timer = timer { RunLoop.main.add(timer, forMode: .common) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
