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

public struct DailyTrendDay: Equatable, Identifiable, Sendable {
    public let day: Date
    public let label: String
    public let point: WidgetSnapshot.DailyPoint?

    public var id: Date { day }
}

public struct DailyTrendSummary: Equatable, Sendable {
    public let days: [DailyTrendDay]
    public let periodText: String
    public let total: Decimal
    public let totalText: String
    public let peakDayText: String
    public let peakValue: Decimal
    public let peakValueText: String
    public let peakIsPartial: Bool

    public var points: [WidgetSnapshot.DailyPoint] { days.compactMap(\.point) }
    public var partialDayCount: Int { points.filter(\.isPartial).count }

    public var hasPartialDays: Bool {
        partialDayCount > 0
    }
}

public struct WidgetDisplayModel: Equatable, Sendable {
    public let kind: WidgetKind
    public let state: WidgetDisplayState
    public let isPartial: Bool
    public let hasUsage: Bool
    public let periodText: String
    public let dataThroughText: String
    public let lastUpdatedText: String
    public let spendText: String
    public let requestText: String
    public let tokenText: String
    public let dailyTrend: DailyTrendSummary
    public let slices: [WidgetSlice]
    public let modelSpendText: String
    public let metricTitle: String
    public let stateLabel: String
    public let accessibilitySummary: String
    public let deepLinkURL: URL

