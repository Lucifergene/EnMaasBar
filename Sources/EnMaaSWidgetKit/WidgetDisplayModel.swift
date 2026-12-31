import EnMaaSCore
import Foundation

public enum WidgetKind: String, CaseIterable, Identifiable, Sendable {
    case myOverview = "my-overview"
    case modelMix = "model-mix"
    case dailyTrend = "daily-trend"
    case personalDashboard = "personal-dashboard"

    public var id: String { rawValue }

    public var deepLinkURL: URL {
        URL(string: "enmaas://widget/\(rawValue)")!
    }
}

public enum WidgetDisplayState: Equatable, Sendable {
    case setup
    case noData
    case stale
    case ready
}

public struct DailyTrendSummary: Equatable, Sendable {
    public let points: [WidgetSnapshot.DailyPoint]
    public let total: Decimal
    public let totalText: String
    public let peakDayText: String
    public let peakValue: Decimal
    public let peakValueText: String
    public let partialDayCount: Int

    public var hasPartialDays: Bool {
        partialDayCount > 0
    }
}

public struct WidgetDisplayModel: Equatable, Sendable {
    public let kind: WidgetKind
    public let state: WidgetDisplayState
    public let isPartial: Bool
    public let periodText: String
    public let dataThroughText: String
    public let lastUpdatedText: String
    public let spendText: String
    public let requestText: String
    public let tokenText: String
    public let dailyTrend: DailyTrendSummary
    public let slices: [WidgetSlice]
    public let metricTitle: String
    public let stateLabel: String
    public let accessibilitySummary: String
    public let deepLinkURL: URL

    public init(snapshot: WidgetSnapshot?, kind: WidgetKind) {
        self.kind = kind
        self.deepLinkURL = kind.deepLinkURL

        guard let snapshot else {
            state = .setup
            isPartial = false
            periodText = "Not available"
            dataThroughText = "Not available"
            lastUpdatedText = "Not available"
            spendText = "Not available"
            requestText = "Not available"
            tokenText = "Not available"
            dailyTrend = DailyTrendSummary(
                points: [],
                total: .zero,
                totalText: "Not available",
                peakDayText: "Not available",
                peakValue: .zero,
                peakValueText: "Not available",
                partialDayCount: 0
            )
            slices = []
            metricTitle = ""
            stateLabel = "Set up EnMaaS"
            accessibilitySummary = "Set up EnMaaS to see personal usage."
            return
        }

        if snapshot.state == .stale {
            state = .stale
        } else if snapshot.isEmpty {
            state = .noData
        } else {
            state = .ready
        }

        periodText = Self.formatPeriod(snapshot.period)
        dataThroughText = Self.formatDataThrough(snapshot.dataThrough)
        lastUpdatedText = Self.formatTime(snapshot.refreshedAt)
        spendText = Self.formatSpend(snapshot.metrics.spendUSD)
        requestText = Self.formatCount(snapshot.metrics.requests)
        tokenText = Self.formatCount(snapshot.metrics.totalTokens)

        let recentPoints = Array(snapshot.dailySeries.suffix(7))
        let total = recentPoints.map(\.spendUSD).reduce(Decimal.zero, +)
        let peakPoint = recentPoints.max { $0.spendUSD < $1.spendUSD }
        let partialDayCount = recentPoints.filter(\.isPartial).count
        dailyTrend = DailyTrendSummary(
            points: recentPoints,
            total: total,
            totalText: recentPoints.isEmpty ? "Not available" : Self.formatSpend(total),
            peakDayText: peakPoint.map { Self.formatDay($0.day) } ?? "Not available",
            peakValue: peakPoint?.spendUSD ?? .zero,
            peakValueText: peakPoint.map { Self.formatSpend($0.spendUSD) } ?? "Not available",
            partialDayCount: partialDayCount
        )

        isPartial = snapshot.state == .partial

        let usesModelMix = kind == .modelMix || kind == .personalDashboard
        if usesModelMix {
            let sources = snapshot.modelShares.map { share in
                WidgetSliceSource(name: share.name, value: share.spendUSD)
            }
            slices = makeWidgetSlices(from: sources, otherLabel: "Other")
            metricTitle = "Share of estimated spend"
        } else {
            slices = []
            metricTitle = ""
        }

        stateLabel = Self.stateLabel(for: state, isPartial: isPartial)
        accessibilitySummary = Self.accessibilitySummary(
            state: state,
            stateLabel: stateLabel,
            spendText: spendText,
            requestText: requestText,
            tokenText: tokenText,
            periodText: periodText,
            dataThroughText: dataThroughText,
            lastUpdatedText: lastUpdatedText,
            partialDayCount: partialDayCount
        )
    }

    private static func stateLabel(
        for state: WidgetDisplayState,
        isPartial: Bool
    ) -> String {
        switch state {
        case .setup:
            return "Set up EnMaaS"
        case .noData:
            return "No data yet"
        case .stale:
            return "Stale data"
        case .ready:
            return isPartial ? "Partial data" : "Ready"
        }
    }

    private static func accessibilitySummary(
        state: WidgetDisplayState,
        stateLabel: String,
        spendText: String,
        requestText: String,
        tokenText: String,
        periodText: String,
        dataThroughText: String,
        lastUpdatedText: String,
        partialDayCount: Int
    ) -> String {
        switch state {
        case .setup:
            return "Set up EnMaaS to see personal usage."
        case .noData:
            return "No data yet. EnMaaS will update when usage is available."
        case .stale, .ready:
            var summary = "\(stateLabel). Spend \(spendText). Requests \(requestText). Tokens \(tokenText)."
            summary += " Period \(periodText). Data through \(dataThroughText). Last update \(lastUpdatedText)."
            if partialDayCount > 0 {
                summary += " \(partialDayCount) partial day."
                if partialDayCount > 1 {
                    summary += " Partial days are not complete."
                }
            }
            return summary
        }
    }

    private static func formatSpend(_ value: Decimal) -> String {
        "$" + formatUSDDisplayValue(value)
    }

    private static func formatCount(_ value: Int64) -> String {
        if value >= 1_000_000_000 {
            return String(format: "%.1fB", Double(value) / 1_000_000_000)
        }
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: "%.1fK", Double(value) / 1_000)
        }
        return String(value)
    }

    private static func formatPeriod(_ period: WidgetSnapshot.Period) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let startComponents = calendar.dateComponents([.year, .month], from: period.start)
        let endComponents = calendar.dateComponents([.year, .month], from: period.end)

        let monthFormatter = DateFormatter()
        monthFormatter.locale = Locale(identifier: "en_US_POSIX")
        monthFormatter.timeZone = TimeZone(identifier: "UTC")
        monthFormatter.dateFormat = "MMM"

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(identifier: "UTC")
        dayFormatter.dateFormat = "d"

        let startMonth = monthFormatter.string(from: period.start)
        let startDay = dayFormatter.string(from: period.start)
        let endMonth = monthFormatter.string(from: period.end)
        let endDay = dayFormatter.string(from: period.end)

        if startComponents.year == endComponents.year,
           startComponents.month == endComponents.month {
            return startDay == endDay
                ? "\(startMonth) \(startDay)"
                : "\(startMonth) \(startDay)–\(endDay)"
        }

        return "\(startMonth) \(startDay)–\(endMonth) \(endDay)"
    }

    private static func formatDataThrough(_ value: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "MMM d"

        guard let date = parser.date(from: value) else {
            return "Unavailable"
        }
        return formatter.string(from: date)
    }

    private static func formatDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
