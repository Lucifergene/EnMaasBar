import Foundation

// Live AIR field names observed on 2026-12-31 (names only, never values):
// trend: data[].day, active_users, anthropic_spend, anthropic_tokens,
// cursor_spend, cyber_spend, cyber_tokens, enterprise_data_available,
// enterprise_spend, enterprise_tokens, mythos_spend, mythos_tokens,
// openai_spend, total_spend, vertex_spend; included_platforms[];
// meta.user, meta.role, meta.generated_at.
// month-over-month: data.days_elapsed, days_in_month, delta_pct, delta_usd,
// last_month, last_spend, projected_full, this_month, this_spend;
// included_platforms[]; meta.user, meta.role, meta.generated_at.
// KPIs: data.active_users, anthropic_spend, anthropic_tokens, cost_centers,
// cursor_spend, cyber_sources[].coverage, covered_days,
// last_successful_sync_at, platform, requested_days, source, spend_basis,
// cyber_spend, cyber_spend_basis, cyber_tokens, days_of_data,
// enterprise_spend, enterprise_tokens, included_platforms[], mythos_spend,
// mythos_tokens, openai_spend, total_spend, total_tokens, vertex_spend;
// meta.user, meta.role, meta.generated_at.
// freshness: data.checked_at, data.sources[].id, last_success_at, name,
// schedule, status; meta.user, meta.role, meta.generated_at.
// budget: data.daily_budget, days_elapsed, days_left, days_total,
// departments[].daily_target, department, mtd_pct, mtd_spend, mtd_target,
// owner, today_pct, today_spend, included_platforms[], month, month_pct,
// monthly_budget, mtd_pct, mtd_spend, mtd_target, today_pct, today_spend;
// meta.user, meta.role, meta.generated_at.
// catalog: data.last_successful_sync, data.models[].id, owned_by,
// provider_refs[].apiFormat, providerName, targetModel, weight;
// meta.user, meta.role, meta.generated_at.

public struct TrendPoint: Equatable, Sendable {
    public let day: Date
    public let spendUSD: Decimal?
    public let includedPlatforms: [String]?

    public init(day: Date, spendUSD: Decimal?, includedPlatforms: [String]?) {
        self.day = day
        self.spendUSD = spendUSD
        self.includedPlatforms = includedPlatforms
    }
}

public struct MonthOverMonth: Equatable, Sendable, Decodable {
    public let thisMonth: String
    public let lastMonth: String
    public let thisSpendUSD: Decimal?
    public let lastSpendUSD: Decimal?
    public let deltaUSD: Decimal?

    private enum CodingKeys: String, CodingKey {
        case thisMonth = "this_month"
        case lastMonth = "last_month"
        case thisSpendUSD = "this_spend"
        case lastSpendUSD = "last_spend"
        case deltaUSD = "delta_usd"
    }

    public init(
        thisMonth: String,
        lastMonth: String,
        thisSpendUSD: Decimal?,
        lastSpendUSD: Decimal?,
        deltaUSD: Decimal?
    ) {
        self.thisMonth = thisMonth
        self.lastMonth = lastMonth
        self.thisSpendUSD = thisSpendUSD
        self.lastSpendUSD = lastSpendUSD
        self.deltaUSD = deltaUSD
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        thisMonth = try container.decode(String.self, forKey: .thisMonth)
        lastMonth = try container.decode(String.self, forKey: .lastMonth)
        thisSpendUSD = try container.decodeFlexibleDecimalIfPresent(forKey: .thisSpendUSD)
        lastSpendUSD = try container.decodeFlexibleDecimalIfPresent(forKey: .lastSpendUSD)
        deltaUSD = try container.decodeFlexibleDecimalIfPresent(forKey: .deltaUSD)
    }
}

public struct CyberSourceKPI: Equatable, Sendable, Decodable {
    public let platform: String?
    public let source: String?
    public let spendBasis: String?
    public let coverage: String?
    public let coveredDays: Int?
    public let requestedDays: Int?
    public let lastSuccessfulSyncAt: Date?

    private enum CodingKeys: String, CodingKey {
        case platform
        case source
        case spendBasis = "spend_basis"
        case coverage
        case coveredDays = "covered_days"
        case requestedDays = "requested_days"
        case lastSuccessfulSyncAt = "last_successful_sync_at"
    }

