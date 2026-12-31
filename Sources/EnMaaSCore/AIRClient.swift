import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AIRClientError: Error, Equatable, Sendable {
    case originNotConfigured
    case invalidOrigin
    case unauthorized
    case forbidden
    case unexpectedStatusCode(Int)
    case unexpectedResponse
    case sourceUnavailable
    case integerOverflow
    case mixedSourceMetadata
}

public struct AIRIdentity: Decodable, Equatable, Sendable {
    public let username: String
    public let appliedRole: String
    public let platformFlags: [UsagePlatform: Bool]

    private enum CodingKeys: String, CodingKey {
        case data
        case username
        case role
        case appliedRole = "applied_role"
        case level
    }

    private struct PlatformFlagKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(username: String, appliedRole: String, platformFlags: [UsagePlatform: Bool] = [:]) {
        self.username = username
        self.appliedRole = appliedRole
        self.platformFlags = platformFlags
    }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: CodingKeys.self)
        let container = root.contains(.data)
            ? try root.nestedContainer(keyedBy: CodingKeys.self, forKey: .data)
            : root
        username = try container.decode(String.self, forKey: .username)
        if let role = try container.decodeIfPresent(String.self, forKey: .level) {
            appliedRole = role
        } else if let role = try container.decodeIfPresent(String.self, forKey: .role) {
            appliedRole = role
        } else {
            appliedRole = try container.decode(String.self, forKey: .appliedRole)
        }
        let flags = root.contains(.data)
            ? try root.nestedContainer(keyedBy: PlatformFlagKey.self, forKey: .data)
            : try decoder.container(keyedBy: PlatformFlagKey.self)
        platformFlags = UsagePlatform.allCases.reduce(into: [:]) { result, platform in
            let name = platform.rawValue.replacingOccurrences(of: "-", with: "_")
            let key = PlatformFlagKey(stringValue: "\(name)_enabled")
            result[platform] = try? flags.decode(Bool.self, forKey: key)
        }
    }
}

public struct UsageSnapshot: Equatable, Sendable {
    public let identity: AIRIdentity
    public let window: UsageWindow
    public let report: PersonalUsageResponse
    public let metrics: UsageMetrics
    public let modelRows: [ModelUsageRow]
    public let providerRows: [ProviderUsageRow]
    public let dailyRows: [DailyUsageRow]
    public let source: UsageSourceMetadata
    public let refreshedAt: Date

    public init(
        identity: AIRIdentity,
        window: UsageWindow,
        report: PersonalUsageResponse,
        metrics: UsageMetrics,
        modelRows: [ModelUsageRow],
        providerRows: [ProviderUsageRow],
        dailyRows: [DailyUsageRow],
        source: UsageSourceMetadata,
        refreshedAt: Date
    ) {
        self.identity = identity
        self.window = window
        self.report = report
        self.metrics = metrics
        self.modelRows = modelRows
        self.providerRows = providerRows
        self.dailyRows = dailyRows
        self.source = source
        self.refreshedAt = refreshedAt
    }
}

public protocol AIRReporting: Sendable {
    func identity(key: String) async throws -> AIRIdentity
    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot
}

extension AIRReporting {
    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date,
        identity: AIRIdentity
    ) async throws -> UsageSnapshot {
        try await snapshot(key: key, selection: selection, now: now)
    }
}

public struct AIRClient: AIROverviewReporting {
    private static let maximumInclusiveDays = 730

    private let transport: HTTPTransport
    private let retryDelay: @Sendable (TimeInterval) async throws -> Void
    private let originConfiguration: AIROriginConfiguration?
    private let validateOrigin: @Sendable () throws -> Void

    package var resolvedOriginConfiguration: AIROriginConfiguration? { originConfiguration }

    public init(transport: HTTPTransport) {
        self.init(
            transport: transport,
            retryDelay: AIRClient.defaultRetryDelay,
            originConfiguration: .placeholder
        )
    }

    public init(
        transport: HTTPTransport,
        origin: URL,
        retryDelay: @escaping @Sendable (TimeInterval) async throws -> Void
    ) {
        self.init(
            transport: transport,
            retryDelay: retryDelay,
            originConfiguration: AIROriginResolver.explicitConfiguration(origin)
        )
    }

    public init(transport: HTTPTransport, origin: URL) {
        self.init(transport: transport, origin: origin, retryDelay: AIRClient.defaultRetryDelay)
    }

    public init(
        transport: HTTPTransport,
        retryDelay: @escaping @Sendable (TimeInterval) async throws -> Void
    ) {
        self.init(
            transport: transport,
            retryDelay: retryDelay,
            originConfiguration: .placeholder
        )
    }

    init(
        transport: HTTPTransport,
        retryDelay: @escaping @Sendable (TimeInterval) async throws -> Void = AIRClient.defaultRetryDelay,
        originConfiguration: AIROriginConfiguration?,
        validateOrigin: @escaping @Sendable () throws -> Void = {}
    ) {
        self.transport = transport
        self.retryDelay = retryDelay
        self.originConfiguration = originConfiguration
        self.validateOrigin = validateOrigin
    }

