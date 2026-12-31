extension AIRClient {
    public func trend(key: String) async throws -> [TrendPoint] {
        let response = try await perform(
            try request(path: "/api/v1/ai/insights/trend", query: [:], key: key)
        )
        return try decode(TrendResponse.self, from: response).points
    }

    public func monthOverMonth(key: String) async throws -> MonthOverMonth {
        let response = try await perform(
            try request(path: "/api/v1/ai/insights/mom", query: [:], key: key)
        )
        return try decode(InsightsEnvelope<MonthOverMonth>.self, from: response).data
    }

    public func kpis(key: String) async throws -> InsightKPIs {
        let response = try await perform(
            try request(path: "/api/v1/ai/insights/kpis", query: [:], key: key)
        )
        return try decode(InsightsEnvelope<InsightKPIs>.self, from: response).data
    }

    public func dataFreshness(key: String) async throws -> DataFreshness {
        let response = try await perform(
            try request(path: "/api/v1/ai/data-freshness", query: [:], key: key)
        )
        return try decode(InsightsEnvelope<DataFreshness>.self, from: response).data
    }

    public func budget(key: String) async throws -> BudgetSnapshot {
        let response = try await perform(
            try request(path: "/api/v1/ai/budget", query: [:], key: key)
        )
        return try decode(InsightsEnvelope<BudgetSnapshot>.self, from: response).data
    }

    public func catalog(key: String) async throws -> [ModelCatalogEntry] {
        let response = try await perform(
            try request(path: "/api/v1/ai/enmaas/catalog", query: [:], key: key)
        )
        return try decode(InsightsEnvelope<CatalogResponse>.self, from: response).data.models
    }
}
