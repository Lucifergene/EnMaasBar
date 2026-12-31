import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

private struct RecordedRequest: Sendable {
    let url: URL
    let path: String
    let query: [String: String]
    let authorization: String?
    let cookie: String?
    let shouldHandleCookies: Bool
    let cachePolicy: URLRequest.CachePolicy
    let httpMethod: String?
}

private actor ScriptedTransport: HTTPTransport {
    private var queuedResponses: [HTTPResponse]
    private(set) var requests: [RecordedRequest] = []

    init(responses: [HTTPResponse]) {
        queuedResponses = responses
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }

        let recorded = RecordedRequest(
            url: request.url!,
            path: components?.path ?? request.url!.path,
            query: query,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            cookie: request.value(forHTTPHeaderField: "Cookie"),
            shouldHandleCookies: request.httpShouldHandleCookies,
            cachePolicy: request.cachePolicy,
            httpMethod: request.httpMethod
        )
        requests.append(recorded)

        guard !queuedResponses.isEmpty else {
            throw NSError(domain: "AIRClientTests", code: 1)
        }
        return queuedResponses.removeFirst()
    }
}

private actor DelayRecorder {
    private(set) var delays: [TimeInterval] = []

    func record(_ delay: TimeInterval) {
        delays.append(delay)
    }
}

private func httpDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
    return formatter.string(from: date)
}