    public func identity(key: String) async throws -> AIRIdentity {
        let response = try await perform(request(path: "/api/v1/me", query: [:], key: key))
        return try decode(AIRIdentity.self, from: response)
    }

    public func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot {
        let identity = try await identity(key: key)
        return try await snapshot(
            key: key,
            selection: selection,
            now: now,
            identity: identity
        )
    }

    public func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date,
        identity: AIRIdentity
    ) async throws -> UsageSnapshot {
        try await snapshot(
            key: key,
            selection: selection,
            now: now,
            dailyModelFilter: nil,
            identity: identity
        )
    }

    public func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date,
        dailyModelFilter: String?
    ) async throws -> UsageSnapshot {
        let identity = try await identity(key: key)
        return try await snapshot(
            key: key,
            selection: selection,
            now: now,
            dailyModelFilter: dailyModelFilter,
            identity: identity
        )
    }

    public func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date,
        dailyModelFilter: String?,
        identity: AIRIdentity
    ) async throws -> UsageSnapshot {
        let window = try selection.window(now: now)
        let historyWindows = window.split(maxInclusiveDays: Self.maximumInclusiveDays)
        var usageResponses: [PersonalUsageResponse] = []

        for historyWindow in historyWindows {
            let response = try await perform(
                try request(
                    path: "/api/v1/ai/enmaas/my-activity",
                    query: [
                        "start_date": utcDateString(historyWindow.start),
                        "end_date": utcDateString(historyWindow.end),
                    ],
                    key: key
                )
            )
            let usage = try decode(PersonalUsageResponse.self, from: response)
            guard usage.canPublishNumbers else {
                throw AIRClientError.sourceUnavailable
            }
            guard usageResponses.first.map({ $0.source == usage.source }) ?? true else {
                throw AIRClientError.mixedSourceMetadata
            }
            usageResponses.append(usage)
        }

        guard let firstResponse = usageResponses.first else {
            throw AIRClientError.unexpectedResponse
        }
        let zeroMetrics = UsageMetrics(
            requests: 0,
            inputTokens: 0,
            outputTokens: 0,
            totalTokens: 0,
            cacheReadTokens: 0,
            cacheWriteTokens: 0,
            reasoningTokens: 0,
            estimatedSpendUSD: 0
        )
        let aggregatedMetrics = try usageResponses.map(\.metrics).reduce(into: zeroMetrics) { result, next in
            result = try result.adding(next)
        }
        let aggregatedReport = PersonalUsageResponse(
            metrics: aggregatedMetrics,
            source: firstResponse.source
        )

        var modelRows: [ModelUsageRow] = []
        var providerRows: [ProviderUsageRow] = []
        var dailyRows: [DailyUsageRow] = []
        if window.inclusiveDayCount <= Self.maximumInclusiveDays {
            let query = [
                "start_date": utcDateString(window.start),
                "end_date": utcDateString(window.end),
            ]

            let modelResponse = try await perform(
            try request(path: "/api/v1/ai/enmaas/models", query: query, key: key)
            )
            modelRows = try decode(ModelUsageResponse.self, from: modelResponse).data
                .sorted {
                    $0.metrics.estimatedSpendUSD > $1.metrics.estimatedSpendUSD
                }

            let providerResponse = try await perform(
            try request(path: "/api/v1/ai/enmaas/providers", query: query, key: key)
            )
            providerRows = try decode(ProviderUsageResponse.self, from: providerResponse).data
                .sorted {
                    $0.metrics.estimatedSpendUSD > $1.metrics.estimatedSpendUSD
                }

            var dailyQuery = query
            if let dailyModelFilter {
                dailyQuery["model"] = dailyModelFilter
            }
            let dailyResponse = try await perform(
            try request(path: "/api/v1/ai/enmaas/daily", query: dailyQuery, key: key)
            )
            dailyRows = try decode(DailyUsageResponse.self, from: dailyResponse).data
                .sorted {
                    $0.metrics.estimatedSpendUSD > $1.metrics.estimatedSpendUSD
                }
        }

        return UsageSnapshot(
            identity: identity,
            window: window,
            report: aggregatedReport,
            metrics: aggregatedMetrics,
            modelRows: modelRows,
            providerRows: providerRows,
            dailyRows: dailyRows,
            source: firstResponse.source,
            refreshedAt: now
        )
    }

    private static func defaultRetryDelay(_ delay: TimeInterval) async throws -> Void {
        let nanoseconds = UInt64(max(0, delay) * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoseconds)
    }

    func perform(_ request: URLRequest) async throws -> HTTPResponse {
        for attempt in 0..<3 {
            try Task.checkCancellation()
            try validateOrigin()
            do {
                let response = try await transport.send(request)

                if response.statusCode == 401 {
                    throw AIRClientError.unauthorized
                }
                if response.statusCode == 403 {
                    throw AIRClientError.forbidden
                }
                if response.statusCode == 429 || response.statusCode == 503 {
                    if attempt == 2 {
                        throw AIRClientError.unexpectedStatusCode(response.statusCode)
                    }
                    let delay = retryDelay(for: response, attempt: attempt)
                    try await retryDelay(delay)
                    continue
                }
                guard (200..<300).contains(response.statusCode) else {
                    throw AIRClientError.unexpectedStatusCode(response.statusCode)
                }

                return response
            } catch let error as AIRClientError {
                throw error
            } catch HTTPTransportError.transientNetwork where attempt < 2 {
                try await retryDelay(backoffDelay(attempt: attempt))
            } catch let error as HTTPTransportError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AIRClientError.unexpectedResponse
            }
        }

        throw AIRClientError.unexpectedResponse
    }

    private func retryDelay(for response: HTTPResponse, attempt: Int) -> TimeInterval {
        let defaultDelay = backoffDelay(attempt: attempt)
        guard let rawValue = response.headers["retry-after"] else {
            return defaultDelay
        }

        if let seconds = TimeInterval(rawValue), seconds >= 0 {
            return min(300, max(defaultDelay, seconds))
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        if let date = formatter.date(from: rawValue) {
            let parsedDelay = date.timeIntervalSinceNow
            if parsedDelay > 0 {
                return min(300, max(defaultDelay, parsedDelay))
            }
        }

        return defaultDelay
    }

    private func backoffDelay(attempt: Int) -> TimeInterval {
        TimeInterval(1 << attempt)
    }

    func request(path: String, query: [String: String], key: String) throws -> URLRequest {
        guard let originConfiguration else { throw AIRClientError.invalidOrigin }
        guard !originConfiguration.isPlaceholder else { throw AIRClientError.originNotConfigured }
        try validateOrigin()
        let key = try ReportingCredential.validate(key)
        var components = URLComponents(
            url: originConfiguration.origin,
            resolvingAgainstBaseURL: false
        )!
        components.path = path
        if !query.isEmpty {
            components.queryItems = query
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        return request
    }

    func decode<T: Decodable>(_ type: T.Type, from response: HTTPResponse) throws -> T {
        let contentType = response.headers["content-type"]?.lowercased() ?? ""
        let bodyPrefix = String(decoding: response.body.prefix(64), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard !contentType.contains("text/html"),
              !bodyPrefix.hasPrefix("<!doctype html"),
              !bodyPrefix.hasPrefix("<html")
        else {
            throw AIRClientError.unexpectedResponse
        }

        do {
            return try JSONDecoder().decode(T.self, from: response.body)
        } catch {
            throw AIRClientError.unexpectedResponse
        }
    }

    private func utcDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private extension UsageMetrics {
    func adding(_ other: UsageMetrics) throws -> UsageMetrics {
        var requestsOverflow = false
        var inputTokensOverflow = false
        var outputTokensOverflow = false
        var totalTokensOverflow = false
        var cacheReadTokensOverflow = false
        var cacheWriteTokensOverflow = false
        var reasoningTokensOverflow = false

        var requests = requests
        var inputTokens = inputTokens
        var outputTokens = outputTokens
        var totalTokens = totalTokens
        var cacheReadTokens = cacheReadTokens
        var cacheWriteTokens = cacheWriteTokens
        var reasoningTokens = reasoningTokens

        (requests, requestsOverflow) = requests.addingReportingOverflow(other.requests)
        (inputTokens, inputTokensOverflow) = inputTokens.addingReportingOverflow(other.inputTokens)
        (outputTokens, outputTokensOverflow) = outputTokens.addingReportingOverflow(other.outputTokens)
        (totalTokens, totalTokensOverflow) = totalTokens.addingReportingOverflow(other.totalTokens)
        (cacheReadTokens, cacheReadTokensOverflow) = cacheReadTokens.addingReportingOverflow(other.cacheReadTokens)
        (cacheWriteTokens, cacheWriteTokensOverflow) = cacheWriteTokens.addingReportingOverflow(other.cacheWriteTokens)
        (reasoningTokens, reasoningTokensOverflow) = reasoningTokens.addingReportingOverflow(other.reasoningTokens)

        guard !requestsOverflow,
              !inputTokensOverflow,
              !outputTokensOverflow,
              !totalTokensOverflow,
              !cacheReadTokensOverflow,
              !cacheWriteTokensOverflow,
              !reasoningTokensOverflow,
              requests >= 0,
              inputTokens >= 0,
              outputTokens >= 0,
              totalTokens >= 0,
              cacheReadTokens >= 0,
              cacheWriteTokens >= 0,
              reasoningTokens >= 0
        else {
            throw AIRClientError.integerOverflow
        }

        return UsageMetrics(
            requests: requests,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            totalTokens: totalTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            reasoningTokens: reasoningTokens,
            estimatedSpendUSD: estimatedSpendUSD + other.estimatedSpendUSD
        )
    }
}

private struct ModelUsageResponse: Decodable {
    let data: [ModelUsageRow]
}

private struct ProviderUsageResponse: Decodable {
    let data: [ProviderUsageRow]
}

private struct DailyUsageResponse: Decodable {
    let data: [DailyUsageRow]
}
