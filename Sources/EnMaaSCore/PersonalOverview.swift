import Foundation

public struct PersonalOverview: Equatable, Sendable {
    public let enmaasMTD: UsageSnapshot
    public let platforms: [PlatformActivitySnapshot]
    public let trend: [TrendPoint]
    public let monthOverMonth: MonthOverMonth?
    public let kpis: InsightKPIs?
    public let freshness: DataFreshness?
    public let budget: BudgetSnapshot?
    public let catalog: [ModelCatalogEntry]
    public let combinedSpendUSD: Decimal?
    public let combinedIsPartial: Bool
    public let refreshedAt: Date

    public var combinedSpendCaveat: String {
        "Estimates and provider-reported charges; not billed cost"
    }

    public var hasBudgetConfigured: Bool { (budget?.monthlyBudget ?? 0) > 0 }

    public init(
        enmaasMTD: UsageSnapshot,
        platforms: [PlatformActivitySnapshot],
        trend: [TrendPoint] = [],
        monthOverMonth: MonthOverMonth? = nil,
        kpis: InsightKPIs? = nil,
        freshness: DataFreshness? = nil,
        budget: BudgetSnapshot? = nil,
        catalog: [ModelCatalogEntry] = [],
        refreshedAt: Date
    ) {
        self.enmaasMTD = enmaasMTD
        self.platforms = platforms
        self.trend = trend
        self.monthOverMonth = monthOverMonth
        self.kpis = kpis
        self.freshness = freshness
        self.budget = budget
        self.catalog = catalog
        self.refreshedAt = refreshedAt

        let mtd = try? UsageSelection.thisMonth.window(now: enmaasMTD.refreshedAt)
        guard enmaasMTD.window == mtd else {
            combinedSpendUSD = nil
            combinedIsPartial = true
            return
        }
        guard enmaasMTD.report.canDisplayEstimatedUSD else {
            combinedSpendUSD = nil
            combinedIsPartial = true
            return
        }

        let period = PlatformPeriod(start: enmaasMTD.window.start, end: enmaasMTD.window.end)
        var total = enmaasMTD.metrics.estimatedSpendUSD
        var partial = enmaasMTD.source.status == .partial

        for platform in platforms {
            switch platform.state {
            case .disabled:
                continue
            case .failed:
                partial = true
                continue
            case .partial:
                partial = true
            case .empty, .ready:
                break
            }
            guard platform.period == period, var spend = platform.spendUSD else {
                partial = true
                continue
            }
            var sum = Decimal()
            var previous = total
            guard NSDecimalAdd(&sum, &previous, &spend, .plain) == .noError else {
                combinedSpendUSD = nil
                combinedIsPartial = true
                return
            }
            total = sum
        }

        combinedSpendUSD = total
        combinedIsPartial = partial
    }
}
