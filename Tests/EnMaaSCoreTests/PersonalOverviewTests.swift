import Foundation
import Testing
@testable import EnMaaSCore

struct PersonalOverviewTests {
    @Test func testCombinedTotalSumsPeriodMatchedPlatforms() async throws {
        let client = OverviewReportingDouble(platforms: [
            .cursor: activity(.cursor, spend: "12.14"),
            .chatGPTEnterprise: activity(.chatGPTEnterprise, spend: "0.000000000009"),
        ])
        let engine = makeEngine(client)
        let overview = try #require(await engine.overview())

        #expect(overview.combinedSpendUSD == Decimal(string: "12.263456789021"))
        #expect(!overview.combinedIsPartial)
        #expect(overview.platforms.map(\.platform) == UsagePlatform.allCases)
        #expect(overview.trend.map(\.spendUSD) == [42])
        #expect(overview.monthOverMonth?.deltaUSD == 3)
        #expect(overview.kpis != nil)
        #expect(overview.freshness != nil)
        #expect(overview.hasBudgetConfigured)
        #expect(overview.refreshedAt == overviewNow)
        #expect(await engine.state == .ready(overview))
    }

    @Test(arguments: [
        PlatformPeriod(start: utcDate(2026, 12, 1), end: utcDate(2026, 12, 30)),
        PlatformPeriod(start: utcDate(2026, 12, 2), end: utcDate(2026, 12, 31)),
        nil,
    ] as [PlatformPeriod?])
    func testPeriodMismatchExcludesPlatformAndMarksPartial(period: PlatformPeriod?) async throws {
        let client = OverviewReportingDouble(platforms: [
            .cursor: activity(.cursor, period: period, spend: "90"),
            .openai: activity(.openai, spend: "2"),
        ])
        let overview = try #require(await makeEngine(client).overview())

        #expect(overview.combinedSpendUSD == Decimal(string: "2.123456789012"))
        #expect(overview.combinedIsPartial)
        #expect(overview.platforms.first?.spendUSD == 90)
    }

    @Test func testDisabledPlatformExcludedFromCombinedTotal() async throws {
        let identity = try JSONDecoder().decode(AIRIdentity.self, from: Data(
            #"{"data":{"username":"synthetic-user","level":"ic","anthropic_enabled":false}}"#.utf8
        ))
        let client = OverviewReportingDouble(identity: identity, platforms: [
            .anthropic: activity(.anthropic, spend: "99"),
            .openai: activity(.openai, spend: "2"),
        ])
        let overview = try #require(await makeEngine(client).overview())
        let disabled = try #require(overview.platforms.first { $0.platform == .anthropic })

        #expect(disabled.state == .disabled)
        #expect(disabled.spendUSD == nil)
        #expect(!(await client.platformCalls).contains(.anthropic))
        #expect(overview.combinedSpendUSD == Decimal(string: "2.123456789012"))
        #expect(!overview.combinedIsPartial)
    }

    @Test(arguments: [0, nil] as [Decimal?])
    func testZeroBudgetTargetReportsNoBudgetConfigured(monthlyBudget: Decimal?) async throws {
        let client = OverviewReportingDouble(monthlyBudget: monthlyBudget)
        let overview = try #require(await makeEngine(client).overview())

        #expect(!overview.hasBudgetConfigured)
    }

    @Test func testMixedCostBasisCarriesCaveat() async throws {
        let client = OverviewReportingDouble(platforms: [
            .chatGPTEnterprise: activity(.chatGPTEnterprise, spend: "1", costBasis: .reportedUsageCharges),
        ])
        let overview = try #require(await makeEngine(client).overview())

        #expect(overview.enmaasMTD.source.costBasis == "estimate")
        #expect(overview.platforms.first { $0.platform == .chatGPTEnterprise }?.costBasis == .reportedUsageCharges)
        #expect(overview.combinedSpendCaveat == "Estimates and provider-reported charges; not billed cost")
    }

    @Test func testFailedPlatformSetsFailedStateWithoutFailingCycle() async throws {
        let client = OverviewReportingDouble(platformFailure: (.cursor, .forbidden))
        let engine = makeEngine(client)
        let overview = try #require(await engine.overview())

        #expect(overview.platforms.first?.state == .failed("Access denied"))
        #expect(overview.platforms.first?.spendUSD == nil)
        #expect(overview.combinedSpendUSD == Decimal(string: "0.123456789012"))
        #expect(overview.combinedIsPartial)
        #expect(await engine.state == .ready(overview))
    }

