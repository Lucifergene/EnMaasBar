public protocol AIROverviewReporting: AIRReporting {
    func platformActivity(key: String, platform: UsagePlatform) async throws -> PlatformActivitySnapshot
    func trend(key: String) async throws -> [TrendPoint]
    func monthOverMonth(key: String) async throws -> MonthOverMonth
    func kpis(key: String) async throws -> InsightKPIs
    func dataFreshness(key: String) async throws -> DataFreshness
    func budget(key: String) async throws -> BudgetSnapshot
    func catalog(key: String) async throws -> [ModelCatalogEntry]
}
