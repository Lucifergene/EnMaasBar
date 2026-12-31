import Foundation

public struct UsageMetrics: Equatable, Sendable, Decodable {
    public let requests: Int64
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let totalTokens: Int64
    public let cacheReadTokens: Int64
    public let cacheWriteTokens: Int64
    public let reasoningTokens: Int64
    public let estimatedSpendUSD: Decimal

    private enum CodingKeys: String, CodingKey {
        case requests
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case totalTokens = "total_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case reasoningTokens = "reasoning_tokens"
        case estimatedSpendUSD = "estimated_spend_usd"
    }

    public init(
        requests: Int64,
        inputTokens: Int64,
        outputTokens: Int64,
        totalTokens: Int64,
        cacheReadTokens: Int64,
        cacheWriteTokens: Int64,
        reasoningTokens: Int64,
        estimatedSpendUSD: Decimal
    ) {
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.reasoningTokens = reasoningTokens
        self.estimatedSpendUSD = estimatedSpendUSD
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requests = try container.decode(Int64.self, forKey: .requests)
        inputTokens = try container.decode(Int64.self, forKey: .inputTokens)
        outputTokens = try container.decode(Int64.self, forKey: .outputTokens)
        totalTokens = try container.decode(Int64.self, forKey: .totalTokens)
        cacheReadTokens = try container.decode(Int64.self, forKey: .cacheReadTokens)
        cacheWriteTokens = try container.decode(Int64.self, forKey: .cacheWriteTokens)
        reasoningTokens = try container.decode(Int64.self, forKey: .reasoningTokens)

        let spendString = try container.decode(String.self, forKey: .estimatedSpendUSD)
        guard let spend = Decimal(string: spendString), !spend.isNaN, spend >= 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .estimatedSpendUSD,
                in: container,
                debugDescription: "estimated_spend_usd must be a nonnegative decimal string"
            )
        }
        estimatedSpendUSD = spend

        let counts = [
            requests,
            inputTokens,
            outputTokens,
            totalTokens,
            cacheReadTokens,
            cacheWriteTokens,
            reasoningTokens,
        ]
        guard counts.allSatisfy({ $0 >= 0 }) else {
            throw DecodingError.dataCorruptedError(
                forKey: CodingKeys.requests,
                in: container,
                debugDescription: "usage counts must be nonnegative"
            )
        }
    }
}

public enum UsageSourceStatus: Equatable, Sendable, Decodable {
    case ready
    case partial
    case unavailable
    case running
    case error
    case unknown(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        switch rawValue {
        case "ready": self = .ready
        case "partial": self = .partial
        case "unavailable": self = .unavailable
        case "running": self = .running
        case "error": self = .error
        default: self = .unknown(rawValue)
        }
    }

    public var permitsNumericPublication: Bool {
        self == .ready || self == .partial
    }
}

public struct UsageSourceMetadata: Equatable, Sendable, Decodable {
    public let status: UsageSourceStatus
    public let coverageStart: Date?
    public let completeThrough: String?
    public let partialDayAsOf: Date?
    public let lastSuccessfulSync: Date?
    public let reportingMode: String?
    public let costBasis: String?
    public let includedInOverallTotals: Bool?

    private enum CodingKeys: String, CodingKey {
        case status
        case coverageStart = "coverage_start"
        case completeThrough = "complete_through"
        case partialDayAsOf = "partial_day_as_of"
        case lastSuccessfulSync = "last_successful_sync"
        case reportingMode = "reporting_mode"
        case costBasis = "cost_basis"
        case includedInOverallTotals = "included_in_overall_totals"
    }

    public init(
        status: UsageSourceStatus,
        coverageStart: Date?,
        completeThrough: String?,
        partialDayAsOf: Date?,
        lastSuccessfulSync: Date?,
        reportingMode: String?,
        costBasis: String?,
        includedInOverallTotals: Bool?
    ) {
        self.status = status
        self.coverageStart = coverageStart
        self.completeThrough = completeThrough
        self.partialDayAsOf = partialDayAsOf
        self.lastSuccessfulSync = lastSuccessfulSync
        self.reportingMode = reportingMode
        self.costBasis = costBasis
        self.includedInOverallTotals = includedInOverallTotals
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(UsageSourceStatus.self, forKey: .status)
        coverageStart = try container.decodeFlexibleDateIfPresent(forKey: .coverageStart)
        completeThrough = try container.decodeIfPresent(String.self, forKey: .completeThrough)
        partialDayAsOf = try container.decodeFlexibleDateIfPresent(forKey: .partialDayAsOf)
        lastSuccessfulSync = try container.decodeFlexibleDateIfPresent(forKey: .lastSuccessfulSync)
        reportingMode = try container.decodeIfPresent(String.self, forKey: .reportingMode)
        costBasis = try container.decodeIfPresent(String.self, forKey: .costBasis)
        includedInOverallTotals = try container.decodeIfPresent(Bool.self, forKey: .includedInOverallTotals)
    }

