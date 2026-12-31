@testable import EnMaaSCore
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Testing

private final class SnapshotWriteProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var writeCount = 0
    private var fileExistedWhenNotified = false
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func recordSuccessfulWrite() {
        lock.withLock {
            writeCount += 1
            fileExistedWhenNotified = FileManager.default.fileExists(atPath: fileURL.path)
        }
    }

    var observation: (count: Int, fileExisted: Bool) {
        lock.withLock { (writeCount, fileExistedWhenNotified) }
    }
}

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0,
    minute: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func makeSnapshot(
    state: WidgetSnapshot.State = .ready,
    staleReason: String? = nil
) -> WidgetSnapshot {
    WidgetSnapshot(
        period: WidgetSnapshot.Period(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ),
        dataThrough: "2026-12-30",
        metrics: WidgetSnapshot.Metrics(
            spendUSD: Decimal(string: "128.40")!,
            requests: 8_400,
            totalTokens: 1_200_000_000
        ),
        modelShares: [
            WidgetSnapshot.ModelShare(
                name: "Model alpha",
                spendUSD: Decimal(string: "64.20")!,
                requests: 2_400,
                totalTokens: 410_000_000,
                spendShare: 0.5,
                requestShare: 2.0 / 7.0,
                tokenShare: 41.0 / 120.0
            ),
            WidgetSnapshot.ModelShare(
                name: "Model beta",
                spendUSD: Decimal(string: "32.10")!,
                requests: 1_800,
                totalTokens: 310_000_000,
                spendShare: 0.25,
                requestShare: 3.0 / 14.0,
                tokenShare: 31.0 / 120.0
            ),
        ],
        dailySeries: [
            WidgetSnapshot.DailyPoint(
                day: utcDate(2026, 12, 29),
                spendUSD: Decimal(string: "10.00")!,
                requests: 100,
                totalTokens: 10_000,
                isPartial: false
            ),
            WidgetSnapshot.DailyPoint(
                day: utcDate(2026, 12, 30),
                spendUSD: Decimal(string: "12.00")!,
                requests: 120,
                totalTokens: 12_000,
                isPartial: false
            ),
            WidgetSnapshot.DailyPoint(
                day: utcDate(2026, 12, 31),
                spendUSD: Decimal(string: "3.00")!,
                requests: 30,
                totalTokens: 3_000,
                isPartial: true
            ),
        ],
        refreshedAt: utcDate(2026, 12, 31, hour: 10, minute: 8),
        state: state,
        staleReason: staleReason
    )
}

private func makeStore() throws -> (WidgetSnapshotStore, URL) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let fileURL = directory.appendingPathComponent("widget-snapshot.json")
    return (WidgetSnapshotStore(fileURL: fileURL), fileURL)
}

private func collectJSONKeys(_ value: Any) -> Set<String> {
    if let dictionary = value as? [String: Any] {
        var keys = Set(dictionary.keys)
        for child in dictionary.values {
            keys.formUnion(collectJSONKeys(child))
        }
        return keys
    }

    if let array = value as? [Any] {
        var keys = Set<String>()
        for child in array {
            keys.formUnion(collectJSONKeys(child))
        }
        return keys
    }

    return []
}

struct WidgetSnapshotTests {
    @Test func unexpectedCostMetadataSuppressesEveryMonetaryProjectionButKeepsCounts() throws {
        let report = try decodeUsageFixture("unexpected-cost")
        let now = utcDate(2026, 12, 31, hour: 10, minute: 8)
        let window = try UsageSelection.thisMonth.window(now: now)
        let snapshot = UsageSnapshot(
            identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
            window: window,
            report: report,
            metrics: report.metrics,
            modelRows: [
                ModelUsageRow(
                    model: "synthetic-model",
                    provider: "synthetic-provider",
                    metrics: report.metrics,
                    activeUsers: 1
                )
            ],
            providerRows: [],
            dailyRows: [
                DailyUsageRow(
                    day: "2026-12-30",
                    partial: false,
                    metrics: report.metrics
                )
            ],
            source: report.source,
            refreshedAt: now
        )
        let overview = PersonalOverview(
            enmaasMTD: snapshot,
            platforms: [],
            refreshedAt: now
        )

        let widgetSnapshot = WidgetSnapshot(overview: overview, state: .ready)

        #expect(!widgetSnapshot.costAvailable)
        #expect(widgetSnapshot.metrics.spendUSD == Decimal(string: "8.90")!)
        #expect(widgetSnapshot.metrics.requests == 1)
        #expect(widgetSnapshot.metrics.totalTokens == 4)
        #expect(widgetSnapshot.modelShares.map(\.spendUSD) == [Decimal(string: "8.90")!])
        #expect(widgetSnapshot.modelShares.map(\.requests) == [1])
        #expect(widgetSnapshot.dailySeries.map(\.spendUSD) == [Decimal(string: "8.90")!])
        #expect(widgetSnapshot.dailySeries.map(\.costAvailable) == [false])
        #expect(widgetSnapshot.dailySeries.map(\.requests) == [1])
    }

