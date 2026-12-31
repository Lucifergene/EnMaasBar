import Foundation

public enum UsageWindowError: Error, Equatable, Sendable {
    case invalidRange
    case rangeInFuture
}

public struct UsageWindow: Equatable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date, now: Date) throws {
        let calendar = Self.utcCalendar
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        let currentDay = calendar.startOfDay(for: now)

        guard startDay <= endDay else {
            throw UsageWindowError.invalidRange
        }
        guard endDay <= currentDay else {
            throw UsageWindowError.rangeInFuture
        }

        self.start = startDay
        self.end = endDay
    }

    private init(uncheckedStart: Date, uncheckedEnd: Date) {
        start = uncheckedStart
        end = uncheckedEnd
    }

    public var inclusiveDayCount: Int {
        let components = Self.utcCalendar.dateComponents([.day], from: start, to: end)
        return (components.day ?? -1) + 1
    }

    public func split(maxInclusiveDays: Int = 730) -> [UsageWindow] {
        precondition(maxInclusiveDays > 0, "maxInclusiveDays must be positive")
        let dayCount = inclusiveDayCount
        guard dayCount > maxInclusiveDays else {
            return [self]
        }

        var windows: [UsageWindow] = []
        var windowStart = start
        while windowStart <= end {
            let maximumEnd = Self.utcCalendar.date(
                byAdding: .day,
                value: maxInclusiveDays - 1,
                to: windowStart
            )!
            let windowEnd = min(maximumEnd, end)
            windows.append(UsageWindow(uncheckedStart: windowStart, uncheckedEnd: windowEnd))
            windowStart = Self.utcCalendar.date(byAdding: .day, value: 1, to: windowEnd)!
        }

        return windows
    }

    static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }
}

public enum UsageSelection: Equatable, Sendable {
    case today
    case thisMonth
    case last7Days
    case last30Days
    case last90Days
    case last12Months
    case maxWindow
    case custom(UsageWindow)

    public func window(now: Date) throws -> UsageWindow {
        let calendar = UsageWindow.utcCalendar
        let currentDay = calendar.startOfDay(for: now)

        switch self {
        case .today:
            return try UsageWindow(start: currentDay, end: currentDay, now: now)
        case .thisMonth:
            var components = calendar.dateComponents([.year, .month], from: currentDay)
            components.day = 1
            let monthStart = calendar.date(from: components)!
            return try UsageWindow(start: monthStart, end: currentDay, now: now)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -6, to: currentDay)!
            return try UsageWindow(start: start, end: currentDay, now: now)
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -29, to: currentDay)!
            return try UsageWindow(start: start, end: currentDay, now: now)
        case .last90Days:
            let start = calendar.date(byAdding: .day, value: -89, to: currentDay)!
            return try UsageWindow(start: start, end: currentDay, now: now)
        case .last12Months:
            let start = calendar.date(byAdding: .month, value: -12, to: currentDay)!
            return try UsageWindow(start: start, end: currentDay, now: now)
        case .maxWindow:
            let start = calendar.date(byAdding: .day, value: -729, to: currentDay)!
            return try UsageWindow(start: start, end: currentDay, now: now)
        case .custom(let window):
            return try UsageWindow(start: window.start, end: window.end, now: now)
        }
    }
}
