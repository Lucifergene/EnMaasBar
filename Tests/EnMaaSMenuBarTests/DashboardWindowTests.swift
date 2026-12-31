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
    requests: Int64 = 100,
    totalTokens: Int64 = 200,
    spend: String = "10.00",
    completeThrough: String = "2026-12-30",
    refreshedAt: Date,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false,
    modelRows: [ModelUsageRow] = []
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
        dailyRows: [],
        source: source,
        refreshedAt: refreshedAt
    )
}

private func makeModelRow(
    name: String,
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

private func makeModelRows() -> [ModelUsageRow] {
    [
        makeModelRow(name: "Model alpha", spend: "64.20", requests: 2_400, tokens: 410_000_000),
        makeModelRow(name: "Model beta", spend: "32.10", requests: 1_800, tokens: 310_000_000),
        makeModelRow(name: "Model gamma", spend: "19.26", requests: 1_200, tokens: 220_000_000),
        makeModelRow(name: "Model delta", spend: "8.00", requests: 700, tokens: 100_000_000),
        makeModelRow(name: "Model epsilon", spend: "4.84", requests: 300, tokens: 50_000_000),
    ]
}

private func makePlatform(
    platform: UsagePlatform,
    state: PlatformDataState,
    spend: String? = nil
) -> PlatformActivitySnapshot {
    PlatformActivitySnapshot(
        platform: platform,
        period: PlatformPeriod(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ),
        spendUSD: spend.map { Decimal(string: $0)! },
        requests: spend == nil ? nil : 10,
        totalTokens: spend == nil ? nil : 100,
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

private func makeWindowModel(
    selection: UsageSelection = .thisMonth,
    platformStates: [PlatformDataState] = [.disabled, .empty, .failed("Synthetic failure"), .partial],
    monthlyBudget: String = "0",
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false,
    mtdRequests: Int64 = 8_400,
    mtdTotalTokens: Int64 = 1_200_000_000,
    mtdSpend: String = "128.40"
) throws -> DashboardWindowModel {
    let refreshedAt = utcDate(2026, 12, 31, hour: 10, minute: 8)
    let deepDiveSnapshot = try makeSnapshot(
        selection: selection,
        requests: 100,
        totalTokens: 200,
        spend: "10.00",
        completeThrough: "2026-12-30",
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals,
        modelRows: makeModelRows()
    )
    let mtdSnapshot = try makeSnapshot(
        selection: .thisMonth,
        requests: mtdRequests,
        totalTokens: mtdTotalTokens,
        spend: mtdSpend,
        completeThrough: "2026-12-30",
        refreshedAt: refreshedAt,
        costBasis: costBasis,
        reportingMode: reportingMode,
        includedInOverallTotals: includedInOverallTotals,
        modelRows: []
    )
    let platforms = platformStates.enumerated().map { index, state in
        let platform: UsagePlatform
        switch index {
        case 0: platform = .cursor
        case 1: platform = .openai
        case 2: platform = .chatGPTEnterprise
        default: platform = .openaiCyber
        }
        return makePlatform(
            platform: platform,
            state: state,
            spend: state == .partial || state == .ready ? "15.70" : nil
        )
    }
    let overview = PersonalOverview(
        enmaasMTD: mtdSnapshot,
        platforms: platforms,
        budget: makeBudget(monthlyBudget: monthlyBudget),
        refreshedAt: refreshedAt
    )
    return DashboardWindowModel(
        snapshot: deepDiveSnapshot,
        overview: overview,
        selection: selection,
        state: .ready,
        isSynthetic: false
    )
}

struct DashboardWindowTests {
    @Test func allSelectionsRoundTripThroughTheSharedRangeChoice() throws {
        let customWindow = try UsageWindow(
            start: utcDate(2026, 12, 4),
            end: utcDate(2026, 12, 8),
            now: utcDate(2026, 12, 31, hour: 10, minute: 8)
        )
        let selections: [UsageSelection] = [
            .today,
            .thisMonth,
            .last7Days,
            .last30Days,
            .last90Days,
            .last12Months,
            .maxWindow,
            .custom(customWindow),
        ]

        for selection in selections {
            let choice = DashboardRangeChoice.initial(from: selection)
            let roundTrip = choice.usageSelection(
                customStart: customWindow.start,
                customEnd: customWindow.end
            )
            #expect(roundTrip == selection)
        }
    }

    @Test func testSelectedAndMTDLabelsStayDistinct() throws {
        let model = try makeWindowModel(selection: .today)

        #expect(
            model.selectedStatusLabel
                == "Selected: Today — 2026-12-31 UTC · data through 2026-12-30"
        )
        #expect(model.mtdStatusLabel == "MTD · data through 2026-12-30")
        #expect(model.kpiCards.first?.sublabel == "MTD · not billed")
    }

    @Test func unexpectedCostBasisSuppressesMoneyButKeepsCounts() throws {
        let model = try makeWindowModel(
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
        #expect(model.deepDive.dailyRows.isEmpty)
    }

    @MainActor
    @Test func testWindowInitializationDoesNotMutateControllerSelection() throws {
        let controller = UsageController(
            credentialStore: EmptyDashboardCredentialStore(),
            reportingClient: EmptyDashboardAIRClient(),
            selection: .maxWindow
        )

        _ = DashboardWindow(controller: controller, isSynthetic: false)

        #expect(controller.selection == .maxWindow)
    }

    @Test func testWindowOpensFromPopoverAndMenuBarAction() {
        var openedWindowIDs: [String] = []
        let opener = DashboardWindowOpener { windowID in
            openedWindowIDs.append(windowID)
        }

        opener.openFromPopover()
        opener.openFromMenuBar()

        #expect(openedWindowIDs == ["dashboard", "dashboard"])
    }

    @Test func testHeaderShowsPeriodAndDataThrough() throws {
        let model = try makeWindowModel(selection: .thisMonth)

        #expect(model.selectedPeriodText == "Month to date")
        #expect(model.dataThroughValue == "2026-12-30")
    }

    @Test func testKpiCardsShowEnmaasMTDMetrics() throws {
        let model = try makeWindowModel(selection: .today)

        let values = model.kpiCards.map(\.value)

        #expect(values == ["$128", "8.4K req", "1.2B tok"])
        #expect(model.kpiCards.map(\.title) == ["EST. SPEND", "REQUESTS", "TOKENS"])
        #expect(model.kpiCards.map(\.sublabel) == [
            "MTD · not billed",
            "in this period",
            "input + output",
        ])
    }

    @Test func testDonutLegendSumsToTotalWithOther() throws {
        let model = try makeWindowModel()
        let slices = model.donutSlices(for: .cost)
        let total = slices.map(\.value).reduce(Decimal.zero, +)

        #expect(total == Decimal(string: "128.40"))
        #expect(slices.map(\.label) == [
            "Model alpha",
            "Model beta",
            "Model gamma",
            "Other models",
        ])
        #expect(slices.last?.value == Decimal(string: "12.84"))
        #expect(slices.last?.detail == "2 models")
    }

    @Test func testAllPlatformsTotalShowsCaveatAndPartialMarker() throws {
        let model = try makeWindowModel()

        #expect(model.allPlatformTotalText == "$144~")
        #expect(
            model.allPlatformCaveatText
                == "Estimates and provider-reported charges; not billed cost"
        )
    }

    @Test func testPlatformStateMatrixRendersDistinctly() throws {
        let model = try makeWindowModel()
        let labels = model.platformRows.map(\.stateLabel)

        #expect(labels == [
            "Not enabled",
            "No data",
            "Failed",
            "Partial coverage",
        ])
        #expect(Set(labels).count == 4)
        #expect(!labels.contains { $0 == "0" || $0.isEmpty })
    }

    @Test func testDataThroughDistinctFromRefreshedAt() throws {
        let model = try makeWindowModel()

        #expect(model.dataThroughValue == "2026-12-30")
        #expect(model.refreshedText == "2026-12-31 10:08")
        #expect(model.dataThroughValue != model.refreshedText)
    }

    @Test func testNoBudgetConfiguredLineWhenTargetZero() throws {
        let model = try makeWindowModel(monthlyBudget: "0")

        #expect(model.budgetLine == "No budget configured")
    }
}

private struct EmptyDashboardCredentialStore: CredentialStore {
    func load() throws -> String? { nil }
    func save(_ key: String) throws {}
    func remove() throws {}
}

private struct EmptyDashboardAIRClient: AIRReporting {
    func identity(key: String) async throws -> AIRIdentity {
        AIRIdentity(username: "synthetic-user", appliedRole: "ic")
    }

    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot {
        let window = try selection.window(now: now)
        let metrics = makeMetrics(
            requests: 0,
            totalTokens: 0,
            spend: "0.00"
        )
        let source = UsageSourceMetadata(
            status: .ready,
            coverageStart: window.start,
            completeThrough: "2026-12-30",
            partialDayAsOf: nil,
            lastSuccessfulSync: now,
            reportingMode: "informational",
            costBasis: "estimate",
            includedInOverallTotals: false
        )
        let report = PersonalUsageResponse(metrics: metrics, source: source)
        return UsageSnapshot(
            identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
            window: window,
            report: report,
            metrics: metrics,
            modelRows: [],
            providerRows: [],
            dailyRows: [],
            source: source,
            refreshedAt: now
        )
    }
}