    public var supportsEstimateDisplay: Bool {
        reportingMode == "informational"
            && costBasis == "estimate"
            && includedInOverallTotals == false
    }
}

public struct PersonalUsageResponse: Equatable, Sendable, Decodable {
    public let metrics: UsageMetrics
    public let source: UsageSourceMetadata

    private enum CodingKeys: String, CodingKey {
        case data
    }

    public init(metrics: UsageMetrics, source: UsageSourceMetadata) {
        self.metrics = metrics
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let data = try container.decode(PersonalUsageData.self, forKey: .data)
        metrics = data.metrics
        source = data.source
    }

    public var canPublishNumbers: Bool {
        source.status.permitsNumericPublication
    }

    public var canDisplayEstimatedUSD: Bool {
        canPublishNumbers && source.supportsEstimateDisplay
    }
}

private struct PersonalUsageData: Decodable {
    let metrics: UsageMetrics
    let source: UsageSourceMetadata

    init(from decoder: Decoder) throws {
        metrics = try UsageMetrics(from: decoder)
        source = try UsageSourceMetadata(from: decoder)
    }
}

public struct ModelUsageRow: Equatable, Sendable, Decodable {
    public let model: String
    public let provider: String
    public let metrics: UsageMetrics
    public let activeUsers: Int64

    private enum CodingKeys: String, CodingKey {
        case model
        case provider
        case activeUsers = "active_users"
    }

    public init(model: String, provider: String, metrics: UsageMetrics, activeUsers: Int64) {
        self.model = model
        self.provider = provider
        self.metrics = metrics
        self.activeUsers = activeUsers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        model = try container.decode(String.self, forKey: .model)
        provider = try container.decode(String.self, forKey: .provider)
        activeUsers = try container.decode(Int64.self, forKey: .activeUsers)
        metrics = try UsageMetrics(from: decoder)
    }
}

public struct ProviderUsageRow: Equatable, Sendable, Decodable {
    public let provider: String
    public let metrics: UsageMetrics
    public let activeUsers: Int64

    private enum CodingKeys: String, CodingKey {
        case provider
        case activeUsers = "active_users"
    }

    public init(provider: String, metrics: UsageMetrics, activeUsers: Int64) {
        self.provider = provider
        self.metrics = metrics
        self.activeUsers = activeUsers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        provider = try container.decode(String.self, forKey: .provider)
        activeUsers = try container.decode(Int64.self, forKey: .activeUsers)
        metrics = try UsageMetrics(from: decoder)
    }
}

public struct DailyUsageRow: Equatable, Sendable, Decodable {
    public let day: String
    public let partial: Bool
    public let metrics: UsageMetrics

    private enum CodingKeys: String, CodingKey {
        case day
        case partial
    }

    public init(day: String, partial: Bool, metrics: UsageMetrics) {
        self.day = day
        self.partial = partial
        self.metrics = metrics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        day = try container.decode(String.self, forKey: .day)
        partial = try container.decode(Bool.self, forKey: .partial)
        metrics = try UsageMetrics(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleDateIfPresent(forKey key: Key) throws -> Date? {
        guard contains(key) else {
            return nil
        }
        return try decodeIfPresent(FlexibleDate.self, forKey: key)?.date
    }
}

private struct FlexibleDate: Decodable {
    let date: Date

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractionalFormatter.date(from: rawValue) {
            date = parsed
            return
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let parsed = formatter.date(from: rawValue) {
            date = parsed
            return
        }

        if let parsed = Self.parseDateOnly(rawValue) {
            date = parsed
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unsupported timestamp format"
        )
    }

    private static func parseDateOnly(_ rawValue: String) -> Date? {
        let components = rawValue.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1]),
              let day = Int(components[2])
        else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}
