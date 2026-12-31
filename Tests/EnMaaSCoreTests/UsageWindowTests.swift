import Foundation
import Testing
@testable import EnMaaSCore

struct UsageWindowTests {
    @Test func windowOf731DaysSplitsIntoAdjacent730AndOneDayWindows() throws {
        let start = utcDate(2024, 1, 1)
        let end = utcDate(2025, 12, 31)
        let now = utcDate(2026, 12, 31)
        let window731 = try UsageWindow(start: start, end: end, now: now)
        let split = window731.split()

        #expect(window731.inclusiveDayCount == 731)
        #expect(split.map(\.inclusiveDayCount) == [730, 1])
        #expect(split[0].start == start)
        #expect(split[0].end == utcDate(2025, 12, 30))
        #expect(split[1].start == utcDate(2025, 12, 31))
        #expect(split[1].end == end)
    }

    @Test func leapDayFebruaryIsInclusive() throws {
        let start = utcDate(2024, 2, 1)
        let end = utcDate(2024, 2, 29)
        let window = try UsageWindow(start: start, end: end, now: utcDate(2024, 3, 1))

        #expect(window.inclusiveDayCount == 29)
        #expect(window.split(maxInclusiveDays: 10).map(\.inclusiveDayCount) == [10, 10, 9])
    }

    @Test func sameDayWindowRemainsSingleDay() throws {
        let day = utcDate(2026, 12, 31, hour: 9, minute: 30)
        let window = try UsageWindow(start: day, end: utcDate(2026, 12, 31, hour: 18), now: day)

        #expect(window.inclusiveDayCount == 1)
        #expect(window.split() == [window])
    }

    @Test func invertedWindowIsInvalid() {
        do {
            _ = try UsageWindow(
                start: utcDate(2026, 12, 31),
                end: utcDate(2026, 12, 30),
                now: utcDate(2026, 12, 31)
            )
            Issue.record("Expected an inverted window to be rejected")
        } catch {
            // Expected.
        }
    }

    @Test func futureWindowIsInvalid() {
        do {
            _ = try UsageWindow(
                start: utcDate(2026, 12, 31),
                end: utcDate(2027, 1, 1),
                now: utcDate(2026, 12, 31)
            )
            Issue.record("Expected a future window to be rejected")
        } catch {
            // Expected.
        }
    }

    @Test func localZoneTimestampsNormalizeToUTCDayBoundaries() throws {
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let localInstant = localCalendar.date(
            from: DateComponents(timeZone: TimeZone(identifier: "Asia/Kolkata")!, year: 2026, month: 1, day: 1, hour: 0, minute: 30)
        )!
        let window = try UsageWindow(
            start: localInstant,
            end: localInstant.addingTimeInterval(90),
            now: utcDate(2026, 1, 2)
        )

        #expect(window.start == utcDate(2025, 12, 31))
        #expect(window.end == utcDate(2025, 12, 31))
        #expect(window.inclusiveDayCount == 1)
    }

    @Test func usageSelectionsProduceExpectedUTCWindows() throws {
        let now = utcDate(2026, 12, 31, hour: 15, minute: 45)
        let today = try UsageSelection.today.window(now: now)
        let thisMonth = try UsageSelection.thisMonth.window(now: now)
        let last7 = try UsageSelection.last7Days.window(now: now)
        let last30 = try UsageSelection.last30Days.window(now: now)
        let last90 = try UsageSelection.last90Days.window(now: now)
        let last12 = try UsageSelection.last12Months.window(now: now)
        let maxWindow = try UsageSelection.maxWindow.window(now: now)

        let expectedToday = try UsageWindow(start: now, end: now, now: now)
        #expect(today == expectedToday)
        let expectedMonth = try UsageWindow(start: utcDate(2026, 12, 1), end: now, now: now)
        let expected7Days = try UsageWindow(start: utcDate(2026, 12, 25), end: now, now: now)
        let expected30Days = try UsageWindow(start: utcDate(2026, 12, 2), end: now, now: now)
        let expected90Days = try UsageWindow(start: utcDate(2026, 10, 3), end: now, now: now)
        let expected12Months = try UsageWindow(start: utcDate(2025, 12, 31), end: now, now: now)
        let expectedMaxWindow = try UsageWindow(start: utcDate(2025, 1, 1), end: now, now: now)
        #expect(thisMonth == expectedMonth)
        #expect(last7 == expected7Days)
        #expect(last30 == expected30Days)
        #expect(last90 == expected90Days)
        #expect(last12 == expected12Months)
        #expect(maxWindow == expectedMaxWindow)

        let custom = try UsageWindow(start: utcDate(2026, 12, 2), end: utcDate(2026, 12, 3), now: now)
        let returnedCustom = try UsageSelection.custom(custom).window(now: now)
        #expect(returnedCustom == custom)
    }
}
