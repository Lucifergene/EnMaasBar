import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

struct AIROriginResolverTests {
    @Test func environmentOverrideTakesPrecedenceOverConfigFile() throws {
        let home = try temporaryHome()
        try writeConfiguration(
            origin: "https://config.example.internal",
            to: configURL(home: home),
            permissions: 0o600
        )

        let configuration = try AIROriginResolver.resolve(
            environment: ["ENMAAS_AIR_ORIGIN": "https://override.example.internal"],
            homeDirectory: home
        )

        #expect(configuration.origin.absoluteString == "https://override.example.internal")
        #expect(!configuration.isPlaceholder)
    }

    @Test func ownerOnlyConfigFileOverridesPlaceholder() throws {
        let home = try temporaryHome()
        try writeConfiguration(
            origin: "https://config.example.internal",
            to: configURL(home: home),
            permissions: 0o600
        )

        let configuration = try AIROriginResolver.resolve(
            environment: [:],
            homeDirectory: home
        )

        #expect(configuration.origin.absoluteString == "https://config.example.internal")
        #expect(!configuration.isPlaceholder)
    }

    @Test func missingConfigFileResolvesToTrackedPlaceholder() throws {
        let home = try temporaryHome()

        let configuration = try AIROriginResolver.resolve(
            environment: [:],
            homeDirectory: home
        )

        #expect(configuration.origin == AIROriginConfiguration.placeholderOrigin)
        #expect(configuration.isPlaceholder)
    }

    @Test func unsafeConfigFileIsRejectedInsteadOfFallingBack() throws {
        let home = try temporaryHome()
        try writeConfiguration(
            origin: "https://config.example.internal",
            to: configURL(home: home),
            permissions: 0o644
        )

        #expect(throws: AIROriginResolverError.unsafeConfigurationPermissions) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }

    @Test func symlinkedConfigFileIsRejectedInsteadOfFollowingTarget() throws {
        let home = try temporaryHome()
        let target = home.appending(path: "config-target.json")
        try writeConfiguration(
            origin: "https://config.example.internal",
            to: target,
            permissions: 0o600
        )
        try FileManager.default.createDirectory(
            at: configURL(home: home).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: configURL(home: home),
            withDestinationURL: target
        )
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(FileManager.default.fileExists(atPath: configURL(home: home).path))

        #expect(throws: AIROriginResolverError.unsafeConfigurationPermissions) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }

    @Test func placeholderClientDoesNotSendCredentialsOrFabricateData() async throws {
        let transport = EmptyTransport()
        let client = AIRClient(
            transport: transport,
            originConfiguration: .placeholder
        )

        await #expect(throws: AIRClientError.originNotConfigured) {
            try await client.identity(key: "synthetic-secret-key")
        }
        #expect(await transport.requestCount == 0)
    }

    private func temporaryHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIROriginResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func configURL(home: URL) -> URL {
        home.appending(path: ".config/enmaas-menubar/config.json")
    }

    private func writeConfiguration(
        origin: String,
        to url: URL,
        permissions: Int
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"airOrigin":"\#(origin)"}"#.utf8).write(to: url)
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: url.path
        )
    }
}

private actor EmptyTransport: HTTPTransport {
    private(set) var requestCount = 0

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requestCount += 1
        throw NSError(domain: "AIROriginResolverTests", code: 1)
    }
}
