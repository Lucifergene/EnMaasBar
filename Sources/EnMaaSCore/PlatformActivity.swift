import Foundation

// Live AIR field names observed on 2026-12-31 (names only, never values):
// cursor: data.cyber_spend, data.cyber_tokens, data.cyber_data_available,
// data.enterprise_spend, data.cursor_summary.total_spend,
// data.cursor_summary.days_with_usage, data.cursor_summary.avg_daily_spend,
// data.cursor_summary.primary_model, data.vertex_summary.*,
// data.openai_summary.*, data.suggested_limit.*, data.total_spend,
// data.budget_remaining, data.cursor_daily[].day, data.cursor_daily[].spend,
// data.vertex_daily[].day, data.vertex_daily[].spend,
// data.openai_daily[].day, data.openai_daily[].spend,
// data.included_platforms[], meta.user, meta.role, meta.generated_at.
// openai: data.days[], data.total_requests, data.total_input_tokens,
// data.total_output_tokens, data.days_with_data, data.spend_cents,
// meta.user, meta.role, meta.generated_at.
// chatgpt-enterprise and openai-cyber: data.platform, data.start_date,
// data.end_date, data.coverage, data.complete_through,
// data.last_successful_sync_at, data.charge_source,
// data.usage_charge_definition, data.usage_charge_native_usd_definition,
// data.usage_charge_estimated_usd_definition; chatgpt-enterprise also has
// data.days[].day, active_users, chats, messages,
// uncached_text_input_tokens, cached_text_input_tokens, text_output_tokens,
// text_total_tokens, usage_charge_native_usd, and
// usage_charge_effective_usd.
// anthropic: data.users[], data.covered_days, data.requested_days,
// data.status, data.last_successful_sync, meta.user, meta.role,
// meta.generated_at. The live users array was empty, so the synthetic row
// contract used here is user, requests, input_tokens, output_tokens, and
// spend_usd.

public enum UsagePlatform: String, CaseIterable, Sendable {
    case cursor
    case openai
    case chatGPTEnterprise = "chatgpt-enterprise"
    case openaiCyber = "openai-cyber"
    case anthropic

    var costBasis: CostBasis {
        switch self {
        case .cursor, .anthropic: .reportedCost
        case .openai, .chatGPTEnterprise, .openaiCyber: .reportedUsageCharges
        }
    }
}

public enum CostBasis: String, Sendable {
    case estimated
    case reportedUsageCharges = "reported_usage_charges"
    case reportedCost = "reported_cost"
}

public struct PlatformPeriod: Equatable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

public enum PlatformDataState: Equatable, Sendable {
    case disabled
    case empty
    case failed(String)
    case partial
    case ready
}

public struct CoverageMetadata: Equatable, Sendable {
    public let coverage: String?
    public let completeThrough: String?
    public let lastSuccessfulSyncAt: Date?
    public let coveredDays: Int?
    public let requestedDays: Int?
    public let status: String?
    public let dataAvailable: Bool?

    public init(
        coverage: String?,
        completeThrough: String?,
        lastSuccessfulSyncAt: Date?,
        coveredDays: Int?,
        requestedDays: Int?,
        status: String?,
        dataAvailable: Bool?
    ) {
        self.coverage = coverage
        self.completeThrough = completeThrough
        self.lastSuccessfulSyncAt = lastSuccessfulSyncAt
        self.coveredDays = coveredDays
        self.requestedDays = requestedDays
        self.status = status
        self.dataAvailable = dataAvailable
    }
}

public struct PlatformActivitySnapshot: Equatable, Sendable {
    public let platform: UsagePlatform
    public let period: PlatformPeriod?
    public let spendUSD: Decimal?
    public let requests: Int64?
    public let totalTokens: Int64?
    public let daysWithUsage: Int?
    public let primaryModel: String?
    public let coverage: CoverageMetadata?
    public let costBasis: CostBasis
    public let state: PlatformDataState

