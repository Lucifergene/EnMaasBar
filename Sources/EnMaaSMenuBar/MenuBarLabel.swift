import EnMaaSCore
import Foundation

public enum MenuBarLabelState: Equatable, Sendable {
    case fresh(String)
    case stale(String)
    case unavailable
    case error
    case configurationRequired

    public var compactText: String {
        switch self {
        case .fresh(let text):
            text
        case .stale(let text):
            text
        case .unavailable:
            "Unavailable"
        case .error:
            "Error"
        case .configurationRequired:
            "Set AIR origin"
        }
    }

    public var symbolName: String {
        switch self {
        case .fresh:
            "checkmark.circle"
        case .stale:
            "clock.badge.exclamationmark"
        case .unavailable:
            "exclamationmark.triangle"
        case .error:
            "xmark.octagon"
        case .configurationRequired:
            "gear.badge.questionmark"
        }
    }
}

public func menuBarLabel(
    overview: PersonalOverview?,
    state: EngineState,
    metric: MenuMetric = .enmaasMTDSpend
) -> MenuBarLabelState {
    let text = overview.map { formattedMetric(for: metric, in: $0) } ?? "—"
    switch state {
    case .ready:
        return .fresh(text)
    case .stale:
        return .stale("⚠︎ \(text)")
    case .needsSetup, .loading:
        return .unavailable
    case .failed(let reason):
        return reason == UsageEngine.airOriginNotConfiguredMessage
            ? .configurationRequired
            : .error
    }
}

private func formattedMetric(
    for metric: MenuMetric,
    in overview: PersonalOverview
) -> String {
    switch metric {
    case .estimatedSpend, .thisMonthSpend, .enmaasMTDSpend:
        guard overview.enmaasMTD.report.canDisplayEstimatedUSD else {
            return "Unavailable"
        }
        return formatCompactUSD(overview.enmaasMTD.metrics.estimatedSpendUSD)
    case .allPlatformMTDSpend:
        guard let combinedSpend = overview.combinedSpendUSD else {
            return "—"
        }

        let formattedSpend = formatCompactUSD(combinedSpend)
        return overview.combinedIsPartial ? "\(formattedSpend)~" : formattedSpend
    case .compactTokens:
        return formatCompactTokenCount(overview.enmaasMTD.metrics.totalTokens)
    }
}
