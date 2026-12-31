import Foundation
import Testing
@testable import EnMaaSCore

struct UsageReportTests {
    @Test func readyFixtureDecodesExactMetricsAndMetadata() throws {
        let decoded = try decodeUsageFixture("ready")

        #expect(decoded.metrics.requests == 9_007_199_254_740_993)
        #expect(decoded.metrics.inputTokens == 8_007_199_254_740_991)
        #expect(decoded.metrics.outputTokens == 7_007_199_254_740_992)
        #expect(decoded.metrics.totalTokens == 6_007_199_254_740_993)
        #expect(decoded.metrics.cacheReadTokens == 5_007_199_254_740_994)
        #expect(decoded.metrics.cacheWriteTokens == 4_007_199_254_740_995)
        #expect(decoded.metrics.reasoningTokens == 3_007_199_254_740_996)
        #expect(decoded.metrics.estimatedSpendUSD == Decimal(string: "0.123456789012")!)
        #expect(decoded.canPublishNumbers)
        #expect(decoded.canDisplayEstimatedUSD)

        #expect(decoded.source.status == .ready)
        let expectedCoverageStart = utcDate(2026, 1, 1, hour: 0, minute: 0, second: 0)
            .addingTimeInterval(0.123)
        #expect(approximatelyEqualDates(decoded.source.coverageStart!, expectedCoverageStart))
        #expect(decoded.source.completeThrough == "2026-12-30")
        #expect(
            approximatelyEqualDates(
                decoded.source.partialDayAsOf!,
                utcDate(2026, 12, 30, hour: 7, minute: 4, second: 56).addingTimeInterval(0.789)
            )
        )
        #expect(
            decoded.source.lastSuccessfulSync
                == utcDate(2026, 12, 31, hour: 0, minute: 0, second: 0)
        )
    }

    @Test func partialFixtureCanPublishNumbersWithPartialSourceStatus() throws {
        let partial = try decodeUsageFixture("partial")

        #expect(partial.canPublishNumbers)
        #expect(partial.canDisplayEstimatedUSD)
        #expect(partial.source.status == .partial)
        #expect(partial.source.includedInOverallTotals == false)
    }

    @Test func unavailableStatusIsNotPublishableEvenWithZeroMetrics() throws {
        let unavailable = try decodeUsageFixture("unavailable")

        #expect(!unavailable.canPublishNumbers)
        #expect(!unavailable.canDisplayEstimatedUSD)
        #expect(unavailable.source.status == .unavailable)
        #expect(unavailable.source.coverageStart == nil)
        #expect(unavailable.source.completeThrough == nil)
        #expect(unavailable.source.partialDayAsOf == nil)
        #expect(unavailable.source.lastSuccessfulSync == nil)
    }

    @Test func missingRequiredCountIsRejected() {
        expectUsageDecodingFailure("missing-required-count")
    }

    @Test func negativeCountsAreRejected() {
        expectUsageDecodingFailure("negative-count")
    }

    @Test func nullRequiredMetricsAreRejected() {
        expectUsageDecodingFailure("null-required-count")
    }

    @Test func unexpectedCostMetadataHidesEstimatedUSD() throws {
        let unexpectedCost = try decodeUsageFixture("unexpected-cost")

        #expect(unexpectedCost.canPublishNumbers)
        #expect(!unexpectedCost.canDisplayEstimatedUSD)
    }

    @Test func nullableMetadataAndOffsetTimestampsDecodeRobustly() throws {
        let decoded = try decodeUsageFixture("nullable-metadata")

        #expect(decoded.canPublishNumbers)
        #expect(decoded.source.coverageStart == nil)
        #expect(decoded.source.partialDayAsOf == nil)
        #expect(
            approximatelyEqualDates(
                decoded.source.lastSuccessfulSync!,
                utcDate(2026, 12, 31, hour: 1, minute: 2, second: 3).addingTimeInterval(0.456)
            )
        )
    }

    @Test func modelUsageRowDecodesAllFields() throws {
        let rows = try JSONDecoder().decode([ModelUsageRow].self, from: fixtureData("model-rows"))

        #expect(rows.count == 2)
        #expect(rows[0].model == "synthetic-model")
        #expect(rows[0].provider == "synthetic-provider")
        #expect(rows[0].activeUsers == 3)
        #expect(rows[0].metrics.requests == 12)
        #expect(rows[0].metrics.estimatedSpendUSD == Decimal(string: "1.25")!)
    }

    @Test func providerUsageRowDecodesAllFields() throws {
        let rows = try JSONDecoder().decode([ProviderUsageRow].self, from: fixtureData("provider-rows"))

        #expect(rows.count == 2)
        #expect(rows[0].provider == "synthetic-provider")
        #expect(rows[0].activeUsers == 4)
        #expect(rows[0].metrics.requests == 34)
    }

    @Test func dailyUsageRowDecodesAllFields() throws {
        let rows = try JSONDecoder().decode([DailyUsageRow].self, from: fixtureData("daily-rows"))

        #expect(rows.count == 2)
        #expect(rows[0].day == "2026-12-30")
        #expect(rows[0].partial)
        #expect(rows[0].metrics.totalTokens == 99)
    }
}
