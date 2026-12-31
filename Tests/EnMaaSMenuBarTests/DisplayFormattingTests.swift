import Foundation
import Testing
@testable import EnMaaSMenuBar
import EnMaaSCore

private func utcDate(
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

private func syntheticMetrics(
    requests: Int64 = 10,
    spend: String = "1.25"
) -> UsageMetrics {
    UsageMetrics(
        requests: requests,
        inputTokens: requests * 2,
        outputTokens: requests * 3,
        totalTokens: requests * 4,
        cacheReadTokens: requests * 5,
        cacheWriteTokens: requests * 6,
        reasoningTokens: requests * 7,
        estimatedSpendUSD: Decimal(string: spend)!
    )
}

private func infoPlistURL() throws -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/Info.plist")
}

struct DisplayFormattingTests {
    @Test func tokenCountsUseExactAndCompactForms() {
        #expect(formatTokenCount(0) == "0")
        #expect(formatTokenCount(999) == "999")
        #expect(formatTokenCount(1_000) == "1K")
        #expect(formatTokenCount(1_234) == "1.2K")
        #expect(formatTokenCount(1_500_000) == "1.5M")
        #expect(formatTokenCount(2_500_000_000) == "2.5B")
    }

    @Test func estimatedUSDFormattingUsesWholeDollarsAndCents() {
        #expect(formatEstimatedUSD(Decimal(string: "0.000001")!) == "≈$0.00")
        #expect(
            formatEstimatedUSD(Decimal(string: "0.123456789012")!)
                == "≈$0.12"
        )
        #expect(formatEstimatedUSD(Decimal(string: "1.25")!) == "≈$1")
    }

    @Test func compactUSDUsesWholeDollarsAndExactCentsAtTheDisplayBoundary() {
        #expect(formatCompactUSD(Decimal(string: "567.51296347")!) == "$568")
        #expect(formatCompactUSD(Decimal(string: "1.49")!) == "$1")
        #expect(formatCompactUSD(Decimal(string: "0.16")!) == "$0.16")
        #expect(formatCompactUSD(Decimal(string: "0.999")!) == "$1.00")
    }

    @Test func rangeLabelsIncludeExactUTCDates() throws {
        let now = utcDate(2026, 12, 31, hour: 12)
        let customWindow = try UsageWindow(
            start: utcDate(2026, 12, 2),
            end: utcDate(2026, 12, 3),
            now: now
        )

        #expect(formatRangeLabel(for: .today, now: now) == "Today — 2026-12-31 UTC")
        #expect(
            formatRangeLabel(for: .thisMonth, now: now)
                == "This Month — 2026-12-01 to 2026-12-31 UTC"
        )
        #expect(formatPeriodHeading(for: .thisMonth, now: now) == "Month to date")
        #expect(
            formatRangeLabel(for: .last7Days, now: now)
                == "Last 7 Days — 2026-12-25 to 2026-12-31 UTC"
        )
        #expect(
            formatRangeLabel(for: .last30Days, now: now)
                == "Last 30 Days — 2026-12-02 to 2026-12-31 UTC"
        )
        #expect(
            formatRangeLabel(for: .last90Days, now: now)
                == "Last 90 Days — 2026-10-03 to 2026-12-31 UTC"
        )
        #expect(
            formatRangeLabel(for: .last12Months, now: now)
                == "Last 12 Months — 2025-12-31 to 2026-12-31 UTC"
        )
        #expect(
            formatRangeLabel(for: .maxWindow, now: now)
                == "last 24 months (max queryable window) — 2025-01-01 to 2026-12-31 UTC"
        )
        #expect(
            formatRangeLabel(for: .custom(customWindow), now: now)
                == "Custom Date Range — 2026-12-02 to 2026-12-03 UTC"
        )
    }

    @Test func sourceAndControllerStateLabelsAreHonest() {
        #expect(formatSourceStatusLabel(.partial) == "Partial source data")
        #expect(formatSourceStatusLabel(.unavailable) == "Source unavailable")
        #expect(formatSourceStatusLabel(.unknown("synthetic")) == "Unknown source state")
        #expect(formatControllerStateLabel(.stale) == "Stale — showing last successful data")
        #expect(formatControllerStateLabel(.needsSetup) == "Setup required")
        #expect(formatControllerStateLabel(.unauthorized) == "Sign-in required")
    }

    @Test func breakdownRowsIncludeNamesAndEstimatedSpend() {
        let modelRow = ModelUsageRow(
            model: "synthetic-model",
            provider: "synthetic-provider",
            metrics: syntheticMetrics(),
            activeUsers: 3
        )
        let providerRow = ProviderUsageRow(
            provider: "synthetic-provider",
            metrics: syntheticMetrics(requests: 20, spend: "2.50"),
            activeUsers: 4
        )

        #expect(formatModelRow(modelRow) == "synthetic-model — ≈$1 · 10 requests")
        #expect(formatProviderRow(providerRow) == "synthetic-provider — ≈$3 · 20 requests")
    }

    @Test func infoPlistRequiresMenuBarOnlyBundleConfiguration() throws {
        let url = try infoPlistURL()
        let plist = try PropertyListSerialization.propertyList(
            from: try Data(contentsOf: url),
            options: [],
            format: nil
        ) as? [String: Any]

        #expect(plist?["CFBundleExecutable"] as? String == "EnMaaSMenuBar")
        #expect(plist?["CFBundleIdentifier"] as? String == "com.akundu.enmaas-menubar")
        #expect(plist?["LSUIElement"] as? Bool == true)
        #expect(plist?["LSMinimumSystemVersion"] as? String == "14.0")
    }
}
