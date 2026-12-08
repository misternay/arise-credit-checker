import Foundation

/// Parses the gateway's ISO-8601 timestamps, with or without fractional
/// seconds ("2026-12-08T14:32:55.945Z", "2026-12-01T00:00:00Z", Go's
/// nanosecond form). Returns `nil` for anything else instead of throwing.
func parseGatewayDate(_ text: String?) -> Date? {
    guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }

    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = fractional.date(from: text) { return date }

    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    if let date = plain.date(from: text) { return date }

    // Last resort for long fractions the formatter may refuse: drop the
    // fraction and keep second precision.
    if let range = text.range(of: #"\.\d+"#, options: .regularExpression) {
        return plain.date(from: text.replacingCharacters(in: range, with: ""))
    }
    return nil
}

struct SkillUsageItem: Identifiable, Equatable {
    let skill: String
    var uses: Int
    var sessions: Int
    var firstUsed: Date?
    var lastUsed: Date?
    /// How many keys reported this skill.
    var accountCount: Int
    /// Fraction (0…1) of the summary's total uses.
    var share: Double

    var id: String { skill }
}

struct SkillUsageSummary: Equatable {
    var totalUses: Int
    var items: [SkillUsageItem]

    var isEmpty: Bool { items.isEmpty }
    var lastUsed: Date? { items.compactMap(\.lastUsed).max() }
    var totalSessions: Int { items.reduce(0) { $0 + $1.sessions } }
}

/// Merges one or more skill-tracker responses by skill name, the way the
/// /check-budget/ page lists them: sorted by uses, then name, each with its
/// share of the total. A response's `total_uses` is trusted when it is
/// positive; otherwise its rows are added up.
func summarizeSkillUsage(_ responses: [SkillUsageResponse]) -> SkillUsageSummary {
    // Keep counts in a sane range so a corrupt row (Int.max, a uint64
    // underflow) cannot overflow the sums below and crash the app.
    func count(_ value: Int?) -> Int { min(max(value ?? 0, 0), 1_000_000_000_000) }

    var merged: [String: SkillUsageItem] = [:]
    var total = 0

    for response in responses {
        var rowsSum = 0
        var seen = Set<String>()
        for entry in response.skills ?? [] {
            let name = (entry.skill ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let uses = count(entry.uses)
            rowsSum += uses

            var item = merged[name] ?? SkillUsageItem(skill: name, uses: 0, sessions: 0, firstUsed: nil,
                                                      lastUsed: nil, accountCount: 0, share: 0)
            item.uses += uses
            item.sessions += count(entry.sessions)
            item.firstUsed = [item.firstUsed, entry.firstUsed].compactMap { $0 }.min()
            item.lastUsed = [item.lastUsed, entry.lastUsed].compactMap { $0 }.max()
            if seen.insert(name).inserted { item.accountCount += 1 }
            merged[name] = item
        }
        let reported = count(response.totalUses)
        total += reported > 0 ? reported : rowsSum
    }

    let items = merged.values
        .map { item -> SkillUsageItem in
            var item = item
            item.share = total > 0 ? min(1, Double(item.uses) / Double(total)) : 0
            return item
        }
        .sorted { lhs, rhs in
            lhs.uses != rhs.uses ? lhs.uses > rhs.uses
                : lhs.skill.localizedCaseInsensitiveCompare(rhs.skill) == .orderedAscending
        }
    return SkillUsageSummary(totalUses: total, items: items)
}
