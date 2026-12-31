import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func makeMetrics(
    requests: Int64,
    inputTokens: Int64,
    outputTokens: Int64,
    totalTokens: Int64,
    cacheReadTokens: Int64,
    cacheWriteTokens: Int64,
    reasoningTokens: Int64,
    spend: String
) -> UsageMetrics {
    UsageMetrics(
        requests: requests,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        totalTokens: totalTokens,
        cacheReadTokens: cacheReadTokens,
        cacheWriteTokens: cacheWriteTokens,
        reasoningTokens: reasoningTokens,
        estimatedSpendUSD: Decimal(string: spend)!
    )
}

private func makeSource(
    completeThrough: String,
    refreshedAt: Date,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false
) -> UsageSourceMetadata {
    UsageSourceMetadata(
        status: .ready,
        coverageStart: utcDate(2026, 12, 1),
        completeThrough: completeThrough,
        partialDayAsOf: nil,
        lastSuccessfulSync: refreshedAt,
        reportingMode: reportingMode,
        costBasis: costBasis,
        includedInOverallTotals: includedInOverallTotals
    )
}

private func makeSnapshot(
    selection: UsageSelection,
    refreshedAt: Date,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false,
    modelRows: [ModelUsageRow] = [],
    providerRows: [ProviderUsageRow] = [],
    dailyRows: [DailyUsageRow] = []
) throws -> UsageSnapshot {
    let metrics = makeMetrics(
        requests: 0,
        inputTokens: 0,
        outputTokens: 0,
        totalTokens: 0,
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        reasoningTokens: 0,
        spend: "0"
    )
    let source = makeSource(
        completeThrough: "2026-12-30",
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals
    )
    return UsageSnapshot(
        identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        window: try selection.window(now: refreshedAt),
        report: PersonalUsageResponse(metrics: metrics, source: source),
        metrics: metrics,
        modelRows: modelRows,
        providerRows: providerRows,
        dailyRows: dailyRows,
        source: source,
        refreshedAt: refreshedAt
    )
}

private func makeModelRows() -> [ModelUsageRow] {
    [
        ModelUsageRow(
            model: "Model alpha",
            provider: "synthetic-provider-a",
            metrics: makeMetrics(
                requests: 3,
                inputTokens: 2,
                outputTokens: 4,
                totalTokens: 20,
                cacheReadTokens: 7,
                cacheWriteTokens: 8,
                reasoningTokens: 9,
                spend: "4.00"
            ),
            activeUsers: 1
        ),
        ModelUsageRow(
            model: "Model beta",
            provider: "synthetic-provider-b",
            metrics: makeMetrics(
                requests: 5,
                inputTokens: 10,
                outputTokens: 11,
                totalTokens: 30,
                cacheReadTokens: 12,
                cacheWriteTokens: 13,
                reasoningTokens: 14,
                spend: "8.00"
            ),
            activeUsers: 2
        ),
        ModelUsageRow(
            model: "Model gamma",
            provider: "synthetic-provider-c",
            metrics: makeMetrics(
                requests: 10,
                inputTokens: 1,
                outputTokens: 2,
                totalTokens: 10,
                cacheReadTokens: 3,
                cacheWriteTokens: 4,
                reasoningTokens: 5,
                spend: "2.00"
            ),
            activeUsers: 3
        ),
    ]
}

private func makeDailyRows() -> [DailyUsageRow] {
    [
        DailyUsageRow(
            day: "2026-12-31",
            partial: false,
            metrics: makeMetrics(
                requests: 0,
                inputTokens: 0,
                outputTokens: 0,
                totalTokens: 0,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                spend: "0.00"
            )
        ),
        DailyUsageRow(
            day: "2026-12-29",
            partial: false,
            metrics: makeMetrics(
                requests: 1,
                inputTokens: 100,
                outputTokens: 150,
                totalTokens: 250,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                spend: "1.25"
            )
        ),
        DailyUsageRow(
            day: "2026-12-30",
            partial: true,
            metrics: makeMetrics(
                requests: 2,
                inputTokens: 150,
                outputTokens: 200,
                totalTokens: 350,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                reasoningTokens: 0,
                spend: "3.00"
            )
        ),
    ]
}

