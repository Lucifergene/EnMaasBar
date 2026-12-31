import EnMaaSCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore
@testable import EnMaaSCLI

struct CLITests {
    private let now = utcDate(2026, 12, 31, hour: 12)

    @Test func testTextOutputCarriesPeriodAndDataThrough() async throws {
        let execution = await CLI.run(
            arguments: [
                "status", "--start", "2026-12-01", "--end", "2026-12-31",
                "--platform", "enmaas",
            ],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow)
            },
            now: { [now] in now }
        )

        #expect(execution.exitCode == 0)
        #expect(execution.stderr.isEmpty)
        let expectedText = """
        Period: 2026-12-01 to 2026-12-31
        Data through: 2026-12-30
        State: ready
        Cost basis: estimate (not billed cost)
        Estimated spend: 1 USD (period 2026-12-01 to 2026-12-31; data through 2026-12-30)
        Requests: 12 (period 2026-12-01 to 2026-12-31; data through 2026-12-30)
        Total tokens: 250 (period 2026-12-01 to 2026-12-31; data through 2026-12-30)
        Refreshed at: 2026-12-31T12:00:00Z
        """
        #expect(execution.stdout == expectedText + "\n")
    }

    @Test func textOutputKeepsExactCentsForSubDollarSpend() async throws {
        let execution = await CLI.run(
            arguments: ["status", "--platform", "enmaas"],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow, spend: "0.16")
            },
            now: { [now] in now }
        )

        #expect(execution.stdout.contains("Estimated spend: 0.16 USD"))
    }

    @Test func testJSONOutputIsVersionedAndStable() async throws {
        let execution = await CLI.run(
            arguments: [
                "status", "--json", "--start", "2026-12-01", "--end", "2026-12-31",
                "--platform", "enmaas",
            ],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow)
            },
            now: { [now] in now }
        )

        #expect(execution.exitCode == 0)
        #expect(execution.stderr.isEmpty)
        let expectedJSON = """
        {"costBasis":"estimate","dataThrough":"2026-12-30","period":{"end":"2026-12-31","start":"2026-12-01"},"refreshedAt":"2026-12-31T12:00:00Z","requests":12,"spendUSD":"1.25","state":"ready","totalTokens":250,"version":1}
        """
        #expect(execution.stdout == expectedJSON + "\n")
    }

    @Test func testExitCodes() async throws {
        let ready = await CLI.run(
            arguments: ["status"],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow)
            },
            now: { [now] in now }
        )
        #expect(ready.exitCode == 0)

        let missing = await CLI.run(
            arguments: ["status"],
            credentialStore: MemoryCredentialStore(value: nil),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow)
            },
            now: { [now] in now }
        )
        #expect(missing.exitCode == 2)
        #expect(missing.stdout.isEmpty)
        #expect(missing.stderr == "Credential error: credentials missing\n")

        let failed = await CLI.run(
            arguments: ["status"],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: FakeAIRClient { _, _, _ in
                throw AIRClientError.unexpectedResponse
            },
            now: { [now] in now }
        )
        #expect(failed.exitCode == 1)
        #expect(failed.stdout.isEmpty)
        #expect(failed.stderr == "Fetch/decode error: Unexpected response\n")
    }

    @Test func testCLIRedactsSecrets() async throws {
        let secret = "synthetic-secret-key"
        let execution = await CLI.run(
            arguments: ["status"],
            credentialStore: MemoryCredentialStore(value: secret),
            reportingClient: FakeAIRClient { _, _, _ in
                throw NSError(
                    domain: "CLITests",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "leaked \(secret)"]
                )
            },
            now: { [now] in now }
        )

        #expect(execution.exitCode == 1)
        #expect(execution.stdout.isEmpty)
        #expect(execution.stderr == "Fetch/decode error: Refresh failed\n")
        #expect(!execution.stdout.contains(secret))
        #expect(!execution.stderr.contains(secret))
    }

    @Test func testCLIRejectsUnsafeCredentialFile() async throws {
        let url = try temporaryCredentialURL()
        try Data("synthetic-secret-key".utf8).write(to: url)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: url.path
        )

        let execution = await CLI.run(
            arguments: ["status"],
            credentialStore: FileCredentialStore(fileURL: url),
            reportingClient: FakeAIRClient { _, selection, receivedNow in
                try syntheticSnapshot(selection: selection, now: receivedNow)
            },
            now: { [now] in now }
        )

        #expect(execution.exitCode == 2)
        #expect(execution.stdout.isEmpty)
        #expect(execution.stderr == "Credential error: unsafe permissions\n")
    }

    @Test func testAtomicCredentialReplacement() async throws {
        let url = try temporaryCredentialURL()
        try Data("old-synthetic-key".utf8).write(to: url)
        let originalInode = try fileInode(url)
        let store = FileCredentialStore(fileURL: url)

        let execution = await CLI.run(
            arguments: ["login"],
            standardInput: Data("replacement-synthetic-key\n".utf8),
            credentialStore: store
        )

        #expect(execution.exitCode == 0)
        #expect(execution.stdout == "Credential saved.\n")
        #expect(execution.stderr.isEmpty)
        #expect(try String(contentsOf: url, encoding: .utf8) == "replacement-synthetic-key")
        #expect(try filePermissions(url) == 0o600)
        #expect(try fileInode(url) != originalInode)
        #expect(try temporaryNeighbors(url).isEmpty)
        #expect(!execution.stdout.contains("replacement-synthetic-key"))
    }

    @Test func testUsesDocumentedCredentialEnvironmentOverride() {
        let store = CLI.makeCredentialStore(
            environment: ["ENMAAS_REPORTING_KEY_FILE": "/tmp/synthetic-reporting-key"]
        )

        #expect(store is FileCredentialStore)
    }

    @Test func testCLIUsesSharedAIROriginResolution() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CLIOriginTests-\(UUID().uuidString)", isDirectory: true)
        let configURL = home.appending(path: ".config/enmaas-menubar/config.json")
        try FileManager.default.createDirectory(
            at: configURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"airOrigin":"https://config.example.internal"}"#.utf8)
            .write(to: configURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: configURL.path
        )

        let client = try CLI.makeAIRClient(
            environment: ["ENMAAS_AIR_ORIGIN": "https://cli.example.internal"],
            homeDirectory: home
        )
        let request = try client.request(
            path: "/api/v1/me",
            query: [:],
            key: "synthetic-secret-key"
        )

        #expect(request.url?.absoluteString == "https://cli.example.internal/api/v1/me")
    }

    @Test func testPlatformFlagAcceptsAllUsagePlatformCases() async throws {
        let expected: [(platform: UsagePlatform, period: String, dataThrough: String, state: String, costBasis: String)] = [
            (.cursor, "2026-12-28 to 2026-12-31", "2026-12-31", "ready", "reported_cost"),
            (.openai, "2026-12-28 to 2026-12-30", "2026-12-30", "ready", "reported_usage_charges"),
            (.chatGPTEnterprise, "2026-12-01 to 2026-12-31", "2026-12-31", "empty", "reported_usage_charges"),
            (.openaiCyber, "2026-12-01 to 2026-12-31", "2026-12-31", "partial", "reported_usage_charges"),
            (.anthropic, "unavailable", "2026-12-30", "partial", "reported_cost"),
        ]
        let transport = try makePlatformTransport()
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!)

        for expectedPlatform in expected {
            let execution = await CLI.run(
                arguments: ["status", "--platform", expectedPlatform.platform.rawValue],
                credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
                reportingClient: client,
                now: { [now] in now }
            )

            #expect(execution.exitCode == 0)
            #expect(execution.stderr.isEmpty)
            #expect(execution.stdout.contains("Platform: \(expectedPlatform.platform.rawValue)"))
            #expect(execution.stdout.contains("Period: \(expectedPlatform.period)"))
            #expect(execution.stdout.contains("Data through: \(expectedPlatform.dataThrough)"))
            #expect(execution.stdout.contains("State: \(expectedPlatform.state)"))
            #expect(execution.stdout.contains("Cost basis: \(expectedPlatform.costBasis)"))
        }
    }

    @Test func testPlatformJSONShapeIsStable() async throws {
        let transport = try makePlatformTransport()
        let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!)
        let execution = await CLI.run(
            arguments: ["status", "--json", "--platform", "openai"],
            credentialStore: MemoryCredentialStore(value: "synthetic-secret-key"),
            reportingClient: client,
            now: { [now] in now }
        )

        #expect(execution.exitCode == 0)
        #expect(execution.stderr.isEmpty)
        let expectedJSON = """
        {"costBasis":"reported_usage_charges","dataThrough":"2026-12-30","period":{"end":"2026-12-30","start":"2026-12-28"},"platform":"openai","refreshedAt":"2026-12-31T12:00:00Z","requests":12,"spendUSD":null,"state":"ready","totalTokens":150,"version":1}
        """
        #expect(execution.stdout == expectedJSON + "\n")
    }
}

