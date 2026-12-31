import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

struct UsageEngineTests {
    private let now = utcDate(2026, 12, 31, hour: 12)

    @Test func testEngineCoalescesOverlappingRefreshes() async throws {
        let gate = Gate()
        let (engine, client) = makeEngine { _, _, _ in
            await gate.wait()
            return try syntheticSnapshot(username: "synthetic-user")
        }
        let states = await engine.states()
        var iterator = states.makeAsyncIterator()
        #expect(await iterator.next() == .needsSetup)

        async let first = engine.refresh()
        await client.waitForSnapshotStart()
        #expect(await iterator.next() == .loading)

        async let second = engine.refresh()
        try await Task.sleep(for: .milliseconds(20))
        await gate.open()
        _ = await (first, second)

        #expect(await client.snapshotCallCount == 1)
        guard case .ready? = await iterator.next() else {
            Issue.record("Expected the stream to publish a ready state")
            return
        }
        #expect(await engine.snapshot?.identity.username == "synthetic-user")
    }

    @Test func testReplacingCredentialInvalidatesInFlightOldAccountResult() async throws {
        let gate = Gate()
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        let (engine, client) = makeEngine(store: store) { key, _, _ in
            if key == "old-synthetic-key" {
                await gate.wait()
                return try syntheticSnapshot(username: "old-user")
            }
            return try syntheticSnapshot(username: "new-user")
        }

        async let oldRefresh = engine.refresh()
        await client.waitForSnapshotStart()
        try await engine.replaceCredential("new-synthetic-key")
        await gate.open()
        _ = await oldRefresh

        #expect(store.value == "new-synthetic-key")
        #expect(await engine.snapshot?.identity.username == "new-user")
    }

    @Test func testRemovingCredentialInvalidatesInFlightOldAccountResult() async throws {
        let gate = Gate()
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        let (engine, client) = makeEngine(store: store) { _, _, _ in
            await gate.wait()
            return try syntheticSnapshot(username: "old-user")
        }

        async let oldRefresh = engine.refresh()
        await client.waitForSnapshotStart()
        try await engine.removeCredential()
        await gate.open()
        _ = await oldRefresh

        #expect(store.value == nil)
        #expect(await engine.snapshot == nil)
        #expect(await engine.state == .needsSetup)
    }

    @Test func testStaleSnapshotRetainedOnFailedRefresh() async throws {
        let (engine, client) = makeEngine { _, _, _ in
            try syntheticSnapshot(username: "synthetic-user")
        }
        await engine.refresh()
        guard case .ready(let overview) = await engine.state else {
            Issue.record("Expected a ready state after the initial refresh")
            return
        }

        await client.setSnapshotFailure()
        await engine.refresh()

        #expect(await engine.state == .stale(overview, reason: "Unexpected response"))
        #expect(await engine.snapshot?.identity.username == "synthetic-user")
    }

    @Test func testSuccessfulRefreshPersistsWidgetSnapshotThroughInjectedStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = directory.appendingPathComponent("widget-snapshot.json")
        let widgetStore = WidgetSnapshotStore(fileURL: fileURL)
        let client = FakeAIRClient { _, _, _ in
            try syntheticSnapshot(username: "synthetic-user")
        }
        let engine = UsageEngine(
            credentialStore: MemoryCredentialStore(value: "synthetic-key"),
            reportingClient: client,
            clock: { now },
            widgetSnapshotStore: widgetStore
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        await engine.refresh()

        let loadedSnapshot = try widgetStore.load()
        let savedSnapshot = try #require(loadedSnapshot)
        #expect(savedSnapshot.metrics.requests > 0)
        #expect(savedSnapshot.metrics.totalTokens > 0)
    }

    @Test func testUnauthorizedSuspendsRetries() async throws {
        let store = MemoryCredentialStore(value: "expired-synthetic-key")
        let (engine, client) = makeEngine(store: store) { key, _, _ in
            if key == "expired-synthetic-key" {
                throw AIRClientError.unauthorized
            }
            return try syntheticSnapshot(username: "valid-user")
        }
        await engine.refresh()
        await engine.refreshIfDue(now: now.addingTimeInterval(600))
        await engine.refreshIfDue(now: now.addingTimeInterval(900))

        #expect(await client.snapshotCallCount == 1)
        #expect(await engine.state == .failed("Sign-in required"))
        #expect(await engine.snapshot == nil)

        try await engine.replaceCredential("valid-synthetic-key")

        #expect(await client.snapshotCallCount == 2)
        #expect(await engine.snapshot?.identity.username == "valid-user")
    }

    @Test func selectionChangeDiscardsInFlightResultForOldRange() async throws {
        let gate = Gate()
        let (engine, client) = makeEngine { _, selection, now in
            if selection == .today {
                await gate.wait()
            }
            return try syntheticSnapshot(username: "synthetic-user", selection: selection, now: now)
        }

        async let oldRefresh = engine.refresh()
        await client.waitForSnapshotStart()
        await engine.setSelection(.thisMonth)
        await gate.open()
        _ = await oldRefresh

        #expect(await engine.snapshot?.window.start == utcDate(2026, 12, 1))
        #expect(await engine.snapshot?.window.end == utcDate(2026, 12, 31))
    }

    @Test func timerWaitsForTheRemainingIntervalAfterLaunchRefresh() async throws {
        let timing = ManualRefreshTiming(now: now)
        let launchFinishedAt = now.addingTimeInterval(10)
        let client = FakeAIRClient { _, _, _ in
            await timing.setNow(launchFinishedAt)
            return try syntheticSnapshot(username: "synthetic-user")
        }
        let engine = UsageEngine(
            credentialStore: MemoryCredentialStore(value: "synthetic-key"),
            reportingClient: client,
            clock: { await timing.now },
            timerSleep: { try await timing.sleep(seconds: $0) }
        )

        await engine.start()
        #expect(await client.snapshotCallCount == 1)
        await timing.setNow(now.addingTimeInterval(300))
        await timing.releaseFirstSleep()
        await timing.waitForSecondSleep()

        #expect(await timing.delays == [300, 10])
        #expect(await client.snapshotCallCount == 1)
    }