    @Test func testPeriodMatchedPartialCoverageContributesAndMarksPartial() async throws {
        let client = OverviewReportingDouble(platforms: [
            .cursor: activity(.cursor, spend: "2", state: .partial),
        ])
        let overview = try #require(await makeEngine(client).overview())

        #expect(overview.combinedSpendUSD == Decimal(string: "2.123456789012"))
        #expect(overview.combinedIsPartial)
    }

    @Test func testMatchingPeriodWithoutSpendMarksPartial() async throws {
        let client = OverviewReportingDouble(platforms: [
            .cursor: activity(.cursor, spend: nil, state: .empty),
        ])
        let overview = try #require(await makeEngine(client).overview())

        #expect(overview.combinedSpendUSD == Decimal(string: "0.123456789012"))
        #expect(overview.combinedIsPartial)
    }

    @Test func testOverviewRefreshDoesNotUseDeepDiveSelection() async throws {
        let client = OverviewReportingDouble(selectedFailure: .forbidden)
        let engine = makeEngine(client)
        let overview = try #require(await engine.overview())

        #expect(overview.enmaasMTD.window.start == utcDate(2026, 12, 1))
        #expect(overview.enmaasMTD.window.end == utcDate(2026, 12, 31))
        #expect(await client.snapshotCalls == [.thisMonth])
        #expect(await engine.snapshot == nil)

        await engine.refresh()
        #expect((await client.snapshotCalls).contains(.last7Days))
        #expect(await engine.state == .ready(overview))
    }

    @Test func testOverviewFetchesCatalogForModelRouting() async throws {
        let entries = [
            ModelCatalogEntry(
                id: "synthetic-model-a",
                ownedBy: "synthetic-owner-a",
                providers: ["synthetic-provider-a"]
            )
        ]
        let client = OverviewReportingDouble(catalogEntries: entries)
        let overview = try #require(await makeEngine(client).overview())

        #expect(overview.catalog == entries)
        #expect(await client.catalogCalls == ["synthetic-key"])
    }

    @Test func testUnauthorizedOverviewEndpointSuspendsAutomaticRefresh() async throws {
        let client = OverviewReportingDouble(platformFailure: (.openai, .unauthorized))
        let engine = makeEngine(client)

        #expect(await engine.overview() == nil)
        #expect(await engine.state == .failed("Sign-in required"))
        await engine.refreshIfDue(now: overviewNow.addingTimeInterval(600))
        #expect(await client.snapshotCalls == [.thisMonth])
    }

    @Test func testUnauthorizedInsightEndpointFailsCycle() async throws {
        let client = OverviewReportingDouble(budgetFailure: .unauthorized, delayTrend: true)
        let engine = makeEngine(client)

        #expect(await engine.overview() == nil)
        #expect(await engine.state == .failed("Sign-in required"))
        #expect(await client.trendWasCancelled)
    }

    @Test func testMTDFailureRetainsStaleOverview() async throws {
        let client = OverviewReportingDouble()
        let engine = makeEngine(client)
        let overview = try #require(await engine.overview())
        await client.failMTD()

        _ = await engine.overview()
        #expect(await engine.state == .stale(overview, reason: "Source unavailable"))
    }

    @Test func testOverlappingOverviewCallsCoalescePlatformAndMTDFetches() async throws {
        let client = OverviewReportingDouble(pauseMTD: true)
        let engine = makeEngine(client)
        async let first = engine.overview()
        await client.waitForMTDStart()
        async let second = engine.overview()
        try await Task.sleep(for: .milliseconds(20))
        await client.resumeMTD()
        let (firstResult, secondResult) = await (first, second)

        #expect(firstResult != nil)
        #expect(firstResult == secondResult)
        #expect(await client.snapshotCalls == [.thisMonth])
        #expect((await client.platformCalls).count == UsagePlatform.allCases.count)
    }

    private func makeEngine(_ client: OverviewReportingDouble) -> UsageEngine {
        UsageEngine(
            credentialStore: OverviewCredentialStore(),
            reportingClient: client,
            selection: .last7Days,
            clock: { overviewNow }
        )
    }
}

private let overviewNow = utcDate(2026, 12, 31, hour: 12)
private let overviewPeriod = PlatformPeriod(start: utcDate(2026, 12, 1), end: utcDate(2026, 12, 31))

private func activity(
    _ platform: UsagePlatform,
    period: PlatformPeriod? = overviewPeriod,
    spend: String? = "0",
    costBasis: CostBasis = .reportedCost,
    state: PlatformDataState = .ready
) -> PlatformActivitySnapshot {
    PlatformActivitySnapshot(
        platform: platform,
        period: period,
        spendUSD: spend.flatMap { Decimal(string: $0) },
        requests: nil,
        totalTokens: nil,
        daysWithUsage: nil,
        primaryModel: nil,
        coverage: nil,
        costBasis: costBasis,
        state: state
    )
}