    @Test func testSnapshotStoreCreatesTheWidgetContainerWhenMissing() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let widgetHome = directory.appendingPathComponent(
            "Library/Containers/com.akundu.enmaas-menubar.widget/Data", isDirectory: true
        )
        let widgetFile = WidgetSnapshotStore.widgetContainerFileURL(userHome: directory)
        let fallbackFile = directory.appendingPathComponent("widget-snapshot.json")
        let store = WidgetSnapshotStore(
            groupFileURL: nil,
            widgetFileURL: widgetFile,
            applicationSupportFileURL: fallbackFile
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let snapshot = makeSnapshot()
        let writtenFile = try store.save(snapshot)
        let readerFile = WidgetSnapshotStore.snapshotFileURL(in: widgetHome)
        let decoded = try WidgetSnapshotStore(fileURL: readerFile).load()

        #expect(writtenFile == readerFile)
        #expect(decoded == snapshot)
        for folder in [widgetHome, widgetFile.deletingLastPathComponent()] {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
            #expect(attributes[.posixPermissions] as? Int == 0o700)
        }
        #expect(!FileManager.default.fileExists(atPath: fallbackFile.path))
    }

    @Test func testProvisionedStorePrefersTheAppGroupAndReadsTheWidgetFallback() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let groupFile = directory.appendingPathComponent("group", isDirectory: true)
            .appendingPathComponent("widget-snapshot.json")
        let widgetFile = WidgetSnapshotStore.widgetContainerFileURL(userHome: directory)
        let store = WidgetSnapshotStore(groupFileURL: groupFile, widgetFileURL: widgetFile)
        let snapshot = makeSnapshot()
        defer { try? FileManager.default.removeItem(at: directory) }

        try WidgetSnapshotStore(fileURL: widgetFile).save(snapshot)
        #expect(try store.load() == snapshot)

        #expect(try store.save(snapshot) == groupFile)
        try FileManager.default.removeItem(at: widgetFile)
        #expect(try store.load() == snapshot)
    }

    @Test func testProvisionedStoreWritesToTheWidgetContainerWhenTheGroupIsUnavailable() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let groupContainer = directory.appendingPathComponent("group", isDirectory: true)
        let groupFile = groupContainer.appendingPathComponent("widget-snapshot.json")
        let widgetFile = WidgetSnapshotStore.widgetContainerFileURL(userHome: directory)
        let store = WidgetSnapshotStore(groupFileURL: groupFile, widgetFileURL: widgetFile)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: groupContainer, options: .withoutOverwriting)

        #expect(try store.save(makeSnapshot()) == widgetFile)
    }

    @Test func testSnapshotStoreFallsBackWhenItCannotCreateTheWidgetContainer() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let widgetContainer = directory.appendingPathComponent("widget", isDirectory: true)
        let widgetFile = widgetContainer.appendingPathComponent("widget-snapshot.json")
        let fallbackFile = directory.appendingPathComponent("widget-snapshot.json")
        let probe = SnapshotWriteProbe(fileURL: fallbackFile)
        let store = WidgetSnapshotStore(
            groupFileURL: nil,
            widgetFileURL: widgetFile,
            applicationSupportFileURL: fallbackFile
        ) {
            probe.recordSuccessfulWrite()
        }
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: widgetContainer, options: .withoutOverwriting)

        let writtenFile = try store.save(makeSnapshot())

        #expect(writtenFile == fallbackFile)
        #expect(probe.observation.count == 1)
        #expect(probe.observation.fileExisted)
    }

    @Test func testSuccessfulSnapshotWriteTriggersTimelineReloadAfterFileIsWritten() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = directory.appendingPathComponent("widget-snapshot.json")
        let probe = SnapshotWriteProbe(fileURL: fileURL)
        let store = WidgetSnapshotStore(fileURL: fileURL) {
            probe.recordSuccessfulWrite()
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        try store.save(makeSnapshot())

        #expect(probe.observation.count == 1)
        #expect(probe.observation.fileExisted)
    }

    @Test func testSnapshotRoundTripsThroughJSON() throws {
        let snapshot = makeSnapshot()
        let (store, _) = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }

        try store.save(snapshot)
        let decoded = try store.load()

        #expect(decoded == snapshot)
    }

    @Test func testSnapshotExcludesAllCredentialMaterial() throws {
        let snapshot = makeSnapshot()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let object = try JSONSerialization.jsonObject(with: data)
        let keys = collectJSONKeys(object)

        #expect(keys == [
            "period",
            "start",
            "end",
            "dataThrough",
            "metrics",
            "spendUSD",
            "costAvailable",
            "requests",
            "totalTokens",
            "modelShares",
            "name",
            "spendShare",
            "requestShare",
            "tokenShare",
            "dailySeries",
            "day",
            "isPartial",
            "refreshedAt",
            "state",
        ])
        #expect(!keys.contains { key in
            [
                "credential",
                "credentials",
                "cookie",
                "cookies",
                "apiKey",
                "api_key",
                "authorization",
                "secret",
                "password",
                "bearer",
                "session",
                "key",
            ].contains(key.lowercased())
        })
    }

    @Test func testStaleMetadataPersistedWithSnapshot() throws {
        let snapshot = makeSnapshot(
            state: .stale,
            staleReason: "Refresh failed"
        )
        let (store, fileURL) = try makeStore()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }

        try store.save(snapshot)
        let decoded = try store.load()
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let permissions = attributes[.posixPermissions] as? Int

        #expect(decoded?.state == .stale)
        #expect(decoded?.staleReason == "Refresh failed")
        #expect(permissions == 0o600)
    }

    @Test func testEmptyDataSnapshotDecodesWithEmptyState() throws {
        let snapshot = WidgetSnapshot(
            period: WidgetSnapshot.Period(
                start: utcDate(2026, 12, 1),
                end: utcDate(2026, 12, 31)
            ),
            dataThrough: "unavailable",
            metrics: WidgetSnapshot.Metrics(
                spendUSD: Decimal.zero,
                requests: 0,
                totalTokens: 0
            ),
            modelShares: [],
            dailySeries: [],
            refreshedAt: utcDate(2026, 12, 31, hour: 10, minute: 8),
            state: .ready,
            staleReason: nil
        )
        let (store, _) = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }

        try store.save(snapshot)
        let decoded = try store.load()

        #expect(decoded?.isEmpty == true)
        #expect(decoded?.state == .ready)
        #expect(decoded?.modelShares.isEmpty == true)
        #expect(decoded?.dailySeries.isEmpty == true)
    }
}

