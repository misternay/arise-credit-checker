import Foundation

let durationUnits: [Character: String] = [
    "s": "second", "m": "minute", "h": "hour",
    "d": "day", "w": "week", "M": "month", "Y": "year",
]

func parseDuration(_ code: String?) -> (n: Int, u: Character)? {
    guard let code = code?.trimmingCharacters(in: .whitespaces),
          let unit = code.last,
          durationUnits[unit] != nil,
          let number = Int(code.dropLast()) else { return nil }
    return (number, unit)
}

func fmtDuration(_ code: String?) -> String {
    guard let duration = parseDuration(code) else { return code ?? "—" }
    let name = durationUnits[duration.u] ?? "cycle"
    return duration.n == 1 ? "per \(name)" : "per \(duration.n) \(name)s"
}

func nextReset(lastReset: Date?, code: String?) -> Date? {
    guard let start = lastReset, let duration = parseDuration(code) else { return nil }
    let calendar = Calendar.current
    var date = start
    var guardCount = 0

    func step() {
        switch duration.u {
        case "M": date = calendar.date(byAdding: .month, value: duration.n, to: date) ?? date
        case "Y": date = calendar.date(byAdding: .year, value: duration.n, to: date) ?? date
        default:
            let seconds: TimeInterval
            switch duration.u {
            case "s": seconds = 1
            case "m": seconds = 60
            case "h": seconds = 3_600
            case "d": seconds = 86_400
            case "w": seconds = 604_800
            default: seconds = 0
            }
            date = date.addingTimeInterval(seconds * TimeInterval(duration.n))
        }
    }

    repeat {
        step()
        guardCount += 1
    } while date <= Date() && guardCount < 1_000
    return date
}

func fmtMoney(_ value: Double?) -> String {
    guard let value, !value.isNaN else { return "—" }
    let absoluteValue = Swift.abs(value)
    let decimalPlaces = absoluteValue >= 1 ? 2 : (absoluteValue > 0 ? 4 : 2)
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = "USD"
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = decimalPlaces
    return formatter.string(from: NSNumber(value: value)) ?? "—"
}

func fmtInt(_ value: Int?) -> String {
    guard let value else { return "—" }
    return NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
}

/// Short count for large numbers: 950 → "950", 392,372 → "392.4K",
/// 288,260,425 → "288.3M".
func fmtCompact(_ value: Int?) -> String {
    guard let value else { return "—" }
    let suffixes = ["K", "M", "B", "T"]
    var scaled = Double(value)
    var suffixIndex = -1
    // 999.95 rather than 1000, so 999,950 reads "1.0M" instead of "1000.0K".
    while suffixIndex < suffixes.count - 1 && Swift.abs(scaled) >= 999.95 {
        scaled /= 1000
        suffixIndex += 1
    }
    guard suffixIndex >= 0 else { return "\(value)" }
    return String(format: "%.1f", scaled) + suffixes[suffixIndex]
}

/// Time since a date, short form: "3 min ago", "2 days ago".
func fmtRelative(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "—" }
    if Swift.abs(now.timeIntervalSince(date)) < 60 { return "just now" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    return formatter.localizedString(for: date, relativeTo: now)
}

/// A 0…1 fraction as a percentage: 0.808 → "80.8%".
func fmtShare(_ fraction: Double?) -> String {
    guard let fraction, !fraction.isNaN else { return "—" }
    return String(format: "%.1f%%", fraction * 100)
}

func fmtDate(_ date: Date?) -> String {
    guard let date else { return "—" }
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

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
