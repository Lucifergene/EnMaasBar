import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

private func insightsResponse(_ fixtureName: String) throws -> HTTPResponse {
    HTTPResponse(
        statusCode: 200,
        headers: ["content-type": "application/json"],
        body: try fixtureData(fixtureName)
    )
}

private actor InsightsTransport: HTTPTransport {
    private var queuedResponses: [HTTPResponse]
    private(set) var requests: [URLRequest] = []

    init(responses: [HTTPResponse]) {
        queuedResponses = responses
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !queuedResponses.isEmpty else {
            throw NSError(domain: "InsightsModelsTests", code: 1)
        }
        return queuedResponses.removeFirst()
    }
}

struct InsightsModelsTests {
    @Test func testTrendDecodesThirtyDailyPoints() throws {
        let points = try InsightsDecoder.trend(fixtureData("insights-trend"))

        #expect(points.count == 30)
        #expect(points.first?.day == utcDate(2026, 12, 1))
        #expect(points.last?.day == utcDate(2026, 12, 30))
        #expect(points.first?.spendUSD == Decimal(string: "23.10")!)
        #expect(points.first?.includedPlatforms?.count == 7)
    }

    @Test func testMoMDecodesDelta() throws {
        let monthOverMonth = try InsightsDecoder.monthOverMonth(fixtureData("insights-mom"))

        #expect(monthOverMonth.thisMonth == "2026-12")
        #expect(monthOverMonth.lastMonth == "2026-11")
        #expect(monthOverMonth.thisSpendUSD == Decimal(string: "120.00")!)
        #expect(monthOverMonth.lastSpendUSD == Decimal(string: "100.00")!)
        #expect(monthOverMonth.deltaUSD == Decimal(string: "20.00")!)
    }

    @Test func testKPIsDecodeDiscoveredFields() throws {
        let kpis = try InsightsDecoder.kpis(fixtureData("insights-kpis"))

        #expect(kpis.activeUsers == 3)
        #expect(kpis.anthropicSpend == Decimal(string: "1.10")!)
        #expect(kpis.anthropicTokens == 11)
        #expect(kpis.costCenters == 2)
        #expect(kpis.cursorSpend == Decimal(string: "2.20")!)
        #expect(kpis.cyberSpend == Decimal(string: "3.30")!)
        #expect(kpis.cyberSpendBasis == "reported_usage_charges")
        #expect(kpis.cyberTokens == 33)
        #expect(kpis.daysOfData == 29)
        #expect(kpis.enterpriseSpend == Decimal(string: "4.40")!)
        #expect(kpis.enterpriseTokens == 44)
        #expect(kpis.includedPlatforms == ["cursor", "openai", "anthropic"])
        #expect(kpis.mythosSpend == Decimal(string: "5.50")!)
        #expect(kpis.mythosTokens == 55)
        #expect(kpis.openAISpend == Decimal(string: "6.60")!)
        #expect(kpis.totalSpend == Decimal(string: "23.10")!)
        #expect(kpis.totalTokens == 143)
        #expect(kpis.vertexSpend == Decimal(string: "7.70")!)
        #expect(kpis.cyberSources.count == 1)
        #expect(kpis.cyberSources.first?.platform == "openai-cyber")
        #expect(kpis.cyberSources.first?.source == "openai")
        #expect(kpis.cyberSources.first?.spendBasis == "reported_usage_charges")
        #expect(kpis.cyberSources.first?.coverage == "partial")
        #expect(kpis.cyberSources.first?.coveredDays == 2)
        #expect(kpis.cyberSources.first?.requestedDays == 31)
        let cyberSource = try #require(kpis.cyberSources.first)
        let lastSuccessfulSyncAt = try #require(cyberSource.lastSuccessfulSyncAt)
        #expect(
            approximatelyEqualDates(
                lastSuccessfulSyncAt,
                utcDate(2026, 12, 30, hour: 19, minute: 32, second: 3).addingTimeInterval(0.456)
            )
        )
    }

    @Test func testFreshnessDecodesPerSourceStatus() throws {
        let freshness = try InsightsDecoder.dataFreshness(fixtureData("data-freshness"))

        #expect(
            approximatelyEqualDates(
                freshness.checkedAt,
                utcDate(2026, 12, 30, hour: 19, minute: 32, second: 3).addingTimeInterval(0.456)
            )
        )
        #expect(freshness.sources.map(\.name) == ["Cursor", "Anthropic"])
        #expect(freshness.sources.map(\.status) == ["ready", "partial"])
        #expect(freshness.sources[0].lastSuccessAt != nil)
        #expect(freshness.sources[1].lastSuccessAt == nil)
    }

    @Test func testBudgetZeroTargetsDecodeFaithfully() throws {
        let budget = try InsightsDecoder.budget(fixtureData("budget-zero-target"))

        #expect(budget.month == "2026-12")
        #expect(budget.monthlyBudget == 0)
        #expect(budget.dailyBudget == 0)
        #expect(budget.mtdSpendUSD == Decimal(string: "120.00")!)
        #expect(budget.mtdTarget == 0)
    }

    @Test func testCatalogDecodesProviderRefs() throws {
        let catalog = try InsightsDecoder.catalog(fixtureData("catalog"))

        #expect(catalog.map(\.id) == ["synthetic-model-a", "synthetic-model-b"])
        #expect(catalog.map(\.ownedBy) == ["synthetic-owner-a", "synthetic-owner-b"])
        #expect(catalog[0].providers == ["synthetic-provider-a"])
        #expect(catalog[1].providers == ["synthetic-provider-b", "synthetic-provider-c"])
    }

    @Test func testInsightEndpointsUseOneGetWithoutParameters() async throws {
        let transport = InsightsTransport(responses: [
            try insightsResponse("insights-trend"),
            try insightsResponse("insights-mom"),
            try insightsResponse("insights-kpis"),
            try insightsResponse("data-freshness"),
            try insightsResponse("budget-zero-target"),
            try insightsResponse("catalog"),
        ])
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        _ = try await client.trend(key: "synthetic-key")
        _ = try await client.monthOverMonth(key: "synthetic-key")
        _ = try await client.kpis(key: "synthetic-key")
        _ = try await client.dataFreshness(key: "synthetic-key")
        _ = try await client.budget(key: "synthetic-key")
        _ = try await client.catalog(key: "synthetic-key")
        let requests = await transport.requests
        let paths = requests.map { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.path }

        #expect(paths == [
            "/api/v1/ai/insights/trend",
            "/api/v1/ai/insights/mom",
            "/api/v1/ai/insights/kpis",
            "/api/v1/ai/data-freshness",
            "/api/v1/ai/budget",
            "/api/v1/ai/enmaas/catalog",
        ])
        for request in requests {
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            #expect(components?.queryItems?.isEmpty ?? true)
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-key")
        }
    }
}