    public init(
        platform: String?,
        source: String?,
        spendBasis: String?,
        coverage: String?,
        coveredDays: Int?,
        requestedDays: Int?,
        lastSuccessfulSyncAt: Date?
    ) {
        self.platform = platform
        self.source = source
        self.spendBasis = spendBasis
        self.coverage = coverage
        self.coveredDays = coveredDays
        self.requestedDays = requestedDays
        self.lastSuccessfulSyncAt = lastSuccessfulSyncAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        platform = try container.decodeIfPresent(String.self, forKey: .platform)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        spendBasis = try container.decodeIfPresent(String.self, forKey: .spendBasis)
        coverage = try container.decodeIfPresent(String.self, forKey: .coverage)
        coveredDays = try container.decodeIfPresent(Int.self, forKey: .coveredDays)
        requestedDays = try container.decodeIfPresent(Int.self, forKey: .requestedDays)
        lastSuccessfulSyncAt = try container.decodeFlexibleDateIfPresent(forKey: .lastSuccessfulSyncAt)
    }
}

public struct InsightKPIs: Equatable, Sendable, Decodable {
    public let activeUsers: Int64?
    public let anthropicSpend: Decimal?
    public let anthropicTokens: Int64?
    public let costCenters: Int64?
    public let cursorSpend: Decimal?
    public let cyberSources: [CyberSourceKPI]
    public let cyberSpend: Decimal?
    public let cyberSpendBasis: String?
    public let cyberTokens: Int64?
    public let daysOfData: Int?
    public let enterpriseSpend: Decimal?
    public let enterpriseTokens: Int64?
    public let includedPlatforms: [String]?
    public let mythosSpend: Decimal?
    public let mythosTokens: Int64?
    public let openAISpend: Decimal?
    public let totalSpend: Decimal?
    public let totalTokens: Int64?
    public let vertexSpend: Decimal?

    private enum CodingKeys: String, CodingKey {
        case activeUsers = "active_users"
        case anthropicSpend = "anthropic_spend"
        case anthropicTokens = "anthropic_tokens"
        case costCenters = "cost_centers"
        case cursorSpend = "cursor_spend"
        case cyberSources = "cyber_sources"
        case cyberSpend = "cyber_spend"
        case cyberSpendBasis = "cyber_spend_basis"
        case cyberTokens = "cyber_tokens"
        case daysOfData = "days_of_data"
        case enterpriseSpend = "enterprise_spend"
        case enterpriseTokens = "enterprise_tokens"
        case includedPlatforms = "included_platforms"
        case mythosSpend = "mythos_spend"
        case mythosTokens = "mythos_tokens"
        case openAISpend = "openai_spend"
        case totalSpend = "total_spend"
        case totalTokens = "total_tokens"
        case vertexSpend = "vertex_spend"
    }