    public init(
        platform: UsagePlatform,
        period: PlatformPeriod?,
        spendUSD: Decimal?,
        requests: Int64?,
        totalTokens: Int64?,
        daysWithUsage: Int?,
        primaryModel: String?,
        coverage: CoverageMetadata?,
        costBasis: CostBasis,
        state: PlatformDataState
    ) {
        self.platform = platform
        self.period = period
        self.spendUSD = spendUSD
        self.requests = requests
        self.totalTokens = totalTokens
        self.daysWithUsage = daysWithUsage
        self.primaryModel = primaryModel
        self.coverage = coverage
        self.costBasis = costBasis
        self.state = state
    }

    static func decode(_ data: Data, platform: UsagePlatform) throws -> PlatformActivitySnapshot {
        let decoder = JSONDecoder()
        switch platform {
        case .cursor:
            return try decoder
                .decode(PlatformActivityEnvelope<CursorActivityData>.self, from: data)
                .data.snapshot()
        case .openai:
            return try decoder
                .decode(PlatformActivityEnvelope<OpenAIActivityData>.self, from: data)
                .data.snapshot()
        case .chatGPTEnterprise:
            return try decoder
                .decode(PlatformActivityEnvelope<ChatGPTEnterpriseActivityData>.self, from: data)
                .data.snapshot()
        case .openaiCyber:
            return try decoder
                .decode(PlatformActivityEnvelope<OpenAICyberActivityData>.self, from: data)
                .data.snapshot()
        case .anthropic:
            return try decoder
                .decode(PlatformActivityEnvelope<AnthropicActivityData>.self, from: data)
                .data.snapshot()
        }
    }
}

struct PlatformActivityEnvelope<Content: Decodable>: Decodable {
    let data: Content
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

        let dateOnlyFormatter = DateFormatter()
        dateOnlyFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateOnlyFormatter.timeZone = TimeZone(identifier: "UTC")
        dateOnlyFormatter.dateFormat = "yyyy-MM-dd"
        if let parsed = dateOnlyFormatter.date(from: rawValue) {
            date = parsed
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected an ISO-8601 timestamp or YYYY-MM-DD date"
        )
    }
}

private struct FlexibleDecimal: Decodable {
    let value: Decimal

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let rawValue = try? container.decode(String.self) {
            guard let parsed = Decimal(
                string: rawValue,
                locale: Locale(identifier: "en_US_POSIX")
            ), !parsed.isNaN, parsed >= 0 else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected a nonnegative exact decimal string"
                )
            }
            value = parsed
            return
        }

        if let rawValue = try? container.decode(Int64.self) {
            guard rawValue >= 0 else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected a nonnegative integer decimal value"
                )
            }
            value = Decimal(rawValue)
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Decimal values must be strings or integers to avoid binary floating point"
        )
    }
}

private struct FlexibleCoverage: Decodable {
    let rawValue: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let complete = try? container.decode(Bool.self) {
            rawValue = complete ? "complete" : "partial"
            return
        }
        rawValue = try container.decode(String.self)
    }
}

private struct CursorSummary: Decodable {
    let totalSpend: FlexibleDecimal?
    let daysWithUsage: Int?
    let primaryModel: String?

    private enum CodingKeys: String, CodingKey {
        case totalSpend = "total_spend"
        case daysWithUsage = "days_with_usage"
        case primaryModel = "primary_model"
    }
}

private struct CursorDailyRow: Decodable {
    let day: FlexibleDate
}

struct CursorActivityData: Decodable {
    private let cyberSpend: FlexibleDecimal?
    private let cyberTokens: Int64?
    private let cyberDataAvailable: Bool?
    private let enterpriseSpend: FlexibleDecimal?
    private let cursorSummary: CursorSummary?
    private let cursorDaily: [CursorDailyRow]?

    private enum CodingKeys: String, CodingKey {
        case cyberSpend = "cyber_spend"
        case cyberTokens = "cyber_tokens"
        case cyberDataAvailable = "cyber_data_available"
        case enterpriseSpend = "enterprise_spend"
        case cursorSummary = "cursor_summary"
        case cursorDaily = "cursor_daily"
    }