extension WidgetSnapshotTests {
    @Test func newerFallbackWinsOverStalePreferredCopy() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferred = directory.appending(path: "group/widget-snapshot.json")
        let fallback = directory.appending(path: "widget/widget-snapshot.json")
        let old = makeSnapshot(state: .stale)
        let latest = makeSnapshot(state: .ready)
        try WidgetSnapshotStore(fileURL: preferred).save(old)
        try WidgetSnapshotStore(fileURL: fallback).save(latest)
        let reader = WidgetSnapshotStore(groupFileURL: preferred, widgetFileURL: fallback)
        #expect(try reader.load() == latest)
    }

    @Test func readsRejectUnversionedSnapshotsFromOlderAppVersions() throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(makeSnapshot()).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try store.load() == nil)
    }
}

extension WidgetSnapshotTests {
    @Test func invalidationRevokesAllCopiesAndRejectsTheSupersededWriter() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferred = directory.appending(path: "group/widget-snapshot.json")
        let fallback = directory.appending(path: "widget/widget-snapshot.json")
        let applicationSupport = directory.appending(path: "app/widget-snapshot.json")
        let probe = SnapshotWriteProbe(fileURL: preferred)
        let store = WidgetSnapshotStore(
            groupFileURL: preferred, widgetFileURL: fallback, applicationSupportFileURL: applicationSupport
        ) { probe.recordSuccessfulWrite() }

        guard case .cleared(let oldGeneration) = store.invalidate() else {
            Issue.record("Initial widget invalidation failed")
            return
        }
        let oldSnapshot = makeSnapshot(state: .stale)
        try store.save(oldSnapshot, generation: oldGeneration)
        try WidgetSnapshotStore(fileURL: fallback).save(oldSnapshot, generation: oldGeneration)
        try WidgetSnapshotStore(fileURL: applicationSupport).save(oldSnapshot, generation: oldGeneration)
        for file in [preferred, fallback, applicationSupport] {
            #expect(FileManager.default.fileExists(atPath: file.path))
        }

        guard case .cleared(let current) = store.invalidate() else {
            Issue.record("Widget invalidation failed")
            return
        }
        #expect(current != oldGeneration)
        #expect(try store.load() == nil)
        #expect(probe.observation.count == 3)
        #expect(!probe.observation.fileExisted)
        for file in [preferred, fallback, applicationSupport] {
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }

        #expect(throws: WidgetSnapshotStorageIssue.supersededGeneration) {
            try store.save(oldSnapshot, generation: oldGeneration)
        }
        let currentSnapshot = makeSnapshot()
        try store.save(currentSnapshot, generation: current)
        #expect(try store.load() == currentSnapshot)
    }

    @Test func blockedWidgetWriteReturnsTypedFailureAndLeavesNoReadableSnapshot() throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        guard case .cleared(let generation) = store.invalidate() else {
            Issue.record("Initial widget invalidation failed")
            return
        }
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: WidgetSnapshotStorageIssue.cannotWrite) {
            try store.save(makeSnapshot(), generation: generation)
        }
        #expect(try store.load() == nil)
    }
}

extension WidgetSnapshotTests {
    @Test(.enabled(if: geteuid() != 0))
    func readOnlyParentCannotLeaveThePreviousPublicationReadable() throws {
        let (store, file) = try makeStore()
        let parent = file.deletingLastPathComponent()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
            try? FileManager.default.removeItem(at: parent)
        }
        try store.save(makeSnapshot())
        #expect(try store.load() != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)

        #expect(store.invalidate() == .incomplete)
        let reader = WidgetSnapshotStore(fileURL: file)
        #expect((try? reader.load()) == nil)
    }
}
