import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

private func decodePlatformActivityFixture(
    _ platform: UsagePlatform
) throws -> PlatformActivitySnapshot {
    try PlatformActivitySnapshot.decode(
        fixtureData("platform-activity-\(platform.rawValue)"),
        platform: platform
    )
}

private actor SingleResponseTransport: HTTPTransport {
    private let response: HTTPResponse
    private(set) var recordedRequest: URLRequest?

    init(response: HTTPResponse) {
        self.response = response
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        recordedRequest = request
        return response
    }
}

struct PlatformActivityTests {
    @Test func testPlatformActivityEndpointUsesOneGetWithoutDateParameters() async throws {
        let transport = SingleResponseTransport(response: HTTPResponse(
            statusCode: 200,
            headers: ["content-type": "application/json"],
            body: try fixtureData("platform-activity-openai")
        ))
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        let snapshot = try await client.platformActivity(key: "synthetic-key", platform: .openai)
        let request = await transport.recordedRequest
        let components = URLComponents(url: request!.url!, resolvingAgainstBaseURL: false)

        #expect(components?.path == "/api/v1/ai/openai/my-activity")
        #expect(components?.queryItems?.isEmpty ?? true)
        #expect(request?.httpMethod == "GET")
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-key")
        #expect(snapshot.requests == 12)
    }

    @Test func testEachPlatformDecodesWithCapturedPeriod() throws {
        let cursor = try decodePlatformActivityFixture(.cursor)
        #expect(cursor.period == PlatformPeriod(
            start: utcDate(2026, 12, 28),
            end: utcDate(2026, 12, 31)
        ))
        #expect(cursor.spendUSD == Decimal(string: "16.50")!)
        #expect(cursor.totalTokens == 123)
        #expect(cursor.daysWithUsage == 4)
        #expect(cursor.primaryModel == "synthetic-cursor-model")
        #expect(cursor.costBasis == .reportedCost)

        let openai = try decodePlatformActivityFixture(.openai)
        #expect(openai.period == PlatformPeriod(
            start: utcDate(2026, 12, 28),
            end: utcDate(2026, 12, 30)
        ))
        #expect(openai.requests == 12)
        #expect(openai.totalTokens == 150)
        #expect(openai.daysWithUsage == 3)
        #expect(openai.costBasis == .reportedUsageCharges)

        let chatGPTEnterprise = try decodePlatformActivityFixture(.chatGPTEnterprise)
        #expect(chatGPTEnterprise.period == PlatformPeriod(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ))
        #expect(chatGPTEnterprise.requests == nil)
        #expect(chatGPTEnterprise.totalTokens == nil)
        #expect(chatGPTEnterprise.daysWithUsage == 0)

        let openAICyber = try decodePlatformActivityFixture(.openaiCyber)
        #expect(openAICyber.period == PlatformPeriod(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ))
        #expect(openAICyber.spendUSD == nil)

        let anthropic = try decodePlatformActivityFixture(.anthropic)
        #expect(anthropic.period == nil)
        #expect(anthropic.spendUSD == Decimal(string: "3.75")!)
        #expect(anthropic.requests == 3)
        #expect(anthropic.totalTokens == 70)
        #expect(anthropic.daysWithUsage == 2)
        #expect(anthropic.costBasis == .reportedCost)
    }

    @Test func testNullSpendDecodesAsNilNotZero() throws {
        let openai = try decodePlatformActivityFixture(.openai)

        #expect(openai.spendUSD == nil)
        #expect(openai.requests == 12)
        #expect(openai.totalTokens == 150)
    }

    @Test func testCursorCyberAndEnterpriseAreSeparateContributions() throws {
        let cursor = try decodePlatformActivityFixture(.cursor)

        #expect(cursor.spendUSD == Decimal(string: "16.50")!)
        #expect(cursor.totalTokens == 123)
    }

    @Test func testAnthropicUserRowsSumWithOverflowRejection() throws {
        let anthropic = try decodePlatformActivityFixture(.anthropic)
        #expect(anthropic.requests == 3)
        #expect(anthropic.totalTokens == 70)
        #expect(anthropic.spendUSD == Decimal(string: "3.75")!)

        let overflowJSON = Data("""
        {
          "data": {
            "covered_days": 2,
            "requested_days": 31,
            "status": "partial",
            "users": [
              { "requests": \(Int64.max), "input_tokens": 1, "output_tokens": 1, "spend_usd": "1.00" },
              { "requests": 1, "input_tokens": 1, "output_tokens": 1, "spend_usd": "1.00" }
            ]
          },
          "meta": {}
        }
        """.utf8)

        do {
            _ = try PlatformActivitySnapshot.decode(overflowJSON, platform: .anthropic)
            Issue.record("Expected Anthropic row aggregation to reject integer overflow")
        } catch let error as AIRClientError {
            #expect(error == .integerOverflow)
        }
    }

    @Test func testStateMatrixFromCoverageFields() throws {
        #expect(try decodePlatformActivityFixture(.cursor).state == .ready)
        #expect(try decodePlatformActivityFixture(.openai).state == .ready)
        #expect(try decodePlatformActivityFixture(.openaiCyber).state == .partial)
        #expect(try decodePlatformActivityFixture(.anthropic).state == .partial)
        #expect(try decodePlatformActivityFixture(.chatGPTEnterprise).state == .empty)
    }
}