    public init(
        activeUsers: Int64?,
        anthropicSpend: Decimal?,
        anthropicTokens: Int64?,
        costCenters: Int64?,
        cursorSpend: Decimal?,
        cyberSources: [CyberSourceKPI],
        cyberSpend: Decimal?,
        cyberSpendBasis: String?,
        cyberTokens: Int64?,
        daysOfData: Int?,
        enterpriseSpend: Decimal?,
        enterpriseTokens: Int64?,
        includedPlatforms: [String]?,
        mythosSpend: Decimal?,
        mythosTokens: Int64?,
        openAISpend: Decimal?,
        totalSpend: Decimal?,
        totalTokens: Int64?,
        vertexSpend: Decimal?
    ) {
        self.activeUsers = activeUsers
        self.anthropicSpend = anthropicSpend
        self.anthropicTokens = anthropicTokens
        self.costCenters = costCenters
        self.cursorSpend = cursorSpend
        self.cyberSources = cyberSources
        self.cyberSpend = cyberSpend
        self.cyberSpendBasis = cyberSpendBasis
        self.cyberTokens = cyberTokens
        self.daysOfData = daysOfData
        self.enterpriseSpend = enterpriseSpend
        self.enterpriseTokens = enterpriseTokens
        self.includedPlatforms = includedPlatforms
        self.mythosSpend = mythosSpend
        self.mythosTokens = mythosTokens
        self.openAISpend = openAISpend
        self.totalSpend = totalSpend
        self.totalTokens = totalTokens
        self.vertexSpend = vertexSpend
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeUsers = try container.decodeIfPresent(Int64.self, forKey: .activeUsers)
        anthropicSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .anthropicSpend)
        anthropicTokens = try container.decodeIfPresent(Int64.self, forKey: .anthropicTokens)
        costCenters = try container.decodeIfPresent(Int64.self, forKey: .costCenters)
        cursorSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .cursorSpend)
        cyberSources = try container.decodeIfPresent([CyberSourceKPI].self, forKey: .cyberSources) ?? []
        cyberSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .cyberSpend)
        cyberSpendBasis = try container.decodeIfPresent(String.self, forKey: .cyberSpendBasis)
        cyberTokens = try container.decodeIfPresent(Int64.self, forKey: .cyberTokens)
        daysOfData = try container.decodeIfPresent(Int.self, forKey: .daysOfData)
        enterpriseSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .enterpriseSpend)
        enterpriseTokens = try container.decodeIfPresent(Int64.self, forKey: .enterpriseTokens)
        includedPlatforms = try container.decodeIfPresent([String].self, forKey: .includedPlatforms)
        mythosSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .mythosSpend)
        mythosTokens = try container.decodeIfPresent(Int64.self, forKey: .mythosTokens)
        openAISpend = try container.decodeFlexibleDecimalIfPresent(forKey: .openAISpend)
        totalSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .totalSpend)
        totalTokens = try container.decodeIfPresent(Int64.self, forKey: .totalTokens)
        vertexSpend = try container.decodeFlexibleDecimalIfPresent(forKey: .vertexSpend)
    }
}

public struct FreshnessSource: Equatable, Sendable, Decodable {
    public let name: String
    public let status: String
    public let lastSuccessAt: Date?

    private enum CodingKeys: String, CodingKey {
        case name
        case status
        case lastSuccessAt = "last_success_at"
    }

    public init(name: String, status: String, lastSuccessAt: Date?) {
        self.name = name
        self.status = status
        self.lastSuccessAt = lastSuccessAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        status = try container.decode(String.self, forKey: .status)
        lastSuccessAt = try container.decodeFlexibleDateIfPresent(forKey: .lastSuccessAt)
    }
}

public struct DataFreshness: Equatable, Sendable, Decodable {
    public let checkedAt: Date
    public let sources: [FreshnessSource]

    private enum CodingKeys: String, CodingKey {
        case checkedAt = "checked_at"
        case sources
    }

    public init(checkedAt: Date, sources: [FreshnessSource]) {
        self.checkedAt = checkedAt
        self.sources = sources
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        checkedAt = try container.decode(FlexibleDate.self, forKey: .checkedAt).date
        sources = try container.decodeIfPresent([FreshnessSource].self, forKey: .sources) ?? []
    }
}

public struct BudgetSnapshot: Equatable, Sendable, Decodable {
    public let month: String
    public let monthlyBudget: Decimal
    public let dailyBudget: Decimal
    public let mtdSpendUSD: Decimal
    public let mtdTarget: Decimal

    private enum CodingKeys: String, CodingKey {
        case month
        case monthlyBudget = "monthly_budget"
        case dailyBudget = "daily_budget"
        case mtdSpendUSD = "mtd_spend"
        case mtdTarget = "mtd_target"
    }

    public init(
        month: String,
        monthlyBudget: Decimal,
        dailyBudget: Decimal,
        mtdSpendUSD: Decimal,
        mtdTarget: Decimal
    ) {
        self.month = month
        self.monthlyBudget = monthlyBudget
        self.dailyBudget = dailyBudget
        self.mtdSpendUSD = mtdSpendUSD
        self.mtdTarget = mtdTarget
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        month = try container.decode(String.self, forKey: .month)
        monthlyBudget = try container.decodeFlexibleDecimalDefaultingToZero(forKey: .monthlyBudget)
        dailyBudget = try container.decodeFlexibleDecimalDefaultingToZero(forKey: .dailyBudget)
        mtdSpendUSD = try container.decodeFlexibleDecimalDefaultingToZero(forKey: .mtdSpendUSD)
        mtdTarget = try container.decodeFlexibleDecimalDefaultingToZero(forKey: .mtdTarget)
    }
}