private func utcDateString(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

private func identityData(username: String = "synthetic-user", role: String = "ic") -> Data {
    return Data("""
    {"data":{"username":"\(username)","level":"\(role)"},"meta":{}}
    """.utf8)
}

private func usageData(
    requests: Int64,
    spend: String,
    sync: String = "2026-12-31T00:00:00Z",
    saturateCounts: Bool = false
) -> Data {
    let inputTokens = saturateCounts ? requests : requests + 1
    let outputTokens = saturateCounts ? requests : requests + 2
    let totalTokens = saturateCounts ? requests : requests + 3
    let cacheReadTokens = saturateCounts ? requests : requests + 4
    let cacheWriteTokens = saturateCounts ? requests : requests + 5
    let reasoningTokens = saturateCounts ? requests : requests + 6

    return Data("""
    {
      "data": {
        "requests": \(requests),
        "input_tokens": \(inputTokens),
        "output_tokens": \(outputTokens),
        "total_tokens": \(totalTokens),
        "cache_read_tokens": \(cacheReadTokens),
        "cache_write_tokens": \(cacheWriteTokens),
        "reasoning_tokens": \(reasoningTokens),
        "estimated_spend_usd": "\(spend)",
        "reporting_mode": "informational",
        "cost_basis": "estimate",
        "included_in_overall_totals": false,
        "coverage_start": "2024-01-01T00:00:00Z",
        "complete_through": "2026-12-30",
        "partial_day_as_of": "2026-12-30T12:00:00Z",
        "last_successful_sync": "\(sync)",
        "status": "ready"
      },
      "meta": {}
    }
    """.utf8)
}

private func rowsData() -> Data {
    Data("""
    {
      "data": [
        {
          "model": "low-spend-model",
          "provider": "low-spend-provider",
          "requests": 1,
          "input_tokens": 2,
          "output_tokens": 3,
          "total_tokens": 4,
          "cache_read_tokens": 5,
          "cache_write_tokens": 6,
          "reasoning_tokens": 7,
          "estimated_spend_usd": "1.00",
          "active_users": 2
        },
        {
          "model": "high-spend-model",
          "provider": "high-spend-provider",
          "requests": 8,
          "input_tokens": 9,
          "output_tokens": 10,
          "total_tokens": 11,
          "cache_read_tokens": 12,
          "cache_write_tokens": 13,
          "reasoning_tokens": 14,
          "estimated_spend_usd": "3.00",
          "active_users": 4
        },
        {
          "model": "middle-spend-model",
          "provider": "middle-spend-provider",
          "requests": 15,
          "input_tokens": 16,
          "output_tokens": 17,
          "total_tokens": 18,
          "cache_read_tokens": 19,
          "cache_write_tokens": 20,
          "reasoning_tokens": 21,
          "estimated_spend_usd": "2.00",
          "active_users": 6
        }
      ]
    }
    """.utf8)
}

private func dailyData() -> Data {
    Data("""
    {
      "data": [
        {
          "day": "2026-12-29",
          "partial": false,
          "requests": 1,
          "input_tokens": 2,
          "output_tokens": 3,
          "total_tokens": 4,
          "cache_read_tokens": 5,
          "cache_write_tokens": 6,
          "reasoning_tokens": 7,
          "estimated_spend_usd": "1.00"
        },
        {
          "day": "2026-12-30",
          "partial": true,
          "requests": 8,
          "input_tokens": 9,
          "output_tokens": 10,
          "total_tokens": 11,
          "cache_read_tokens": 12,
          "cache_write_tokens": 13,
          "reasoning_tokens": 14,
          "estimated_spend_usd": "3.00"
        },
        {
          "day": "2026-12-28",
          "partial": false,
          "requests": 15,
          "input_tokens": 16,
          "output_tokens": 17,
          "total_tokens": 18,
          "cache_read_tokens": 19,
          "cache_write_tokens": 20,
          "reasoning_tokens": 21,
          "estimated_spend_usd": "2.00"
        }
      ]
    }
    """.utf8)
}

private func snapshotResponses(usage: [HTTPResponse], includeBreakdowns: Bool = true) -> [HTTPResponse] {
    var responses: [HTTPResponse] = [
        HTTPResponse(statusCode: 200, headers: [:], body: identityData())
    ]
    responses.append(contentsOf: usage)
    if includeBreakdowns {
        responses.append(contentsOf: [
            HTTPResponse(statusCode: 200, headers: [:], body: rowsData()),
            HTTPResponse(statusCode: 200, headers: [:], body: rowsData()),
            HTTPResponse(statusCode: 200, headers: [:], body: dailyData()),
        ])
    }
    return responses
}

struct AIRClientTests {
    @Test func snapshotUsesFixedOriginAndOnlyApprovedPaths() async throws {
        let now = utcDate(2026, 12, 31, hour: 12)
        let window = try UsageWindow(start: utcDate(2026, 12, 29), end: utcDate(2026, 12, 30), now: now)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 10, spend: "1.25"))]
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        let snapshot = try await client.snapshot(
            key: "synthetic-key",
            selection: .custom(window),
            now: now
        )
        let requests = await transport.requests

        #expect(requests.count == 5)
        #expect(
            requests.map(\.path).sorted() == [
                "/api/v1/ai/enmaas/daily",
                "/api/v1/ai/enmaas/models",
                "/api/v1/ai/enmaas/my-activity",
                "/api/v1/ai/enmaas/providers",
                "/api/v1/me"
            ]
        )
        for request in requests {
            #expect(request.url.scheme == "https")
            #expect(request.url.host == "synthetic-air.example.internal")
            #expect(request.authorization == "Bearer synthetic-key")
            #expect(request.cookie == nil)
            #expect(!request.shouldHandleCookies)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            #expect(request.httpMethod == "GET")
        }

        let activity = requests.first { $0.path == "/api/v1/ai/enmaas/my-activity" }!
        #expect(activity.query["start_date"] == "2026-12-29")
        #expect(activity.query["end_date"] == "2026-12-30")
        #expect(snapshot.identity.username == "synthetic-user")
        #expect(snapshot.identity.appliedRole == "ic")
        #expect(snapshot.window == window)
        #expect(snapshot.metrics.requests == 10)
        #expect(snapshot.metrics.estimatedSpendUSD == Decimal(string: "1.25")!)
    }

    @Test func breakdownRowsAreSortedByEstimatedSpend() async throws {
        let now = utcDate(2026, 12, 31)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 10, spend: "1.00"))]
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        let snapshot = try await client.snapshot(key: "synthetic-key", selection: .today, now: now)

        #expect(snapshot.modelRows.map(\.model) == ["high-spend-model", "middle-spend-model", "low-spend-model"])
        #expect(snapshot.providerRows.map(\.provider) == ["high-spend-provider", "middle-spend-provider", "low-spend-provider"])
        #expect(snapshot.dailyRows.map(\.day) == ["2026-12-30", "2026-12-28", "2026-12-29"])
    }

    @Test func historySplitsAggregatesAndSuppressesBreakdownsBeyondMaximumWindow() async throws {
        let now = utcDate(2026, 12, 31)
        let window = try UsageWindow(start: utcDate(2024, 1, 1), end: utcDate(2025, 12, 31), now: now)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [
                    HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 10, spend: "1.25")),
                    HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 5, spend: "2.50")),
                ],
                includeBreakdowns: false
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        let snapshot = try await client.snapshot(key: "synthetic-key", selection: .custom(window), now: now)
        let activityRequests = await transport.requests.filter { $0.path == "/api/v1/ai/enmaas/my-activity" }
        let historyWindows = try activityRequests.map { request in
            try UsageWindow(
                start: utcDateFromString(request.query["start_date"]!)!,
                end: utcDateFromString(request.query["end_date"]!)!,
                now: now
            )
        }

        #expect(historyWindows.map(\.inclusiveDayCount) == [730, 1])
        #expect(activityRequests[0].query["start_date"] == "2024-01-01")
        #expect(activityRequests[0].query["end_date"] == "2025-12-30")
        #expect(activityRequests[1].query["start_date"] == "2025-12-31")
        #expect(activityRequests[1].query["end_date"] == "2025-12-31")
        #expect(snapshot.metrics.requests == 15)
        #expect(snapshot.metrics.inputTokens == 17)
        #expect(snapshot.metrics.estimatedSpendUSD == Decimal(string: "3.75")!)
        #expect(snapshot.modelRows.isEmpty)
        #expect(snapshot.providerRows.isEmpty)
        #expect(snapshot.dailyRows.isEmpty)
        #expect((await transport.requests.count) == 3)
    }

    @Test func integerOverflowRejectsAggregation() async throws {
        let now = utcDate(2026, 12, 31)
        let window = try UsageWindow(start: utcDate(2024, 1, 1), end: utcDate(2025, 12, 31), now: now)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [
                    HTTPResponse(
                        statusCode: 200,
                        headers: [:],
                        body: usageData(requests: Int64.max, spend: "1.00", saturateCounts: true)
                    ),
                    HTTPResponse(
                        statusCode: 200,
                        headers: [:],
                        body: usageData(requests: 1, spend: "1.00", saturateCounts: true)
                    ),
                ],
                includeBreakdowns: false
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.integerOverflow) {
            _ = try await client.snapshot(key: "synthetic-key", selection: .custom(window), now: now)
        }
    }

    @Test func oneFailedHistoryChunkPublishesNothing() async throws {
        let now = utcDate(2026, 12, 31)
        let window = try UsageWindow(start: utcDate(2024, 1, 1), end: utcDate(2025, 12, 31), now: now)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [
                    HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 10, spend: "1.00")),
                    HTTPResponse(statusCode: 503, headers: [:], body: Data()),
                    HTTPResponse(statusCode: 503, headers: [:], body: Data()),
                    HTTPResponse(statusCode: 503, headers: [:], body: Data()),
                ],
                includeBreakdowns: false
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        do {
            _ = try await client.snapshot(key: "synthetic-key", selection: .custom(window), now: now)
            Issue.record("Expected a failed history chunk to reject the snapshot")
        } catch {
            #expect((await transport.requests.count) == 5)
        }
    }

    @Test func changedSyncMarkersDiscardMixedGenerationResult() async throws {
        let now = utcDate(2026, 12, 31)
        let window = try UsageWindow(start: utcDate(2024, 1, 1), end: utcDate(2025, 12, 31), now: now)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [
                    HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 10, spend: "1.00", sync: "2026-12-31T01:00:00Z")),
                    HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 5, spend: "2.00", sync: "2026-12-31T02:00:00Z")),
                ],
                includeBreakdowns: false
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.mixedSourceMetadata) {
            _ = try await client.snapshot(key: "synthetic-key", selection: .custom(window), now: now)
        }
    }

    @Test func dailyModelFilterIsForwarded() async throws {
        let now = utcDate(2026, 12, 31)
        let transport = ScriptedTransport(
            responses: snapshotResponses(
                usage: [HTTPResponse(statusCode: 200, headers: [:], body: usageData(requests: 1, spend: "1.00"))]
            )
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        _ = try await client.snapshot(
            key: "synthetic-key",
            selection: .today,
            now: now,
            dailyModelFilter: "synthetic-model"
        )
        let daily = await transport.requests.first { $0.path == "/api/v1/ai/enmaas/daily" }

        #expect(daily?.query["model"] == "synthetic-model")
    }

    @Test func rateLimitedRequestsUseThreeAttempts() async throws {
        let transport = ScriptedTransport(
            responses: [
                HTTPResponse(statusCode: 429, headers: [:], body: Data()),
                HTTPResponse(statusCode: 429, headers: [:], body: Data()),
                HTTPResponse(statusCode: 200, headers: [:], body: identityData()),
            ]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }
        let identity = try await client.identity(key: "synthetic-key")

        #expect(identity.username == "synthetic-user")
        #expect((await transport.requests.count) == 3)
    }

    @Test func serviceUnavailableRequestsUseThreeAttempts() async throws {
        let transport = ScriptedTransport(
            responses: [
                HTTPResponse(statusCode: 503, headers: [:], body: Data()),
                HTTPResponse(statusCode: 503, headers: [:], body: Data()),
                HTTPResponse(statusCode: 503, headers: [:], body: Data()),
            ]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.unexpectedStatusCode(503)) {
            _ = try await client.identity(key: "synthetic-key")
        }
        #expect((await transport.requests.count) == 3)
    }

    @Test func unauthorizedRequestsDoNotRetry() async throws {
        let transport = ScriptedTransport(
            responses: [HTTPResponse(statusCode: 401, headers: [:], body: Data())]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.unauthorized) {
            _ = try await client.identity(key: "synthetic-key")
        }
        #expect((await transport.requests.count) == 1)
    }

    @Test func forbiddenRequestsDoNotRetry() async throws {
        let transport = ScriptedTransport(
            responses: [HTTPResponse(statusCode: 403, headers: [:], body: Data())]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.forbidden) {
            _ = try await client.identity(key: "synthetic-key")
        }
        #expect((await transport.requests.count) == 1)
    }

    @Test func retryAfterDeltaIsHonored() async throws {
        let transport = ScriptedTransport(
            responses: [
                HTTPResponse(statusCode: 429, headers: ["Retry-After": "7"], body: Data()),
                HTTPResponse(statusCode: 200, headers: [:], body: identityData()),
            ]
        )
        let delays = DelayRecorder()
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { delay in
            await delays.record(delay)
        }

        _ = try await client.identity(key: "synthetic-key")

        #expect((await delays.delays) == [7])
    }

    @Test func retryAfterDateFormIsHonored() async throws {
        let retryAfterDate = Date().addingTimeInterval(8)
        let transport = ScriptedTransport(
            responses: [
                HTTPResponse(
                    statusCode: 429,
                    headers: ["Retry-After": httpDate(retryAfterDate)],
                    body: Data()
                ),
                HTTPResponse(statusCode: 200, headers: [:], body: identityData()),
            ]
        )
        let delays = DelayRecorder()
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { delay in
            await delays.record(delay)
        }

        _ = try await client.identity(key: "synthetic-key")
        let recorded = await delays.delays

        #expect(recorded.count == 1)
        if let delay = recorded.first {
            #expect(delay > 7)
            #expect(delay < 9)
        }
    }

    @Test func cancellationStopsRetryLoop() async throws {
        let transport = ScriptedTransport(
            responses: [HTTPResponse(statusCode: 429, headers: [:], body: Data())]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in
            throw CancellationError()
        }

        await #expect(throws: CancellationError.self) {
            _ = try await client.identity(key: "synthetic-key")
        }
        #expect((await transport.requests.count) == 1)
    }

    @Test func malformedResponsesAreRejected() async throws {
        let transport = ScriptedTransport(
            responses: [HTTPResponse(statusCode: 200, headers: [:], body: Data("{".utf8))]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.unexpectedResponse) {
            _ = try await client.identity(key: "synthetic-key")
        }
    }

    @Test func htmlResponsesAreRejected() async throws {
        let transport = ScriptedTransport(
            responses: [
                HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "text/html"],
                    body: Data("<!DOCTYPE html><html><body>sign in</body></html>".utf8)
                )
            ]
        )
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!) { _ in }

        await #expect(throws: AIRClientError.unexpectedResponse) {
            _ = try await client.identity(key: "synthetic-key")
        }
    }

    private func utcDateFromString(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}
