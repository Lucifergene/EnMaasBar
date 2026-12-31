import EnMaaSCore
import Foundation
import SwiftUI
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

private func makeMetrics(
    requests: Int64,
    totalTokens: Int64,
    spend: String
) -> UsageMetrics {
    UsageMetrics(
        requests: requests,
        inputTokens: totalTokens / 2,
        outputTokens: totalTokens / 2,
        totalTokens: totalTokens,
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        reasoningTokens: 0,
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
    selection: UsageSelection = .thisMonth,
    requests: Int64 = 8_400,
    totalTokens: Int64 = 1_200_000_000,
    spend: String = "128.40",
    completeThrough: String = "2026-12-30",
    refreshedAt: Date,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false,
    modelRows: [ModelUsageRow] = [],
    dailyRows: [DailyUsageRow] = []
) throws -> UsageSnapshot {
    let metrics = makeMetrics(
        requests: requests,
        totalTokens: totalTokens,
        spend: spend
    )
    let source = makeSource(
        completeThrough: completeThrough,
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals
    )
    let report = PersonalUsageResponse(metrics: metrics, source: source)
    return UsageSnapshot(
        identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        window: try selection.window(now: refreshedAt),
        report: report,
        metrics: metrics,
        modelRows: modelRows,
        providerRows: [],
        dailyRows: dailyRows,
        source: source,
        refreshedAt: refreshedAt
    )
}

private func makeModelRows() -> [ModelUsageRow] {
    func row(
        _ name: String,
        spend: String,
        requests: Int64,
        tokens: Int64
    ) -> ModelUsageRow {
        ModelUsageRow(
            model: name,
            provider: "synthetic-provider",
            metrics: makeMetrics(
                requests: requests,
                totalTokens: tokens,
                spend: spend
            ),
            activeUsers: 1
        )
    }

    return [
        row("Model alpha", spend: "64.20", requests: 2_400, tokens: 410_000_000),
        row("Model beta", spend: "32.10", requests: 1_800, tokens: 310_000_000),
        row("Model gamma", spend: "19.26", requests: 1_200, tokens: 220_000_000),
        row("Model delta", spend: "8.00", requests: 700, tokens: 100_000_000),
        row("Model epsilon", spend: "4.84", requests: 300, tokens: 50_000_000),
    ]
}

private func makeDailyRows() -> [DailyUsageRow] {
    [
        DailyUsageRow(
            day: "2026-12-29",
            partial: false,
            metrics: makeMetrics(requests: 100, totalTokens: 10_000, spend: "10.00")
        ),
        DailyUsageRow(
            day: "2026-12-30",
            partial: false,
            metrics: makeMetrics(requests: 120, totalTokens: 12_000, spend: "12.00")
        ),
        DailyUsageRow(
            day: "2026-12-31",
            partial: true,
            metrics: makeMetrics(requests: 30, totalTokens: 3_000, spend: "3.00")
        ),
    ]
}

private func makePlatform(
    state: PlatformDataState,
    spend: String?
) -> PlatformActivitySnapshot {
    PlatformActivitySnapshot(
        platform: .openai,
        period: PlatformPeriod(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ),
        spendUSD: spend.map { Decimal(string: $0)! },
        requests: spend == nil ? nil : 100,
        totalTokens: spend == nil ? nil : 1_000,
        daysWithUsage: spend == nil ? nil : 1,
        primaryModel: nil,
        coverage: nil,
        costBasis: .reportedUsageCharges,
        state: state
    )
}

private func makeBudget(
    monthlyBudget: String
) -> BudgetSnapshot {
    BudgetSnapshot(
        month: "2026-12",
        monthlyBudget: Decimal(string: monthlyBudget)!,
        dailyBudget: Decimal(string: monthlyBudget)! / 31,
        mtdSpendUSD: Decimal(string: "128.40")!,
        mtdTarget: Decimal(string: monthlyBudget)!
    )
}

private func makePopoverModel(
    selection: UsageSelection = .thisMonth,
    controllerState: UsageControllerState = .ready,
    monthlyBudget: String = "0",
    lastError: String? = nil,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false,
    mtdRequests: Int64 = 8_400,
    mtdTotalTokens: Int64 = 1_200_000_000,
    mtdSpend: String = "128.40"
) throws -> PopoverSummaryModel {
    let refreshedAt = utcDate(2026, 12, 31, hour: 10, minute: 8)
    let snapshot = try makeSnapshot(
        selection: selection,
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals,
        modelRows: makeModelRows(),
        dailyRows: makeDailyRows()
    )
    let mtdSnapshot = try makeSnapshot(
        selection: .thisMonth,
        requests: mtdRequests,
        totalTokens: mtdTotalTokens,
        spend: mtdSpend,
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals,
        modelRows: [],
        dailyRows: []
    )
    let overview = PersonalOverview(
        enmaasMTD: mtdSnapshot,
        platforms: [makePlatform(state: .partial, spend: "15.70")],
        budget: makeBudget(monthlyBudget: monthlyBudget),
        refreshedAt: refreshedAt
    )
    return PopoverSummaryModel(
        snapshot: snapshot,
        overview: overview,
        selection: selection,
        controllerState: controllerState,
        lastError: lastError,
        refreshedAt: refreshedAt,
        isSynthetic: false
    )
}

struct UsagePopoverTests {
    @Test func testSelectedAndMTDLabelsStayDistinct() throws {
        let model = try makePopoverModel(selection: .today)

        #expect(
            model.selectedStatusLabel
                == "Selected: Today — 2026-12-31 UTC · data through 2026-12-30"
        )
        #expect(model.mtdStatusLabel == "MTD · data through 2026-12-30")
        #expect(model.kpiCards.first?.sublabel == "MTD · not billed")
    }

    @Test func unexpectedCostBasisSuppressesMoneyButKeepsCounts() throws {
        let model = try makePopoverModel(
            selection: .today,
            costBasis: "charge",
            reportingMode: "billed",
            includedInOverallTotals: true,
            mtdRequests: 1,
            mtdTotalTokens: 4,
            mtdSpend: "8.90"
        )

        #expect(model.kpiCards.map(\.value) == ["Unavailable", "1 req", "4 tok"])
        #expect(model.donutSlices(for: .cost).isEmpty)
        #expect(model.donutTotalText(for: .cost) == "Unavailable")
        #expect(model.allPlatformTotalText == "Unavailable")
        #expect(model.dailyTrend(for: .dollars).rows.map(\.metrics.estimatedSpendUSD) == [])
    }

    @Test func testPopoverShowsHeadingWithPeriodAndDataThrough() throws {
        let model = try makePopoverModel()

        #expect(model.headingTitle == "My usage")
        #expect(
            model.headingSubtitle
                == "Month to date · data through 2026-12-30"
        )
    }

    @Test func testThreeKpiCardsShowEnmaasMTDMetrics() throws {
        let model = try makePopoverModel()

        #expect(model.kpiCards.map(\.title) == [
            "EST. SPEND",
            "REQUESTS",
            "TOKENS",
        ])
        #expect(model.kpiCards.map(\.value) == [
            "$128",
            "8.4K req",
            "1.2B tok",
        ])
        #expect(model.kpiCards.map(\.sublabel) == [
            "MTD · not billed",
            "in this period",
            "input + output",
        ])
    }

    @Test func testDonutLegendDirectlyLabelsModelsAndValues() throws {
        let model = try makePopoverModel()
        let slices = model.donutSlices(for: .cost)

        #expect(slices.map(\.label) == [
            "Model alpha",
            "Model beta",
            "Model gamma",
            "Other models",
        ])
        #expect(slices.map(\.formattedValue) == [
            "$64",
            "$32",
            "$19",
            "$13",
        ])
        #expect(slices.map(\.fraction) == [
            Decimal(string: "0.5")!,
            Decimal(string: "0.25")!,
            Decimal(string: "0.15")!,
            Decimal(string: "0.10")!,
        ])
    }

    @Test func testTrendShowsAggregateDailyWithMetricAndPeriod() throws {
        let model = try makePopoverModel()
        let trend = model.dailyTrend(for: .dollars)

        #expect(trend.title == "Daily usage")
        #expect(trend.metricTitle == "Dollars")
        #expect(
            trend.periodText
                == "This Month — 2026-12-01 to 2026-12-31 UTC"
        )
        #expect(trend.rows.map(\.day) == ["2026-12-29", "2026-12-30", "2026-12-31"])
    }

    @Test func testAllPlatformsTotalSeparateWithMixedBasisDisclosure() throws {
        let model = try makePopoverModel()

        #expect(model.allPlatformTitle == "All platforms · MTD")
        #expect(model.allPlatformTotalText == "$144~")
        #expect(
            model.allPlatformCaveatText
                == "Estimates and provider-reported charges; not billed cost"
        )
    }

    @Test func testRefreshBusyStateWhileLoading() throws {
        let model = try makePopoverModel(controllerState: .loading)

        #expect(model.refreshLabel == "Refreshing…")
        #expect(model.isRefreshEnabled == false)
        #expect(model.kpiCards.map(\.value) == [
            "$128",
            "8.4K req",
            "1.2B tok",
        ])
    }

    @Test func testOpenWindowActionActivatesDashboardWindow() throws {
        let model = try makePopoverModel()
        var openedWindowIDs: [String] = []
        let opener = DashboardWindowOpener { windowID in
            openedWindowIDs.append(windowID)
        }

        model.openWindow(using: opener)

        #expect(openedWindowIDs == [DashboardWindowID.id])
    }

    @Test func testStatesNeverMasqueradeAsZeroOrFresh() {
        let labels = PopoverState.allCases.map(\.label)

        #expect(labels == [
            "Ready",
            "Stale — showing last successful data",
            "Usage unavailable",
            "Loading…",
            "No usage yet",
            "Refresh failed",
            "AIR origin not configured — set ENMAAS_AIR_ORIGIN or create ~/.config/enmaas-menubar/config.json",
            "Sign-in required",
        ])
        #expect(Set(labels).count == labels.count)
        #expect(!labels.contains { $0 == "0" || $0.isEmpty || $0 == "Fresh" })
    }

    @Test func testMissingOriginConfigurationRendersDistinctNonZeroState() throws {
        let model = try makePopoverModel(
            controllerState: .failed,
            lastError: UsageEngine.airOriginNotConfiguredMessage
        )

        #expect(model.state == .configurationRequired)
        #expect(
            model.stateLabel
                == "AIR origin not configured — set ENMAAS_AIR_ORIGIN or create ~/.config/enmaas-menubar/config.json"
        )
        #expect(model.kpiCards.map(\.value) == [
            "Unavailable",
            "Unavailable",
            "Unavailable",
        ])
    }

    @Test func testUnauthorizedStateStillPromptsSignIn() throws {
        let model = try makePopoverModel(controllerState: .unauthorized)

        #expect(model.state == .needsAuthentication)
        #expect(model.stateLabel == "Sign-in required")
    }
}