    private func makeEngine(
        store: MemoryCredentialStore = MemoryCredentialStore(value: "synthetic-key"),
        snapshot: @escaping @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    ) -> (UsageEngine, FakeAIRClient) {
        let client = FakeAIRClient(snapshotHandler: snapshot)
        let fixedTime = now
        return (UsageEngine(credentialStore: store, reportingClient: client, clock: { fixedTime }), client)
    }
}

private actor ManualRefreshTiming {
    private let firstSleep = Gate()
    private let secondSleepStarted = Gate()
    private(set) var now: Date
    private(set) var delays: [TimeInterval] = []

    init(now: Date) {
        self.now = now
    }

    func setNow(_ now: Date) {
        self.now = now
    }

    func sleep(seconds: TimeInterval) async throws {
        delays.append(seconds)
        if delays.count == 1 {
            await firstSleep.wait()
        } else {
            await secondSleepStarted.open()
            try await Task.sleep(for: .seconds(600))
        }
    }

    func releaseFirstSleep() async {
        await firstSleep.open()
    }

    func waitForSecondSleep() async {
        await secondSleepStarted.wait()
    }
}

private actor RetryAfterTransport: HTTPTransport {
    private var responses: [HTTPResponse]

    init(responses: [HTTPResponse]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) throws -> HTTPResponse {
        guard !responses.isEmpty else {
            throw AIRClientError.unexpectedResponse
        }
        return responses.removeFirst()
    }
}

private actor RetryAfterRecorder {
    private var delay: TimeInterval?

    func record(_ delay: TimeInterval) {
        self.delay = delay
    }

    func recordedDelay() -> TimeInterval? {
        delay
    }
}

@Test func testRetryAfterIsCapped() async throws {
    let transport = RetryAfterTransport(responses: [
        HTTPResponse(statusCode: 429, headers: ["Retry-After": "9999"], body: Data()),
        HTTPResponse(
            statusCode: 200,
            headers: ["Content-Type": "application/json"],
            body: Data(#"{"data":{"username":"synthetic-user","level":"ic"}}"#.utf8)
        ),
    ])
    let recorder = RetryAfterRecorder()
    let client = AIRClient(transport: transport, origin: URL(string: "https://synthetic-air.example.internal")!, retryDelay: { await recorder.record($0) })

    let identity = try await client.identity(key: "synthetic-key")

    #expect(identity.username == "synthetic-user")
    #expect(await recorder.recordedDelay() == 300)
}

@Test func legacyMenuMetricsMigrateToSupportedChoices() {
    let suiteName = "com.akundu.enmaas-menubar.tests.preferences.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let preferences = AppPreferences(defaults: defaults)
    for legacy in ["estimatedSpend", "thisMonthSpend"] {
        defaults.set(legacy, forKey: "menuMetric")
        #expect(preferences.menuMetric == .enmaasMTDSpend)
        #expect(defaults.string(forKey: "menuMetric") == "enmaasMTDSpend")
    }
    defaults.set("compactTokens", forKey: "menuMetric")
    #expect(preferences.menuMetric == .compactTokens)

    defaults.set("allPlatformMTDSpend", forKey: "menuMetric")
    #expect(preferences.menuMetric == .allPlatformMTDSpend)
}

private final class MemoryCredentialStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: String?

    init(value: String? = nil) {
        storedValue = value
    }

    func load() -> String? {
        lock.withLock { storedValue }
    }

    func save(_ key: String) {
        lock.withLock { storedValue = key }
    }

    func remove() {
        lock.withLock { storedValue = nil }
    }

    var value: String? {
        load()
    }
}

private actor Gate {
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func open() {
        isOpen = true
        continuations.forEach { $0.resume() }
        continuations.removeAll()
    }
}

private actor FakeAIRClient: AIRReporting {
    private(set) var snapshotCallCount = 0
    private var snapshotHandler: @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    private var startedContinuations: [CheckedContinuation<Void, Never>] = []

    init(
        snapshotHandler: @escaping @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    ) {
        self.snapshotHandler = snapshotHandler
    }

    func identity(key: String) -> AIRIdentity {
        AIRIdentity(username: "synthetic-user", appliedRole: "ic")
    }

    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot {
        snapshotCallCount += 1
        startedContinuations.forEach { $0.resume() }
        startedContinuations.removeAll()
        return try await snapshotHandler(key, selection, now)
    }

    func waitForSnapshotStart() async {
        guard snapshotCallCount == 0 else { return }
        await withCheckedContinuation { continuation in
            startedContinuations.append(continuation)
        }
    }

    func setSnapshotFailure() {
        snapshotHandler = { _, _, _ in throw AIRClientError.unexpectedResponse }
    }
}

private func syntheticSnapshot(
    username: String,
    selection: UsageSelection = .today,
    now: Date = utcDate(2026, 12, 31, hour: 12)
) throws -> UsageSnapshot {
    let window = try selection.window(now: now)
    let report = try decodeUsageFixture("ready")
    return UsageSnapshot(
        identity: AIRIdentity(username: username, appliedRole: "ic"),
        window: window,
        report: report,
        metrics: report.metrics,
        modelRows: [],
        providerRows: [],
        dailyRows: [],
        source: report.source,
        refreshedAt: now
    )
}