    func snapshot() throws -> PlatformActivitySnapshot {
        // Cursor-proper, Cyber, and Enterprise are separate additive
        // contributions. The endpoint-wide total_spend is ignored because it
        // includes other summaries and would double-count those contributions.
        let spend = PlatformActivitySnapshot.sum([
            cursorSummary?.totalSpend?.value,
            cyberSpend?.value,
            enterpriseSpend?.value,
        ])
        let daysWithUsage = cursorSummary?.daysWithUsage
        let hasUsage = (spend ?? 0) > 0
            || (cyberTokens ?? 0) > 0
            || (daysWithUsage ?? 0) > 0

        return PlatformActivitySnapshot(
            platform: .cursor,
            period: PlatformActivitySnapshot.period(from: (cursorDaily ?? []).map(\.day.date)),
            spendUSD: spend,
            requests: nil,
            totalTokens: cyberTokens,
            daysWithUsage: daysWithUsage,
            primaryModel: cursorSummary?.primaryModel,
            coverage: CoverageMetadata(
                coverage: nil,
                completeThrough: nil,
                lastSuccessfulSyncAt: nil,
                coveredDays: nil,
                requestedDays: nil,
                status: nil,
                dataAvailable: cyberDataAvailable
            ),
            costBasis: UsagePlatform.cursor.costBasis,
            state: PlatformActivitySnapshot.state(
                coverage: nil,
                status: nil,
                coveredDays: nil,
                requestedDays: nil,
                dataAvailable: cyberDataAvailable,
                hasUsage: hasUsage
            )
        )
    }
}

private struct OpenAIDailyRow: Decodable {
    let day: FlexibleDate
}

struct OpenAIActivityData: Decodable {
    private let totalRequests: Int64?
    private let totalInputTokens: Int64?
    private let totalOutputTokens: Int64?
    private let daysWithData: Int?
    private let spendCents: Int64?
    private let days: [OpenAIDailyRow]?

    private enum CodingKeys: String, CodingKey {
        case totalRequests = "total_requests"
        case totalInputTokens = "total_input_tokens"
        case totalOutputTokens = "total_output_tokens"
        case daysWithData = "days_with_data"
        case spendCents = "spend_cents"
        case days
    }

    func snapshot() throws -> PlatformActivitySnapshot {
        let totalTokens = try PlatformActivitySnapshot.checkedSum([
            totalInputTokens,
            totalOutputTokens,
        ])
        let spend = spendCents.map { Decimal($0) / 100 }
        let hasUsage = (totalRequests ?? 0) > 0
            || (totalTokens ?? 0) > 0
            || (daysWithData ?? 0) > 0

        return PlatformActivitySnapshot(
            platform: .openai,
            period: PlatformActivitySnapshot.period(from: (days ?? []).map(\.day.date)),
            spendUSD: spend,
            requests: totalRequests,
            totalTokens: totalTokens,
            daysWithUsage: daysWithData,
            primaryModel: nil,
            coverage: CoverageMetadata(
                coverage: nil,
                completeThrough: nil,
                lastSuccessfulSyncAt: nil,
                coveredDays: daysWithData,
                requestedDays: days?.count,
                status: nil,
                dataAvailable: nil
            ),
            costBasis: UsagePlatform.openai.costBasis,
            state: PlatformActivitySnapshot.state(
                coverage: nil,
                status: nil,
                coveredDays: daysWithData,
                requestedDays: days?.count,
                dataAvailable: nil,
                hasUsage: hasUsage
            )
        )
    }
}

private struct ChatGPTEnterpriseDay: Decodable {
    let day: FlexibleDate?
    let messages: Int64?
    let textTotalTokens: Int64?
    let usageChargeEffectiveUSD: FlexibleDecimal?

    private enum CodingKeys: String, CodingKey {
        case day
        case messages
        case textTotalTokens = "text_total_tokens"
        case usageChargeEffectiveUSD = "usage_charge_effective_usd"
    }
}