private func makeCatalog() -> [ModelCatalogEntry] {
    [
        ModelCatalogEntry(
            id: "synthetic-model-a",
            ownedBy: "synthetic-owner-a",
            providers: ["synthetic-provider-a"]
        ),
        ModelCatalogEntry(
            id: "synthetic-model-b",
            ownedBy: "synthetic-owner-b",
            providers: ["synthetic-provider-b", "synthetic-provider-c"]
        ),
    ]
}

private func makeModel(
    selection: UsageSelection,
    snapshot: UsageSnapshot?,
    catalog: [ModelCatalogEntry] = []
) -> DeepDiveModel {
    DeepDiveModel(
        snapshot: snapshot,
        selection: selection,
        catalog: catalog,
        now: utcDate(2026, 12, 31)
    )
}

struct DeepDiveSectionsTests {
    @Test func unexpectedCostBasisSuppressesMoneyRanksAndDailyDollars() throws {
        let refreshedAt = utcDate(2026, 12, 31)
        let dailyRow = DailyUsageRow(
            day: "2026-12-30",
            partial: false,
            metrics: makeMetrics(
                requests: 1,
                inputTokens: 2,
                outputTokens: 3,
                totalTokens: 4,
                cacheReadTokens: 5,
                cacheWriteTokens: 6,
                reasoningTokens: 7,
                spend: "8.90"
            )
        )
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: refreshedAt,
            costBasis: "charge",
            reportingMode: "billed",
            includedInOverallTotals: true,
            modelRows: makeModelRows(),
            providerRows: [],
            dailyRows: [dailyRow]
        )
        let model = DeepDiveModel(
            snapshot: snapshot,
            selection: .thisMonth,
            catalog: [],
            now: refreshedAt
        )
        let rows = model.modelRows(sortedBy: .model, ascending: true)
        let dollarPoints = model.dailyPoints(for: .dollars)

