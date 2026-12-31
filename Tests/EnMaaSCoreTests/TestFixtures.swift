import Foundation
import Testing
@testable import EnMaaSCore

func fixtureData(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(
        forResource: name,
        withExtension: "json"
    ) else {
        throw NSError(
            domain: "EnMaaSCoreTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name).json"]
        )
    }
    return try Data(contentsOf: url)
}

func decodeUsageFixture(_ name: String) throws -> PersonalUsageResponse {
    try JSONDecoder().decode(PersonalUsageResponse.self, from: fixtureData(name))
}

func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0,
    minute: Int = 0,
    second: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    components.second = second
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

func utcDayStart(_ date: Date) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.startOfDay(for: date)
}

func approximatelyEqualDates(_ first: Date, _ second: Date, tolerance: TimeInterval = 0.000001) -> Bool {
    abs(first.timeIntervalSince(second)) <= tolerance
}

func expectUsageDecodingFailure(_ fixtureName: String) {
    do {
        _ = try decodeUsageFixture(fixtureName)
        Issue.record("Expected \(fixtureName) fixture to fail decoding")
    } catch {
        // Expected.
    }
}