struct ChatGPTEnterpriseActivityData: Decodable {
    private let startDate: FlexibleDate?
    private let endDate: FlexibleDate?
    private let coverage: FlexibleCoverage?
    private let completeThrough: String?
    private let lastSuccessfulSyncAt: FlexibleDate?
    private let days: [ChatGPTEnterpriseDay]?

    private enum CodingKeys: String, CodingKey {
        case startDate = "start_date"
        case endDate = "end_date"
        case coverage
        case completeThrough = "complete_through"
        case lastSuccessfulSyncAt = "last_successful_sync_at"
        case days
    }

    func snapshot() throws -> PlatformActivitySnapshot {
        let requests = try PlatformActivitySnapshot.checkedSum((days ?? []).map(\.messages))
        let totalTokens = try PlatformActivitySnapshot.checkedSum((days ?? []).map(\.textTotalTokens))
        let spend = PlatformActivitySnapshot.sum((days ?? []).map(\.usageChargeEffectiveUSD?.value))
        let period = PlatformActivitySnapshot.period(from: [startDate?.date, endDate?.date])
        let hasUsage = (requests ?? 0) > 0
            || (totalTokens ?? 0) > 0
            || (spend ?? 0) > 0
            || !(days ?? []).isEmpty

        return PlatformActivitySnapshot(
            platform: .chatGPTEnterprise,
            period: period,
            spendUSD: spend,
            requests: requests,
            totalTokens: totalTokens,
            daysWithUsage: days?.count,
            primaryModel: nil,
            coverage: CoverageMetadata(
                coverage: coverage?.rawValue,
                completeThrough: completeThrough,
                lastSuccessfulSyncAt: lastSuccessfulSyncAt?.date,
                coveredDays: days?.count,
                requestedDays: nil,
                status: nil,
                dataAvailable: nil
            ),
            costBasis: UsagePlatform.chatGPTEnterprise.costBasis,
            state: PlatformActivitySnapshot.state(
                coverage: coverage?.rawValue,
                status: nil,
                coveredDays: days?.count,
                requestedDays: nil,
                dataAvailable: nil,
                hasUsage: hasUsage
            )
        )
    }
}

struct OpenAICyberActivityData: Decodable {
    private let startDate: FlexibleDate?
    private let endDate: FlexibleDate?
    private let coverage: FlexibleCoverage?
    private let completeThrough: String?
    private let lastSuccessfulSyncAt: FlexibleDate?

    private enum CodingKeys: String, CodingKey {
        case startDate = "start_date"
        case endDate = "end_date"
        case coverage
        case completeThrough = "complete_through"
        case lastSuccessfulSyncAt = "last_successful_sync_at"
    }

    func snapshot() throws -> PlatformActivitySnapshot {
        PlatformActivitySnapshot(
            platform: .openaiCyber,
            period: PlatformActivitySnapshot.period(from: [startDate?.date, endDate?.date]),
            spendUSD: nil,
            requests: nil,
            totalTokens: nil,
            daysWithUsage: nil,
            primaryModel: nil,
            coverage: CoverageMetadata(
                coverage: coverage?.rawValue,
                completeThrough: completeThrough,
                lastSuccessfulSyncAt: lastSuccessfulSyncAt?.date,
                coveredDays: nil,
                requestedDays: nil,
                status: nil,
                dataAvailable: nil
            ),
            costBasis: UsagePlatform.openaiCyber.costBasis,
            state: PlatformActivitySnapshot.state(
                coverage: coverage?.rawValue,
                status: nil,
                coveredDays: nil,
                requestedDays: nil,
                dataAvailable: nil,
                hasUsage: false
            )
        )
    }
}

private struct AnthropicUserRow: Decodable {
    let requests: Int64?
    let inputTokens: Int64?
    let outputTokens: Int64?
    let spendUSD: FlexibleDecimal?

    private enum CodingKeys: String, CodingKey {
        case requests
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case spendUSD = "spend_usd"
    }
}

struct AnthropicActivityData: Decodable {
    private let coveredDays: Int?
    private let requestedDays: Int?
    private let status: String?
    private let lastSuccessfulSync: FlexibleDate?
    private let users: [AnthropicUserRow]?