    public init(
        snapshot: WidgetSnapshot?, kind: WidgetKind, timeZone: TimeZone = .current, displayDate: Date? = nil
    ) {
        self.kind = kind
        self.deepLinkURL = kind.deepLinkURL

        guard let snapshot else {
            state = .setup
            isPartial = false
            hasUsage = false
            periodText = "Not available"
            dataThroughText = "Not available"
            lastUpdatedText = "Not available"
            spendText = "Not available"
            requestText = "Not available"
            tokenText = "Not available"
            dailyTrend = DailyTrendSummary(
                days: [],
                periodText: "",
                total: .zero,
                totalText: "Not available",
                peakDayText: "Not available",
                peakValue: .zero,
                peakValueText: "Not available",
                peakIsPartial: false
            )
            slices = []
            modelSpendText = "Not available"
            metricTitle = ""
            stateLabel = "Set up EnMaaS"
            accessibilitySummary = "Set up EnMaaS to see personal usage."
            return
        }

        if snapshot.state == .stale || displayDate.map({ $0 >= WidgetSnapshotPresentation.staleDate(for: snapshot) }) == true {
            state = .stale
        } else if snapshot.isEmpty {
            state = .noData
        } else {
            state = .ready
        }

        hasUsage = !snapshot.isEmpty
        periodText = Self.formatPeriod(start: snapshot.period.start, end: snapshot.period.end)
        dataThroughText = Self.formatDataThrough(snapshot.dataThrough)
        lastUpdatedText = Self.formatUpdate(snapshot.refreshedAt, timeZone: timeZone)
        spendText = snapshot.costAvailable
            ? Self.formatSpend(snapshot.metrics.spendUSD)
            : "Not available"
        requestText = Self.formatCount(snapshot.metrics.requests)
        tokenText = Self.formatCount(snapshot.metrics.totalTokens)

        dailyTrend = Self.makeDailyTrend(snapshot)

        isPartial = snapshot.state == .partial
            || (snapshot.state == .stale && snapshot.dailySeries.contains(where: \.isPartial))

        let usesModelMix = kind == .modelMix || kind == .personalDashboard
        if usesModelMix {
            let sources = snapshot.costAvailable
                ? snapshot.modelShares.compactMap { share -> WidgetSliceSource? in
                    guard share.costAvailable else { return nil }
                    return WidgetSliceSource(name: share.name, value: share.spendUSD)
                }
                : []
            slices = makeWidgetSlices(from: sources, otherLabel: "Other")
            modelSpendText = slices.isEmpty
                ? "Not available"
                : Self.formatSpend(slices.map(\.value).reduce(.zero, +))
            metricTitle = "Share of estimated spend"
        } else {
            slices = []
            modelSpendText = "Not available"
            metricTitle = ""
        }

        stateLabel = Self.stateLabel(for: state, isPartial: isPartial)
        var summary = "\(stateLabel)."
        if state == .stale, isPartial {
            summary += " Partial data."
        }
        if state == .noData || !hasUsage {
            summary += " EnMaaS will update when usage is available. Last update \(lastUpdatedText)."
        } else {
            if kind != .dailyTrend {
                if snapshot.costAvailable {
                    summary += " Estimated spend $\(formatUSDDisplayValue(snapshot.metrics.spendUSD)). Period \(periodText)."
                } else {
                    summary += " Estimated spend unavailable. Period \(periodText)."
                }
            }
            if kind == .myOverview || kind == .personalDashboard {
                summary += " Requests \(requestText). Tokens \(tokenText)."
            }
            if usesModelMix {
                summary += slices.isEmpty ? " No model spend." : " Model spend \(modelSpendText). Model shares."
                for slice in slices {
                    summary += " \(slice.label), \(Self.shareText(slice.share))"
                    summary += slice.detail.map { ", \($0)." } ?? "."
                }
            }
            if kind != .modelMix, !dailyTrend.points.isEmpty {
                summary += " Daily estimated spend \(dailyTrend.totalText), \(dailyTrend.periodText)."
                let peakLabel = dailyTrend.peakIsPartial ? "Peak so far" : "Peak day"
                summary += " \(peakLabel) \(dailyTrend.peakDayText), \(dailyTrend.peakValueText)."
                if dailyTrend.hasPartialDays {
                    let partial = dailyTrend.days.filter { $0.point?.isPartial == true }
                    let partialLabel = partial.count == 1 ? "partial day" : "partial days"
                    summary += " \(partial.count) \(partialLabel): \(partial.map(\.label).joined(separator: ", "))."
                }
            }
            summary += " Data through \(dataThroughText). Last update \(lastUpdatedText)."
        }
        accessibilitySummary = summary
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

    private static func makeDailyTrend(_ snapshot: WidgetSnapshot) -> DailyTrendSummary {
        let calendar = utcCalendar
        let end = calendar.startOfDay(for: snapshot.period.end)
        let start = max(
            calendar.startOfDay(for: snapshot.period.start),
            calendar.date(byAdding: .day, value: -6, to: end) ?? end
        )
        let byDay = Dictionary(
            snapshot.dailySeries.map { (calendar.startOfDay(for: $0.day), $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let includeDailySpend = snapshot.costAvailable
        let days = (0..<7).compactMap { offset -> DailyTrendDay? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start), day <= end else {
                return nil
            }
            return DailyTrendDay(day: day, label: formatDay(day), point: includeDailySpend ? byDay[day] : nil)
        }
        let points = days.compactMap(\.point)
        let total = points.map(\.spendUSD).reduce(.zero, +)
        let peak = points.max { $0.spendUSD < $1.spendUSD }
        return DailyTrendSummary(
            days: days,
            periodText: formatPeriod(start: start, end: end),
            total: total,
            totalText: points.isEmpty ? "Not available" : formatSpend(total),
            peakDayText: peak.map { formatDay($0.day) } ?? "Not available",
            peakValue: peak?.spendUSD ?? .zero,
            peakValueText: peak.map { formatSpend($0.spendUSD) } ?? "Not available",
            peakIsPartial: peak?.isPartial == true
        )
    }

    public static func shareText(_ share: Decimal) -> String {
        if share > .zero, share < Decimal(1) / 100 {
            return "<1%"
        }
        if share < 1, share > Decimal(99) / 100 {
            return ">99%"
        }
        let percent = NSDecimalNumber(decimal: share * 100).doubleValue
        return String(format: "%.0f%%", percent)
    }

    private static func formatSpend(_ value: Decimal) -> String {
        let amount = NSDecimalNumber(decimal: value).doubleValue
        return "$" + (abs(amount) >= 100_000 ? compactNumber(amount) : formatUSDDisplayValue(value))
    }

    private static func formatCount(_ value: Int64) -> String {
        value.magnitude >= 1_000 ? compactNumber(Double(value)) : String(value)
    }

    private static func compactNumber(_ value: Double) -> String {
        let units: [(Double, String)] = [
            (1e18, "E"), (1e15, "P"), (1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K"),
        ]
        if abs(value) >= 1e21 {
            return String(format: "%.1e", value)
        }
        let (scale, suffix) = units.first { abs(value) >= $0.0 } ?? (1, "")
        return String(format: "%.1f", value / scale) + suffix
    }

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func formatPeriod(start: Date, end: Date) -> String {
        let calendar = utcCalendar
        let startComponents = calendar.dateComponents([.year, .month], from: start)
        let endComponents = calendar.dateComponents([.year, .month], from: end)

        let monthFormatter = DateFormatter()
        monthFormatter.locale = Locale(identifier: "en_US_POSIX")
        monthFormatter.timeZone = TimeZone(identifier: "UTC")
        monthFormatter.dateFormat = "MMM"

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(identifier: "UTC")
        dayFormatter.dateFormat = "d"

        let startMonth = monthFormatter.string(from: start)
        let startDay = dayFormatter.string(from: start)
        let endMonth = monthFormatter.string(from: end)
        let endDay = dayFormatter.string(from: end)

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

    private static func formatUpdate(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, HH:mm"
        return formatter.string(from: date)
    }
}

public enum WidgetSnapshotPresentation {
    public static let refreshInterval: TimeInterval = 15 * 60

    public static func snapshot(isPreview: Bool, load: () -> WidgetSnapshot?) -> WidgetSnapshot? {
        isPreview ? nil : load()
    }

    public static func staleDate(for snapshot: WidgetSnapshot) -> Date {
        snapshot.refreshedAt.addingTimeInterval(refreshInterval)
    }
}
