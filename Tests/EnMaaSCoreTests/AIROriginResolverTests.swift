import Foundation
#if os(Linux)
import Glibc
#endif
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

extension AIROriginResolverTests {
    @Test(arguments: [
        "https://air.example.test/path", "https://air.example.test/",
        "https://air.example.test?", "https://air.example.test#",
        "https://user:pass@air.example.test", "https://air.example.test:0",
        "https://air.example.test:65536", "https://air.example.test/%2F",
    ])
    func rejectsNonOriginURLs(_ value: String) {
        #expect(throws: AIROriginResolverError.invalidOverride) {
            try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": value])
        }
    }

    @Test func canonicalPlaceholderAndIPv6Ports() throws {
        let placeholder = try AIROriginResolver.resolve(
            environment: ["ENMAAS_AIR_ORIGIN": "HTTPS://AIR-REPORTING.EXAMPLE.INTERNAL:443"]
        )
        #expect(placeholder.isPlaceholder)
        let ipv6 = try AIROriginResolver.resolve(
            environment: ["ENMAAS_AIR_ORIGIN": "HTTPS://[2001:0DB8:0:0:0:0:0:1]:8443"]
        )
        #expect(ipv6.origin.absoluteString == "https://[2001:db8::1]:8443")
    }

    @Test func rejectsOversizedConfigurationWithAllowlistedError() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = configURL(home: home)
        try writeConfiguration(
            origin: "https://air.example.test", to: file, permissions: 0o600
        )
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 32, count: 70_000))
        try handle.close()
        #expect(throws: AIROriginResolverError.invalidConfiguration) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }

    @Test func rejectsMalformedConfigurationWithAllowlistedError() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeConfiguration(origin: "broken\"json", to: configURL(home: home), permissions: 0o600)
        #expect(throws: AIROriginResolverError.invalidConfiguration) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }

    @Test func rejectsDirectoryAndUnsafeConfigurationParent() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = configURL(home: home)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: AIROriginResolverError.unsafeConfigurationPermissions) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
        try FileManager.default.removeItem(at: file)
        try writeConfiguration(origin: "https://air.example.test", to: file, permissions: 0o600)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o777], ofItemAtPath: file.deletingLastPathComponent().path
        )
        #expect(throws: AIROriginResolverError.unsafeConfigurationPermissions) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }

    @Test(arguments: [true, false])
    func changedCandidateNeverSendsSavedKey(environmentOverride: Bool) async throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = configURL(home: home)
        let oldOrigin = "https://approved.example.test"
        try writeConfiguration(origin: oldOrigin, to: file, permissions: 0o600)
        let store = FileCredentialStore(fileURL: home.appending(path: "key"))
        try store.save("synthetic-bound-key", for: try #require(URL(string: oldOrigin)))

        let newOrigin = "https://changed.example.test"
        let environment = environmentOverride ? ["ENMAAS_AIR_ORIGIN": newOrigin] : [:]
        if !environmentOverride {
            try writeConfiguration(origin: newOrigin, to: file, permissions: 0o600)
        }
        let transport = EmptyTransport()
        let connection = AIRConnection(store: store, transport: transport) {
            try AIROriginResolver.resolve(environment: environment, homeDirectory: home)
        }
        let candidate = try connection.configuration()
        #expect(try connection.preflight() == .mismatchedOrigin(candidate))
        let widget = WidgetSnapshotStore(fileURL: home.appending(path: "widget-snapshot.json"))
        let date = Date()
        try widget.save(WidgetSnapshot(
            period: .init(start: date, end: date), dataThrough: "unavailable",
            metrics: .init(spendUSD: 1, requests: 1, totalTokens: 1),
            modelShares: [], dailySeries: [], refreshedAt: date, state: .ready, staleReason: nil
        ))
        await UsageEngine(connection: connection, widgetSnapshotStore: widget).refresh()
        #expect(await transport.requestCount == 0)
        #expect(try widget.load() == nil)
    }

    @Test func rawURLClientRejectsExtraComponentsBeforeTransport() async throws {
        let transport = EmptyTransport()
        let client = AIRClient(
            transport: transport,
            origin: try #require(URL(string: "https://user@air.example.test/base?x=y")),
            retryDelay: { _ in }
        )
        await #expect(throws: AIRClientError.self) {
            try await client.identity(key: "synthetic-key")
        }
        #expect(await transport.requestCount == 0)
    }

    #if os(Linux)
    @Test(.enabled(if: getuid() == 0))
    func rejectsConfigurationOwnedByAnotherUser() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = configURL(home: home)
        try writeConfiguration(origin: "https://air.example.test", to: file, permissions: 0o600)
        try #require(chown(file.path, 65534, 65534) == 0)
        #expect(throws: AIROriginResolverError.unsafeConfigurationPermissions) {
            try AIROriginResolver.resolve(environment: [:], homeDirectory: home)
        }
    }
    #endif
}
