import Foundation
import EnMaaSCore

public func formatTokenCount(_ value: Int64) -> String {
    let thresholds: [(limit: Int64, suffix: String)] = [
        (1_000, "K"),
        (1_000_000, "M"),
        (1_000_000_000, "B"),
        (1_000_000_000_000, "T"),
    ]

    var divisor: Int64 = 1
    var suffix = ""
    for threshold in thresholds {
        if value >= threshold.limit {
            divisor = threshold.limit
            suffix = threshold.suffix
        }
    }

    guard divisor > 1 else {
        return String(value)
    }

    let scaled = Double(value) / Double(divisor)
    let rounded = (scaled * 10).rounded() / 10
    let text = rounded == rounded.rounded()
        ? String(format: "%.0f", rounded)
        : String(format: "%.1f", rounded)
    return text + suffix
}

public func formatEstimatedUSD(_ value: Decimal) -> String {
    "≈$" + formatUSDDisplayValue(value)
}

public func formatCompactUSD(_ value: Decimal) -> String {
    "$" + formatUSDDisplayValue(value)
}

public func formatPeriodHeading(for selection: UsageSelection, now: Date) -> String {
    selection == .thisMonth ? "Month to date" : formatRangeLabel(for: selection, now: now)
}

public func formatCompactTokenCount(_ value: Int64) -> String {
    formatCompactCount(value, unit: "tok")
}

public func formatCompactRequestCount(_ value: Int64) -> String {
    formatCompactCount(value, unit: "req")
}

private func formatCompactCount(_ value: Int64, unit: String) -> String {
    let thresholds: [(limit: Int64, suffix: String)] = [
        (1_000, "K"),
        (1_000_000, "M"),
        (1_000_000_000, "B"),
        (1_000_000_000_000, "T"),
    ]

    var divisor: Int64 = 1
    var suffix = ""
    for threshold in thresholds where value >= threshold.limit {
        divisor = threshold.limit
        suffix = threshold.suffix
    }

    guard divisor > 1 else {
        return "\(value) \(unit)"
    }

    let scaled = Double(value) / Double(divisor)
    let rounded = (scaled * 10).rounded() / 10
    let text = String(format: "%.1f", rounded)
    return "\(text)\(suffix) \(unit)"
}

public func formatRangeLabel(for selection: UsageSelection, now: Date) -> String {
    let title: String
    switch selection {
    case .today:
        title = "Today"
    case .thisMonth:
        title = "This Month"
    case .last7Days:
        title = "Last 7 Days"
    case .last30Days:
        title = "Last 30 Days"
    case .last90Days:
        title = "Last 90 Days"
    case .last12Months:
        title = "Last 12 Months"
    case .maxWindow:
        title = "last 24 months (max queryable window)"
    case .custom:
        title = "Custom Date Range"
    }

    do {
        let window = try selection.window(now: now)
        let start = formatUTCDate(window.start)
        let end = formatUTCDate(window.end)
        if start == end {
            return "\(title) — \(start) UTC"
        }
        return "\(title) — \(start) to \(end) UTC"
    } catch {
        return "\(title) — invalid range"
    }
}

public func formatUTCDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

public func formatSourceStatusLabel(_ status: UsageSourceStatus) -> String {
    switch status {
    case .ready:
        return "Ready"
    case .partial:
        return "Partial source data"
    case .unavailable:
        return "Source unavailable"
    case .running:
        return "Source updating"
    case .error:
        return "Source error"
    case .unknown:
        return "Unknown source state"
    }
}

public func formatControllerStateLabel(_ state: UsageControllerState) -> String {
    switch state {
    case .needsSetup:
        return "Setup required"
    case .loading:
        return "Loading…"
    case .ready:
        return "Ready"
    case .stale:
        return "Stale — showing last successful data"
    case .failed:
        return "Refresh failed"
    case .configurationRequired:
        return UsageEngine.airOriginNotConfiguredMessage
    case .unauthorized:
        return "Sign-in required"
    }
}

public func formatModelRow(_ row: ModelUsageRow) -> String {
    "\(row.model) — \(formatEstimatedUSD(row.metrics.estimatedSpendUSD)) · \(row.metrics.requests) requests"
}

public func formatProviderRow(_ row: ProviderUsageRow) -> String {
    "\(row.provider) — \(formatEstimatedUSD(row.metrics.estimatedSpendUSD)) · \(row.metrics.requests) requests"
}
