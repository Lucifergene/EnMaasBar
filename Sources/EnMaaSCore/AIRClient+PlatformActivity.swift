extension AIRClient {
    public func platformActivity(
        key: String,
        platform: UsagePlatform
    ) async throws -> PlatformActivitySnapshot {
        let response = try await perform(
            try request(
                path: "/api/v1/ai/\(platform.rawValue)/my-activity",
                query: [:],
                key: key
            )
        )

        switch platform {
        case .cursor:
            return try decode(PlatformActivityEnvelope<CursorActivityData>.self, from: response)
                .data.snapshot()
        case .openai:
            return try decode(PlatformActivityEnvelope<OpenAIActivityData>.self, from: response)
                .data.snapshot()
        case .chatGPTEnterprise:
            return try decode(
                PlatformActivityEnvelope<ChatGPTEnterpriseActivityData>.self,
                from: response
            )
            .data.snapshot()
        case .openaiCyber:
            return try decode(
                PlatformActivityEnvelope<OpenAICyberActivityData>.self,
                from: response
            )
            .data.snapshot()
        case .anthropic:
            return try decode(PlatformActivityEnvelope<AnthropicActivityData>.self, from: response)
                .data.snapshot()
        }
    }
}