private func makePlatformTransport() throws -> PlatformActivityTransport {
    var responses: [String: HTTPResponse] = [:]
    for platform in UsagePlatform.allCases {
        responses["/api/v1/ai/\(platform.rawValue)/my-activity"] = HTTPResponse(
            statusCode: 200,
            headers: ["content-type": "application/json"],
            body: try PlatformFixtures.data(for: platform)
        )
    }
    return PlatformActivityTransport(responses: responses)
}

private actor PlatformActivityTransport: HTTPTransport {
    private let responses: [String: HTTPResponse]

    init(responses: [String: HTTPResponse]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) throws -> HTTPResponse {
        guard let url = request.url,
              let response = responses[url.path]
        else {
            throw AIRClientError.unexpectedResponse
        }
        return response
    }
}

private final class MemoryCredentialStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: String?

    init(value: String?) {
        storedValue = value
    }

    func load() throws -> String? {
        lock.withLock { storedValue }
    }

    func save(_ key: String) throws {
        lock.withLock { storedValue = key }
    }

    func remove() throws {
        lock.withLock { storedValue = nil }
    }
}

private actor FakeAIRClient: AIRReporting {
    private let snapshotHandler: @Sendable (
        String, UsageSelection, Date
    ) async throws -> UsageSnapshot

    init(
        snapshotHandler: @escaping @Sendable (
            String, UsageSelection, Date
        ) async throws -> UsageSnapshot
    ) {
        self.snapshotHandler = snapshotHandler
    }

    func identity(key: String) throws -> AIRIdentity {
        AIRIdentity(username: "synthetic-user", appliedRole: "ic")
    }

    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot {
        try await snapshotHandler(key, selection, now)
    }
}