    private enum CodingKeys: String, CodingKey {
        case coveredDays = "covered_days"
        case requestedDays = "requested_days"
        case status
        case lastSuccessfulSync = "last_successful_sync"
        case users
    }

    func snapshot() throws -> PlatformActivitySnapshot {
        let requests = try PlatformActivitySnapshot.checkedSum((users ?? []).map(\.requests))
        let inputTokens = try PlatformActivitySnapshot.checkedSum((users ?? []).map(\.inputTokens))
        let outputTokens = try PlatformActivitySnapshot.checkedSum((users ?? []).map(\.outputTokens))
        let totalTokens = try PlatformActivitySnapshot.checkedSum([inputTokens, outputTokens])
        let spend = PlatformActivitySnapshot.sum((users ?? []).map(\.spendUSD?.value))
        let hasUsage = (requests ?? 0) > 0
            || (totalTokens ?? 0) > 0
            || (spend ?? 0) > 0
            || (coveredDays ?? 0) > 0

        return PlatformActivitySnapshot(
            platform: .anthropic,
            period: nil,
            spendUSD: spend,
            requests: requests,
            totalTokens: totalTokens,
            daysWithUsage: coveredDays,
            primaryModel: nil,
            coverage: CoverageMetadata(
                coverage: nil,
                completeThrough: nil,
                lastSuccessfulSyncAt: lastSuccessfulSync?.date,
                coveredDays: coveredDays,
                requestedDays: requestedDays,
                status: status,
                dataAvailable: nil
            ),
            costBasis: UsagePlatform.anthropic.costBasis,
            state: PlatformActivitySnapshot.state(
                coverage: nil,
                status: status,
                coveredDays: coveredDays,
                requestedDays: requestedDays,
                dataAvailable: nil,
                hasUsage: hasUsage
            )
        )
    }
}

private extension PlatformActivitySnapshot {
    static func period(from dates: [Date?]) -> PlatformPeriod? {
        let sortedDates = dates.compactMap(\.self).sorted()
        guard let start = sortedDates.first, let end = sortedDates.last else {
            return nil
        }
        return PlatformPeriod(start: start, end: end)
    }

    static func sum(_ values: [Decimal?]) -> Decimal? {
        let nonNilValues = values.compactMap(\.self)
        guard !nonNilValues.isEmpty else {
            return nil
        }
        return nonNilValues.reduce(Decimal(0), +)
    }

    static func checkedSum(_ values: [Int64?]) throws -> Int64? {
        let nonNilValues = values.compactMap(\.self)
        guard !nonNilValues.isEmpty else {
            return nil
        }
        guard nonNilValues.allSatisfy({ $0 >= 0 }) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: [],
                    debugDescription: "usage counts must be nonnegative"
                )
            )
        }

        var total = Int64(0)
        for value in nonNilValues {
            let (updatedTotal, overflow) = total.addingReportingOverflow(value)
            guard !overflow else {
                throw AIRClientError.integerOverflow
            }
            total = updatedTotal
        }
        return total
    }

    static func state(
        coverage: String?,
        status: String?,
        coveredDays: Int?,
        requestedDays: Int?,
        dataAvailable: Bool?,
        hasUsage: Bool
    ) -> PlatformDataState {
        if let coverage {
            switch coverage.lowercased() {
            case "partial", "incomplete":
                return .partial
            case "none", "empty", "no_data":
                return .empty
            case "ready", "complete", "full":
                return hasUsage ? .ready : .empty
            default:
                break
            }
        }

        if let status {
            switch status.lowercased() {
            case "partial", "incomplete":
                return .partial
            case "empty", "none", "no_data":
                return .empty
            case "ready", "complete", "full":
                if hasUsage {
                    return .ready
                }
                return .empty
            default:
                break
            }
        }

        if let coveredDays, let requestedDays {
            if coveredDays <= 0 {
                return .empty
            }
            if coveredDays < requestedDays {
                return .partial
            }
            return hasUsage ? .ready : .empty
        }

        if dataAvailable == false, hasUsage {
            return .partial
        }

        return hasUsage ? .ready : .empty
    }
}