        #expect(rows.map(\.requestsText) == ["3", "5", "10"])
        #expect(rows.map(\.tokensText) == ["20", "30", "10"])
        #expect(rows.map(\.spendText) == ["Unavailable", "Unavailable", "Unavailable"])
        #expect(rows.map(\.shareText) == ["Unavailable", "Unavailable", "Unavailable"])
        let availableDay = try #require(dollarPoints.first { !$0.isMissing })
        #expect(availableDay.formattedValue == "Unavailable")
        #expect(availableDay.value == nil)
    }

    @Test func testDailyChartTogglesDollarsAndTokensWithPeriod() throws {
        let selection = UsageSelection.custom(
            try UsageWindow(
                start: utcDate(2026, 12, 28),
                end: utcDate(2026, 12, 31),
                now: utcDate(2026, 12, 31)
            )
        )
        let snapshot = try makeSnapshot(
            selection: selection,
            refreshedAt: utcDate(2026, 12, 31),
            dailyRows: makeDailyRows()
        )
        let model = makeModel(selection: selection, snapshot: snapshot)
        let dollarPoints = model.dailyPoints(for: .dollars)
        let tokenPoints = model.dailyPoints(for: .tokens)

        #expect(model.dailyPeriodText == "2026-12-28 to 2026-12-31 UTC")
        #expect(model.axisLabels == [
            "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31"
        ])
        #expect(model.subtitle(for: .dollars) == "EnMaaS · estimated spend per day")
        #expect(model.subtitle(for: .tokens) == "EnMaaS · tokens per day")
        #expect(dollarPoints.map(\.value) == [
            Decimal.zero,
            Decimal(string: "1.25"),
            Decimal(string: "3.00"),
            Decimal.zero,
        ])
        #expect(tokenPoints.map(\.value) == [Decimal.zero, Decimal(250), Decimal(350), Decimal.zero])
        #expect(dollarPoints.map(\.formattedValue) == ["Missing", "$1", "$3", "$0.00"])
        #expect(tokenPoints.map(\.formattedValue) == ["Missing", "250", "350", "0"])
        #expect(dollarPoints.map(\.isPartial) == [false, false, true, false])
        #expect(dollarPoints.map(\.isMissing) == [true, false, false, false])
    }

    @Test func testCustomRangeSplitsBeyond730Days() throws {
        let window = try UsageWindow(
            start: utcDate(2024, 12, 31),
            end: utcDate(2026, 12, 31),
            now: utcDate(2026, 12, 31)
        )
        let model = makeModel(
            selection: .custom(window),
            snapshot: nil
        )

        #expect(model.historyWindows.map(\.inclusiveDayCount) == [730, 1])
        #expect(model.historyWindows.first?.start == utcDate(2024, 12, 31))
        #expect(model.historyWindows.first?.end == utcDate(2026, 12, 30))
        #expect(model.historyWindows.last?.start == utcDate(2026, 12, 31))
        #expect(model.historyWindows.last?.end == utcDate(2026, 12, 31))
    }

    @Test func testBreakdownsUnavailableBeyond730IsDisclosed() throws {
        let window = try UsageWindow(
            start: utcDate(2024, 12, 31),
            end: utcDate(2026, 12, 31),
            now: utcDate(2026, 12, 31)
        )
        let model = makeModel(
            selection: .custom(window),
            snapshot: nil
        )

        #expect(!model.areBreakdownsAvailable)
        #expect(
            model.breakdownAvailabilityText
                == "Model, provider, and daily breakdowns are unavailable for ranges longer than 730 days."
        )
        #expect(model.modelRows.isEmpty)
        #expect(model.providerRows.isEmpty)
        #expect(model.dailyRows.isEmpty)
    }

    @Test func testModelDetailTableSortableWithShare() throws {
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: utcDate(2026, 12, 31),
            modelRows: makeModelRows()
        )
        let model = makeModel(selection: .thisMonth, snapshot: snapshot)
        let rows = model.modelRows

        #expect(rows.map(\.model) == ["Model beta", "Model alpha", "Model gamma"])
        #expect(rows.map(\.shareText) == ["57.1%", "28.6%", "14.3%"])
        #expect(model.modelRows(sortedBy: .model, ascending: true).map(\.model) == [
            "Model alpha", "Model beta", "Model gamma"
        ])
        #expect(model.modelRows(sortedBy: .requests, ascending: false).map(\.requestsText) == [
            "10", "5", "3"
        ])
        #expect(model.modelRows(sortedBy: .tokens, ascending: false).map(\.tokensText) == [
            "30", "20", "10"
        ])
        #expect(model.modelRows(sortedBy: .spend, ascending: true).map(\.spendText) == [
            "$2", "$4", "$8"
        ])
        #expect(model.modelRows(sortedBy: .share, ascending: false).map(\.model) == [
            "Model beta", "Model alpha", "Model gamma"
        ])
    }

    @Test func displayedSpendRoundingDoesNotChangeModelValuesOrTotals() throws {
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: utcDate(2026, 12, 31),
            modelRows: [
                ModelUsageRow(
                    model: "Whole dollar",
                    provider: "synthetic-provider",
                    metrics: makeMetrics(
                        requests: 1,
                        inputTokens: 1,
                        outputTokens: 1,
                        totalTokens: 2,
                        cacheReadTokens: 0,
                        cacheWriteTokens: 0,
                        reasoningTokens: 0,
                        spend: "1.49"
                    ),
                    activeUsers: 1
                ),
                ModelUsageRow(
                    model: "Cents",
                    provider: "synthetic-provider",
                    metrics: makeMetrics(
                        requests: 1,
                        inputTokens: 1,
                        outputTokens: 1,
                        totalTokens: 2,
                        cacheReadTokens: 0,
                        cacheWriteTokens: 0,
                        reasoningTokens: 0,
                        spend: "0.16"
                    ),
                    activeUsers: 1
                ),
            ]
        )
        let model = makeModel(selection: .thisMonth, snapshot: snapshot)
        let rows = model.modelRows

        #expect(rows.map(\.spendText) == ["$1", "$0.16"])
        #expect(rows.map(\.spend) == [Decimal(string: "1.49")!, Decimal(string: "0.16")!])
        #expect(rows.compactMap(\.spend).reduce(Decimal.zero, +) == Decimal(string: "1.65")!)
    }

    @Test func testModelRowsExpandToSevenTokenCategories() throws {
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: utcDate(2026, 12, 31),
            modelRows: makeModelRows()
        )
        let row = try #require(
            makeModel(selection: .thisMonth, snapshot: snapshot)
                .modelRows
                .first { $0.model == "Model alpha" }
        )

        #expect(row.categories.map(\.label) == [
            "Requests",
            "Input tokens",
            "Output tokens",
            "Total tokens",
            "Cache read",
            "Cache write",
            "Reasoning",
        ])
        #expect(row.categories.map(\.valueText) == ["3", "2", "4", "20", "7", "8", "9"])
    }

    @Test func testPerProviderTableAsDisclosure() throws {
        let providerRows = [
            ProviderUsageRow(
                provider: "synthetic-provider-a",
                metrics: makeMetrics(
                    requests: 3,
                    inputTokens: 2,
                    outputTokens: 4,
                    totalTokens: 20,
                    cacheReadTokens: 7,
                    cacheWriteTokens: 8,
                    reasoningTokens: 9,
                    spend: "4.00"
                ),
                activeUsers: 1
            ),
            ProviderUsageRow(
                provider: "synthetic-provider-b",
                metrics: makeMetrics(
                    requests: 5,
                    inputTokens: 10,
                    outputTokens: 11,
                    totalTokens: 30,
                    cacheReadTokens: 12,
                    cacheWriteTokens: 13,
                    reasoningTokens: 14,
                    spend: "8.00"
                ),
                activeUsers: 2
            ),
        ]
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: utcDate(2026, 12, 31),
            providerRows: providerRows
        )
        let model = makeModel(selection: .thisMonth, snapshot: snapshot)

        #expect(model.providerDisclosureTitle == "Providers · EnMaaS · selected period")
        #expect(model.providerRows.map(\.provider) == ["synthetic-provider-b", "synthetic-provider-a"])
        #expect(model.providerRows.map(\.requestsText) == ["5", "3"])
        #expect(model.providerRows.map(\.tokensText) == ["30", "20"])
        #expect(model.providerRows.map(\.spendText) == ["$8", "$4"])
    }

    @Test func testCatalogListShowsRoutingInfo() throws {
        let snapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: utcDate(2026, 12, 31)
        )
        let model = makeModel(
            selection: .thisMonth,
            snapshot: snapshot,
            catalog: makeCatalog()
        )

        #expect(model.catalogDisclosureTitle == "Model catalog")
        #expect(model.catalogRows.map(\.id) == ["synthetic-model-a", "synthetic-model-b"])
        #expect(model.catalogRows.map(\.ownedBy) == [
            "synthetic-owner-a", "synthetic-owner-b"
        ])
        #expect(model.catalogRows.map(\.providersText) == [
            "synthetic-provider-a",
            "synthetic-provider-b, synthetic-provider-c",
        ])
        #expect(model.catalogRows.map(\.routingText) == [
            "synthetic-model-a · owned by synthetic-owner-a · providers: synthetic-provider-a",
            "synthetic-model-b · owned by synthetic-owner-b · providers: synthetic-provider-b, synthetic-provider-c",
        ])
    }

    @Test func testRangeSelectionDrivesDeepDiveFetchOnly() throws {
        let refreshedAt = utcDate(2026, 12, 31)
        let deepDiveSnapshot = try makeSnapshot(
            selection: .today,
            refreshedAt: refreshedAt
        )
        let mtdSnapshot = try makeSnapshot(
            selection: .thisMonth,
            refreshedAt: refreshedAt
        )
        let metrics = makeMetrics(
            requests: 8_400,
            inputTokens: 500_000_000,
            outputTokens: 700_000_000,
            totalTokens: 1_200_000_000,
            cacheReadTokens: 0,
            cacheWriteTokens: 0,
            reasoningTokens: 0,
            spend: "128.40"
        )
        let source = makeSource(completeThrough: "2026-12-30", refreshedAt: refreshedAt)
        let mtd = UsageSnapshot(
            identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
            window: mtdSnapshot.window,
            report: PersonalUsageResponse(metrics: metrics, source: source),
            metrics: metrics,
            modelRows: [],
            providerRows: [],
            dailyRows: [],
            source: source,
            refreshedAt: refreshedAt
        )
        let overview = PersonalOverview(
            enmaasMTD: mtd,
            platforms: [],
            refreshedAt: refreshedAt
        )
        let model = DashboardWindowModel(
            snapshot: deepDiveSnapshot,
            overview: overview,
            selection: .today,
            state: .ready,
            isSynthetic: false
        )

        #expect(model.selectedPeriodText.contains("Today"))
        #expect(model.kpiCards.map(\.value) == ["$128", "8.4K req", "1.2B tok"])
        #expect(model.deepDive.selection == .today)
        #expect(model.deepDive.dailyPeriodText.contains("2026-12-31"))
        #expect(overview.enmaasMTD.window.start == utcDate(2026, 12, 1))
    }
}