private func syntheticSnapshot(
    selection: UsageSelection,
    now: Date,
    spend: String = "1.25"
) throws -> UsageSnapshot {
    let window = try selection.window(now: now)
    let metrics = UsageMetrics(
        requests: 12,
        inputTokens: 120,
        outputTokens: 130,
        totalTokens: 250,
        cacheReadTokens: 140,
        cacheWriteTokens: 150,
        reasoningTokens: 160,
        estimatedSpendUSD: Decimal(string: spend)!
    )
    let source = UsageSourceMetadata(
        status: .ready,
        coverageStart: window.start,
        completeThrough: "2026-12-30",
        partialDayAsOf: nil,
        lastSuccessfulSync: now,
        reportingMode: "informational",
        costBasis: "estimate",
        includedInOverallTotals: false
    )
    let report = PersonalUsageResponse(metrics: metrics, source: source)
    return UsageSnapshot(
        identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        window: window,
        report: report,
        metrics: metrics,
        modelRows: [],
        providerRows: [],
        dailyRows: [],
        source: source,
        refreshedAt: now
    )
}

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int,
    minute: Int = 0,
    second: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    components.second = second
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func temporaryCredentialURL() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("enmaas-cli-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.appendingPathComponent("credential")
}

private func fileInode(_ url: URL) throws -> UInt64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    if let value = attributes[.systemFileNumber] as? UInt64 {
        return value
    }
    if let value = attributes[.systemFileNumber] as? NSNumber {
        return value.uint64Value
    }
    throw NSError(
        domain: "CLITests",
        code: 2,
        userInfo: [NSLocalizedDescriptionKey: "Missing file inode"]
    )
}

private func filePermissions(_ url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return attributes[.posixPermissions] as! Int
}

private func temporaryNeighbors(_ url: URL) throws -> [String] {
    let parent = url.deletingLastPathComponent()
    return try FileManager.default.contentsOfDirectory(atPath: parent.path)
        .filter { $0.contains(".credential.tmp-") }
}