public struct ModelCatalogEntry: Equatable, Sendable, Decodable {
    public let id: String
    public let ownedBy: String
    public let providers: [String]

    private struct ProviderReference: Decodable {
        let providerName: String
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case ownedBy = "owned_by"
        case providerReferences = "provider_refs"
    }

    public init(id: String, ownedBy: String, providers: [String]) {
        self.id = id
        self.ownedBy = ownedBy
        self.providers = providers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        ownedBy = try container.decode(String.self, forKey: .ownedBy)
        let references = try container.decodeIfPresent(
            [ProviderReference].self,
            forKey: .providerReferences
        ) ?? []
        providers = references.map(\.providerName)
    }
}

struct InsightsEnvelope<Content: Decodable>: Decodable {
    let data: Content
}

struct TrendResponse: Decodable {
    private let data: [TrendRow]
    private let includedPlatforms: [String]?

    private enum CodingKeys: String, CodingKey {
        case data
        case includedPlatforms = "included_platforms"
    }

    private struct TrendRow: Decodable {
        let day: FlexibleDate
        let totalSpend: FlexibleDecimal?

        private enum CodingKeys: String, CodingKey {
            case day
            case totalSpend = "total_spend"
        }
    }

    var points: [TrendPoint] {
        data.map {
            TrendPoint(
                day: $0.day.date,
                spendUSD: $0.totalSpend?.value,
                includedPlatforms: includedPlatforms
            )
        }
    }
}

struct CatalogResponse: Decodable {
    let models: [ModelCatalogEntry]
}

enum InsightsDecoder {
    static func trend(_ data: Data) throws -> [TrendPoint] {
        try JSONDecoder().decode(TrendResponse.self, from: data).points
    }

    static func monthOverMonth(_ data: Data) throws -> MonthOverMonth {
        try JSONDecoder()
            .decode(InsightsEnvelope<MonthOverMonth>.self, from: data)
            .data
    }

    static func kpis(_ data: Data) throws -> InsightKPIs {
        try JSONDecoder()
            .decode(InsightsEnvelope<InsightKPIs>.self, from: data)
            .data
    }

    static func dataFreshness(_ data: Data) throws -> DataFreshness {
        try JSONDecoder()
            .decode(InsightsEnvelope<DataFreshness>.self, from: data)
            .data
    }

    static func budget(_ data: Data) throws -> BudgetSnapshot {
        try JSONDecoder()
            .decode(InsightsEnvelope<BudgetSnapshot>.self, from: data)
            .data
    }

    static func catalog(_ data: Data) throws -> [ModelCatalogEntry] {
        try JSONDecoder()
            .decode(InsightsEnvelope<CatalogResponse>.self, from: data)
            .data
            .models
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

        // Integer-valued JSON numbers, including 0.0, are accepted without
        // passing through binary floating-point Decimal conversion. Fractional
        // JSON numbers are rejected; AIR's decimal spend fields use strings.
        if let rawValue = try? container.decode(Double.self),
           rawValue.isFinite,
           rawValue == rawValue.rounded(),
           rawValue >= Double(Int64.min),
           rawValue <= Double(Int64.max) {
            let integerValue = Int64(rawValue)
            value = Decimal(integerValue)
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Decimal values must be strings or integers to avoid binary floating point"
        )
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleDateIfPresent(forKey key: Key) throws -> Date? {
        guard contains(key) else {
            return nil
        }
        return try decodeIfPresent(FlexibleDate.self, forKey: key)?.date
    }

    func decodeFlexibleDecimalIfPresent(forKey key: Key) throws -> Decimal? {
        guard contains(key) else {
            return nil
        }
        return try decodeIfPresent(FlexibleDecimal.self, forKey: key)?.value
    }

    func decodeFlexibleDecimalDefaultingToZero(forKey key: Key) throws -> Decimal {
        try decodeFlexibleDecimalIfPresent(forKey: key) ?? 0
    }
}