private struct OverviewCredentialStore: CredentialStoring {
    func load() -> String? { "synthetic-key" }
    func save(_ key: String) throws { throw AIRClientError.unexpectedResponse }
    func remove() throws { throw AIRClientError.unexpectedResponse }
}

private actor OverviewReportingDouble: AIROverviewReporting {
    private let account: AIRIdentity
    private let platforms: [UsagePlatform: PlatformActivitySnapshot]
    private let platformFailure: (UsagePlatform, AIRClientError)?
    private let monthlyBudget: Decimal?
    private let selectedFailure: AIRClientError?
    private let budgetFailure: AIRClientError?
    private let catalogEntries: [ModelCatalogEntry]
    private let delayTrend: Bool
    private var pauseMTD: Bool
    private var mtdFailure: AIRClientError?
    private var mtdStarted: CheckedContinuation<Void, Never>?
    private var mtdPaused: CheckedContinuation<Void, Never>?
    private(set) var platformCalls: [UsagePlatform] = []
    private(set) var snapshotCalls: [UsageSelection] = []
    private(set) var catalogCalls: [String] = []
    private(set) var trendWasCancelled = false

    init(
        identity: AIRIdentity = AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        platforms: [UsagePlatform: PlatformActivitySnapshot] = [:],
        platformFailure: (UsagePlatform, AIRClientError)? = nil,
        monthlyBudget: Decimal? = 100,
        selectedFailure: AIRClientError? = nil,
        budgetFailure: AIRClientError? = nil,
        catalogEntries: [ModelCatalogEntry] = [],
        delayTrend: Bool = false,
        pauseMTD: Bool = false
    ) {
        account = identity
        self.platforms = platforms
        self.platformFailure = platformFailure
        self.monthlyBudget = monthlyBudget
        self.selectedFailure = selectedFailure
        self.budgetFailure = budgetFailure
        self.catalogEntries = catalogEntries
        self.delayTrend = delayTrend
        self.pauseMTD = pauseMTD
    }

    func identity(key: String) -> AIRIdentity { account }

    func snapshot(key: String, selection: UsageSelection, now: Date) async throws -> UsageSnapshot {
        snapshotCalls.append(selection)
        if selection == .thisMonth {
            mtdStarted?.resume()
            mtdStarted = nil
            if pauseMTD {
                await withCheckedContinuation { mtdPaused = $0 }
            }
            if let mtdFailure { throw mtdFailure }
        } else if let selectedFailure {
            throw selectedFailure
        }
        let report = try decodeUsageFixture("ready")
        return UsageSnapshot(
            identity: account,
            window: try selection.window(now: now),
            report: report,
            metrics: report.metrics,
            modelRows: [],
            providerRows: [],
            dailyRows: [],
            source: report.source,
            refreshedAt: now
        )
    }

    func platformActivity(key: String, platform: UsagePlatform) throws -> PlatformActivitySnapshot {
        platformCalls.append(platform)
        if let (failedPlatform, error) = platformFailure, platform == failedPlatform {
            throw error
        }
        return platforms[platform] ?? activity(platform)
    }

    func trend(key: String) async throws -> [TrendPoint] {
        if delayTrend {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                trendWasCancelled = true
                throw error
            }
        }
        return [TrendPoint(day: overviewNow, spendUSD: 42, includedPlatforms: nil)]
    }

    func monthOverMonth(key: String) -> MonthOverMonth {
        MonthOverMonth(thisMonth: "2026-12", lastMonth: "2026-11", thisSpendUSD: 8, lastSpendUSD: 5, deltaUSD: 3)
    }

    func kpis(key: String) throws -> InsightKPIs {
        try InsightsDecoder.kpis(fixtureData("insights-kpis"))
    }

    func dataFreshness(key: String) throws -> DataFreshness {
        try InsightsDecoder.dataFreshness(fixtureData("data-freshness"))
    }

    func budget(key: String) throws -> BudgetSnapshot {
        if let budgetFailure { throw budgetFailure }
        guard let monthlyBudget else { throw AIRClientError.forbidden }
        return BudgetSnapshot(month: "2026-12", monthlyBudget: monthlyBudget, dailyBudget: 0, mtdSpendUSD: 8, mtdTarget: 0)
    }

    func catalog(key: String) -> [ModelCatalogEntry] {
        catalogCalls.append(key)
        return catalogEntries
    }

    func failMTD() { mtdFailure = .sourceUnavailable }

    func waitForMTDStart() async {
        guard !snapshotCalls.contains(.thisMonth) else { return }
        await withCheckedContinuation { mtdStarted = $0 }
    }

    func resumeMTD() {
        pauseMTD = false
        mtdPaused?.resume()
        mtdPaused = nil
    }
}
