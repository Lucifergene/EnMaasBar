import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0,
    minute: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func makeMetrics(spend: String) -> UsageMetrics {
    UsageMetrics(
        requests: 8_400,
        inputTokens: 500_000_000,
        outputTokens: 700_000_000,
        totalTokens: 1_200_000_000,
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        reasoningTokens: 0,
        estimatedSpendUSD: Decimal(string: spend)!
    )
}

private func makeSource(refreshedAt: Date) -> UsageSourceMetadata {
    UsageSourceMetadata(
        status: .ready,
        coverageStart: utcDate(2026, 12, 1),
        completeThrough: "2026-12-30",
        partialDayAsOf: nil,
        lastSuccessfulSync: refreshedAt,
        reportingMode: "informational",
        costBasis: "estimate",
        includedInOverallTotals: false
    )
}

private func makeSnapshot(refreshedAt: Date) throws -> UsageSnapshot {
    let metrics = makeMetrics(spend: "128.40")
    let source = makeSource(refreshedAt: refreshedAt)
    return UsageSnapshot(
        identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        window: try UsageSelection.thisMonth.window(now: refreshedAt),
        report: PersonalUsageResponse(metrics: metrics, source: source),
        metrics: metrics,
        modelRows: [],
        providerRows: [],
        dailyRows: [],
        source: source,
        refreshedAt: refreshedAt
    )
}

private func makePlatform() -> PlatformActivitySnapshot {
    PlatformActivitySnapshot(
        platform: .openai,
        period: PlatformPeriod(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ),
        spendUSD: Decimal(string: "15.70"),
        requests: 100,
        totalTokens: 1_000,
        daysWithUsage: 1,
        primaryModel: nil,
        coverage: nil,
        costBasis: .reportedUsageCharges,
        state: .ready
    )
}

private func makeFreshness() -> DataFreshness {
    DataFreshness(
        checkedAt: utcDate(2026, 12, 31, hour: 10, minute: 8),
        sources: [
            FreshnessSource(
                name: "Cursor",
                status: "ready",
                lastSuccessAt: utcDate(2026, 12, 31, hour: 9)
            ),
            FreshnessSource(
                name: "Anthropic",
                status: "partial",
                lastSuccessAt: nil
            ),
        ]
    )
}

private func makeKPIs() -> InsightKPIs {
    InsightKPIs(
        activeUsers: 3,
        anthropicSpend: Decimal(string: "1.10"),
        anthropicTokens: 11,
        costCenters: 2,
        cursorSpend: Decimal(string: "2.20"),
        cyberSources: [],
        cyberSpend: Decimal(string: "3.30"),
        cyberSpendBasis: "reported_usage_charges",
        cyberTokens: 33,
        daysOfData: 29,
        enterpriseSpend: Decimal(string: "4.40"),
        enterpriseTokens: 44,
        includedPlatforms: ["cursor", "openai", "anthropic"],
        mythosSpend: Decimal(string: "5.50"),
        mythosTokens: 55,
        openAISpend: Decimal(string: "6.60"),
        totalSpend: Decimal(string: "23.10"),
        totalTokens: 143,
        vertexSpend: Decimal(string: "7.70")
    )
}

private func makeMonthOverMonth() -> MonthOverMonth {
    MonthOverMonth(
        thisMonth: "2026-12",
        lastMonth: "2026-11",
        thisSpendUSD: Decimal(string: "144.10"),
        lastSpendUSD: Decimal(string: "128.40"),
        deltaUSD: Decimal(string: "15.70")
    )
}

private func makeWindowModel(
    monthOverMonth: MonthOverMonth? = makeMonthOverMonth(),
    kpis: InsightKPIs? = makeKPIs(),
    freshness: DataFreshness? = makeFreshness()
) throws -> DashboardWindowModel {
    let refreshedAt = utcDate(2026, 12, 31, hour: 10, minute: 8)
    let snapshot = try makeSnapshot(refreshedAt: refreshedAt)
    let overview = PersonalOverview(
        enmaasMTD: snapshot,
        platforms: [makePlatform()],
        trend: [],
        monthOverMonth: monthOverMonth,
        kpis: kpis,
        freshness: freshness,
        budget: nil,
        catalog: [],
        refreshedAt: refreshedAt
    )

    return DashboardWindowModel(
        snapshot: snapshot,
        overview: overview,
        selection: .thisMonth,
        state: .ready,
        isSynthetic: false
    )
}

struct FreshnessSectionTests {
    @Test func testFreshnessDisclosureListsEachSourceWithStatus() throws {
        let model = try makeWindowModel()

        #expect(model.freshness.disclosureTitle == "Freshness and KPIs")
        #expect(model.freshness.checkedAtText == "Checked 2026-12-31 10:08 UTC")
        #expect(model.freshness.sourceRows.map(\.name) == ["Cursor", "Anthropic"])
        #expect(model.freshness.sourceRows.map(\.status) == ["Ready", "Partial"])
        #expect(model.freshness.sourceRows.map(\.lastSuccessText) == [
            "Last success 2026-12-31 09:00 UTC",
            "Last success unavailable",
        ])
    }

    @Test func testKPIsRenderWithFreshness() throws {
        let model = try makeWindowModel()
        let rows = model.freshness.kpiRows

        #expect(rows.map(\.title) == [
            "TOTAL SPEND · NOT BILLED",
            "TOTAL TOKENS",
            "ACTIVE USERS",
            "COST CENTERS",
        ])
        #expect(rows.map(\.value) == ["$23", "143 tok", "3", "2"])
        #expect(rows.map(\.context) == [
            "29 days of data · checked 2026-12-31 10:08 UTC",
            "29 days of data · checked 2026-12-31 10:08 UTC",
            "29 days of data · checked 2026-12-31 10:08 UTC",
            "29 days of data · checked 2026-12-31 10:08 UTC",
        ])
    }

    @Test func testMoMDeltaShownNearAllPlatformsTotal() throws {
        let model = try makeWindowModel()
        let unavailableModel = try makeWindowModel(monthOverMonth: nil)

        #expect(model.allPlatformTotalText == "$144")
        #expect(model.monthOverMonthDelta.text == "↑ $16 vs 2026-11")
        #expect(model.monthOverMonthDelta.direction == .up)
        #expect(
            model.allPlatformAccessibilityText
                == "All-platform total $144, month-over-month up $16 vs 2026-11"
        )
        #expect(unavailableModel.monthOverMonthDelta.text == "MoM unavailable")
        #expect(unavailableModel.monthOverMonthDelta.direction == .unavailable)
        #expect(
            unavailableModel.allPlatformAccessibilityText
                == "All-platform total $144, month-over-month unavailable"
        )
    }
}
