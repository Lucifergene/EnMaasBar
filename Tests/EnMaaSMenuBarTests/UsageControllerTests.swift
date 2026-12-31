import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

private final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: String?
    private(set) var loadError: Error?
    private(set) var saveError: Error?

    init(value: String? = nil) {
        storedValue = value
    }

    func load() throws -> String? {
        if let loadError {
            throw loadError
        }
        lock.lock()
        defer { lock.unlock() }
        return storedValue
    }

    func save(_ key: String) throws {
        if let saveError {
            throw saveError
        }
        lock.lock()
        defer { lock.unlock() }
        storedValue = key
    }

    func remove() throws {
        lock.lock()
        defer { lock.unlock() }
        storedValue = nil
    }

    var value: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedValue
    }

    func setLoadError(_ error: Error?) {
        loadError = error
    }

    func setSaveError(_ error: Error?) {
        saveError = error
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
    private(set) var identityCallCount = 0
    private(set) var snapshotCallCount = 0
    private var snapshotHandler: @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    private var identityHandler: @Sendable (String) async throws -> AIRIdentity
    private var startedContinuations: [CheckedContinuation<Void, Never>] = []

    init(
        identityHandler: @escaping @Sendable (String) async throws -> AIRIdentity,
        snapshotHandler: @escaping @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    ) {
        self.identityHandler = identityHandler
        self.snapshotHandler = snapshotHandler
    }

    func identity(key: String) async throws -> AIRIdentity {
        identityCallCount += 1
        return try await identityHandler(key)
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

    func setSnapshotHandler(
        _ handler: @escaping @Sendable (String, UsageSelection, Date) async throws -> UsageSnapshot
    ) {
        snapshotHandler = handler
    }
}

private func syntheticSnapshot(
    username: String,
    now: Date = utcDate(2026, 12, 31, hour: 12)
) throws -> UsageSnapshot {
    let window = try UsageWindow(
        start: utcDate(2026, 12, 30),
        end: utcDate(2026, 12, 31),
        now: now
    )
    let metrics = UsageMetrics(
        requests: 10,
        inputTokens: 20,
        outputTokens: 30,
        totalTokens: 40,
        cacheReadTokens: 50,
        cacheWriteTokens: 60,
        reasoningTokens: 70,
        estimatedSpendUSD: Decimal(string: "1.25")!
    )
    let source = UsageSourceMetadata(
        status: .ready,
        coverageStart: utcDate(2026, 12, 1),
        completeThrough: "2026-12-31",
        partialDayAsOf: nil,
        lastSuccessfulSync: now,
        reportingMode: "informational",
        costBasis: "estimate",
        includedInOverallTotals: false
    )
    let report = PersonalUsageResponse(metrics: metrics, source: source)
    return UsageSnapshot(
        identity: AIRIdentity(username: username, appliedRole: "ic"),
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

@MainActor
private func makeController(
    store: MemoryCredentialStore,
    client: FakeAIRClient,
    now: @escaping @MainActor () -> Date = { utcDate(2026, 12, 31, hour: 12) }
) -> UsageController {
    UsageController(
        credentialStore: store,
        reportingClient: client,
        selection: .today,
        clock: now
    )
}

@MainActor
struct UsageControllerTests {
    @Test func refreshIntervalIsFiveMinutes() {
        #expect(UsageController.refreshIntervalSeconds == 300)
    }

    @Test func selectionDefaultsToMonthAndPersistsExplicitChanges() {
        let defaults = UserDefaults.standard
        let key = "usagePeriod"
        let preferenceKeys = [key, "usagePeriodCustomStart", "usagePeriodCustomEnd"]
        let originalValues = Dictionary(
            uniqueKeysWithValues: preferenceKeys.map { ($0, defaults.object(forKey: $0)) }
        )
        defer {
            for preferenceKey in preferenceKeys {
                if let value = originalValues[preferenceKey] ?? nil {
                    defaults.set(value, forKey: preferenceKey)
                } else {
                    defaults.removeObject(forKey: preferenceKey)
                }
            }
        }
        defaults.removeObject(forKey: key)

        let client = FakeAIRClient(
            identityHandler: { _ in throw AIRClientError.unexpectedResponse },
            snapshotHandler: { _, _, _ in throw AIRClientError.unexpectedResponse }
        )
        let initialController = UsageController(
            credentialStore: MemoryCredentialStore(),
            reportingClient: client
        )
        #expect(initialController.selection == .thisMonth)

        initialController.selection = .last7Days
        #expect(defaults.string(forKey: key) == "last7Days")

        let restoredController = UsageController(
            credentialStore: MemoryCredentialStore(),
            reportingClient: client
        )
        #expect(restoredController.selection == .last7Days)
    }

    @Test func overlappingRefreshesCoalesceIntoOneSnapshotCall() async throws {
        let gate = Gate()
        let store = MemoryCredentialStore(value: "synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { key in
                AIRIdentity(username: "synthetic-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                await gate.wait()
                return try syntheticSnapshot(username: "synthetic-user")
            }
        )
        let controller = makeController(store: store, client: client)

        async let firstRefresh = controller.refresh()
        await client.waitForSnapshotStart()
        let countAfterFirstStart = await client.snapshotCallCount
        async let secondRefresh = controller.refresh()
        let countAfterSecondStart = await client.snapshotCallCount

        #expect(countAfterFirstStart == 2)
        #expect(countAfterSecondStart == 2)

        await gate.open()
        _ = await (firstRefresh, secondRefresh)

        #expect((await client.snapshotCallCount) == 2)
        #expect(controller.snapshot?.identity.username == "synthetic-user")
        #expect(controller.state == .ready)
    }

    @Test func replacingCredentialInvalidatesInFlightOldAccountResult() async throws {
        let oldGate = Gate()
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { key in
                AIRIdentity(
                    username: key == "old-synthetic-key" ? "old-user" : "new-user",
                    appliedRole: "ic"
                )
            },
            snapshotHandler: { key, _, _ in
                if key == "old-synthetic-key" {
                    await oldGate.wait()
                }
                return try syntheticSnapshot(
                    username: key == "old-synthetic-key" ? "old-user" : "new-user"
                )
            }
        )
        let controller = makeController(store: store, client: client)

        async let oldRefresh = controller.refresh()
        await client.waitForSnapshotStart()

        try await controller.replaceCredential("new-synthetic-key")
        await oldGate.open()
        _ = await oldRefresh

        #expect(store.value == "new-synthetic-key")
        #expect(controller.snapshot?.identity.username == "new-user")
        #expect(controller.snapshot?.identity.username != "old-user")
        #expect(controller.state == .ready)
    }

    @Test func removingCredentialInvalidatesInFlightOldAccountResult() async throws {
        let gate = Gate()
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { _ in
                AIRIdentity(username: "old-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                await gate.wait()
                return try syntheticSnapshot(username: "old-user")
            }
        )
        let controller = makeController(store: store, client: client)

        async let oldRefresh = controller.refresh()
        await client.waitForSnapshotStart()

        try await controller.removeCredential()
        await gate.open()
        _ = await oldRefresh

        #expect(store.value == nil)
        #expect(controller.snapshot == nil)
        #expect(controller.state == .needsSetup)
    }

    @Test func removingCredentialMirrorsEngineNeedsSetupState() async throws {
        let store = MemoryCredentialStore(value: "synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { _ in
                AIRIdentity(username: "synthetic-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                try syntheticSnapshot(username: "synthetic-user")
            }
        )
        let controller = makeController(store: store, client: client)

        await controller.refresh()
        try await controller.removeCredential()

        #expect(controller.state == .needsSetup)
        #expect(controller.engineState == .needsSetup)
    }

    @Test func unauthorizedRefreshStopsAutomaticRetriesUntilCredentialIntervention() async throws {
        let store = MemoryCredentialStore(value: "expired-synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { key in
                AIRIdentity(
                    username: key == "expired-synthetic-key" ? "expired-user" : "valid-user",
                    appliedRole: "ic"
                )
            },
            snapshotHandler: { key, _, _ in
                if key == "expired-synthetic-key" {
                    throw AIRClientError.unauthorized
                }
                return try syntheticSnapshot(username: "valid-user")
            }
        )
        let controller = makeController(store: store, client: client)

        await controller.refresh()
        let countAfterUnauthorized = await client.snapshotCallCount

        await controller.refreshIfDue(now: utcDate(2026, 12, 31, hour: 12).addingTimeInterval(600))
        await controller.refreshIfDue(now: utcDate(2026, 12, 31, hour: 12).addingTimeInterval(900))

        #expect(countAfterUnauthorized == 2)
        #expect((await client.snapshotCallCount) == 2)
        #expect(controller.snapshot == nil)
        #expect(controller.state == .unauthorized)
        #expect(controller.lastError != nil)

        try await controller.replaceCredential("valid-synthetic-key")

        #expect((await client.snapshotCallCount) == 4)
        #expect(controller.snapshot?.identity.username == "valid-user")
        #expect(controller.state == .ready)
    }

    @Test func menuBarPresentationPreferencesDoNotTriggerAIRRefresh() async throws {
        let store = MemoryCredentialStore(value: "synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { _ in AIRIdentity(username: "synthetic-user", appliedRole: "ic") },
            snapshotHandler: { _, _, _ in try syntheticSnapshot(username: "synthetic-user") }
        )
        let controller = makeController(store: store, client: client)
        await controller.refresh()
        let suite = "enmaas.label-prefs.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("estimatedSpend", forKey: "menuMetric")
        let appearance = MenuMetricModel(preferences: AppPreferences(defaults: defaults))
        #expect(appearance.menuMetric == .enmaasMTDSpend)
        let snapshotCallsAfterRefresh = await client.snapshotCallCount
        #expect(snapshotCallsAfterRefresh >= 1)
        appearance.menuMetric = .compactTokens
        appearance.labelStyle = .iconOnly
        #expect(AppPreferences(defaults: defaults).menuMetric == .compactTokens)
        #expect(AppPreferences(defaults: defaults).labelStyle == .iconOnly)
        await Task.yield()
        #expect(await client.snapshotCallCount == snapshotCallsAfterRefresh)
    }

    @Test func failedRefreshRetainsSameAccountSnapshotAsStale() async throws {
        let store = MemoryCredentialStore(value: "synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { _ in
                AIRIdentity(username: "synthetic-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                try syntheticSnapshot(username: "synthetic-user")
            }
        )
        let controller = makeController(store: store, client: client)

        await controller.refresh()
        let initialSnapshot = controller.snapshot
        #expect(initialSnapshot?.identity.username == "synthetic-user")

        await client.setSnapshotFailure()
        await controller.refresh()

        #expect(controller.snapshot == initialSnapshot)
        #expect(controller.state == .stale)
        #expect(controller.lastError != nil)

        try await controller.removeCredential()
        #expect(controller.snapshot == nil)
    }

    @Test func invalidReplacementIsRejectedBeforeSaving() async throws {
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        let client = FakeAIRClient(
            identityHandler: { key in
                if key == "invalid-synthetic-key" {
                    throw AIRClientError.unauthorized
                }
                return AIRIdentity(username: "old-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                try syntheticSnapshot(username: "old-user")
            }
        )
        let controller = makeController(store: store, client: client)

        await controller.refresh()
        let previousSnapshot = controller.snapshot
        #expect(previousSnapshot != nil)
        do {
            try await controller.replaceCredential("invalid-synthetic-key")
            Issue.record("Expected invalid replacement to be rejected")
        } catch {
            #expect(store.value == "old-synthetic-key")
            #expect((await client.identityCallCount) == 2)
            #expect(controller.snapshot == previousSnapshot)
            #expect(controller.state == .ready)
            #expect(controller.lastError == nil)
        }
    }

    @Test func failedSavePreservesExistingCredentialItem() async throws {
        let store = MemoryCredentialStore(value: "old-synthetic-key")
        store.setSaveError(
            NSError(
                domain: "UsageControllerTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Synthetic save failure"]
            )
        )
        let client = FakeAIRClient(
            identityHandler: { _ in
                AIRIdentity(username: "new-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                try syntheticSnapshot(username: "old-user")
            }
        )
        let controller = makeController(store: store, client: client)

        do {
            try await controller.replaceCredential("new-synthetic-key")
            Issue.record("Expected save failure to be surfaced")
        } catch {
            #expect(store.value == "old-synthetic-key")
            #expect((await client.identityCallCount) == 1)
        }
    }

    @Test func credentialLoadFailureSurfacesVisibleErrorWithoutFabricatedUsage() async throws {
        let store = MemoryCredentialStore(value: "synthetic-key")
        store.setLoadError(
            NSError(
                domain: "UsageControllerTests",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Synthetic load failure"]
            )
        )
        let client = FakeAIRClient(
            identityHandler: { _ in
                AIRIdentity(username: "synthetic-user", appliedRole: "ic")
            },
            snapshotHandler: { _, _, _ in
                try syntheticSnapshot(username: "synthetic-user")
            }
        )
        let controller = makeController(store: store, client: client)

        await controller.refresh()

        #expect(controller.snapshot == nil)
        #expect(controller.state == .failed)
        #expect(controller.lastError != nil)
    }

    @Test func appPreferencesPersistMetricAndPeriodWithoutSecrets() throws {
        let suiteName = "com.akundu.enmaas-menubar.tests.preferences.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var preferences = AppPreferences(defaults: defaults)
        #expect(preferences.menuMetric == .enmaasMTDSpend)
        #expect(preferences.usageSelection == .thisMonth)

        preferences.menuMetric = .compactTokens
        preferences.usageSelection = .last7Days
        let reloadedPreferences = AppPreferences(defaults: defaults)
        #expect(reloadedPreferences.menuMetric == .compactTokens)
        #expect(reloadedPreferences.usageSelection == .last7Days)

        defaults.set("maxWindow", forKey: "usagePeriod")
        #expect(AppPreferences(defaults: defaults).usageSelection == .maxWindow)

        let customWindow = try UsageWindow(
            start: utcDate(2026, 12, 4),
            end: utcDate(2026, 12, 8),
            now: utcDate(2026, 12, 31)
        )
        preferences.usageSelection = .custom(customWindow)
        #expect(AppPreferences(defaults: defaults).usageSelection == .custom(customWindow))

        let keys = (defaults.persistentDomain(forName: suiteName) ?? [:]).keys
        #expect(keys.contains("menuMetric"))
        #expect(keys.contains("usagePeriod"))
        #expect(!keys.contains { $0.lowercased().contains("key") })
        #expect(!keys.contains { $0.lowercased().contains("credential") })
    }
}

private extension FakeAIRClient {
    func setSnapshotFailure() async {
        setSnapshotHandler { _, _, _ in
            throw AIRClientError.unexpectedResponse
        }
    }
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}
