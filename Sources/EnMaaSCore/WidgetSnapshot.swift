import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

public struct WidgetSnapshot: Equatable, Sendable, Codable {
    public enum State: String, Codable, Sendable {
        case ready
        case stale
        case partial
    }

    public struct Period: Equatable, Sendable, Codable {
        public let start: Date
        public let end: Date

        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }
    }

    public struct Metrics: Equatable, Sendable, Codable {
        public let spendUSD: Decimal
        public let costAvailable: Bool
        public let requests: Int64
        public let totalTokens: Int64

        public init(
            spendUSD: Decimal,
            requests: Int64,
            totalTokens: Int64,
            costAvailable: Bool = true
        ) {
            self.spendUSD = spendUSD
            self.requests = requests
            self.totalTokens = totalTokens
            self.costAvailable = costAvailable
        }

        private enum CodingKeys: String, CodingKey {
            case spendUSD = "spendUSD"
            case costAvailable = "costAvailable"
            case requests
            case totalTokens
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            spendUSD = try container.decode(Decimal.self, forKey: .spendUSD)
            costAvailable = try container.decodeIfPresent(Bool.self, forKey: .costAvailable) ?? true
            requests = try container.decode(Int64.self, forKey: .requests)
            totalTokens = try container.decode(Int64.self, forKey: .totalTokens)
        }
    }

    public struct ModelShare: Equatable, Sendable, Codable {
        public let name: String
        public let spendUSD: Decimal
        public let costAvailable: Bool
        public let requests: Int64
        public let totalTokens: Int64
        public let spendShare: Double
        public let requestShare: Double
        public let tokenShare: Double

        public init(
            name: String,
            spendUSD: Decimal,
            costAvailable: Bool = true,
            requests: Int64,
            totalTokens: Int64,
            spendShare: Double,
            requestShare: Double,
            tokenShare: Double
        ) {
            self.name = name
            self.spendUSD = spendUSD
            self.costAvailable = costAvailable
            self.requests = requests
            self.totalTokens = totalTokens
            self.spendShare = spendShare
            self.requestShare = requestShare
            self.tokenShare = tokenShare
        }

        private enum CodingKeys: String, CodingKey {
            case name
            case spendUSD
            case costAvailable
            case requests
            case totalTokens
            case spendShare
            case requestShare
            case tokenShare
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            spendUSD = try container.decode(Decimal.self, forKey: .spendUSD)
            costAvailable = try container.decodeIfPresent(Bool.self, forKey: .costAvailable) ?? true
            requests = try container.decode(Int64.self, forKey: .requests)
            totalTokens = try container.decode(Int64.self, forKey: .totalTokens)
            spendShare = try container.decode(Double.self, forKey: .spendShare)
            requestShare = try container.decode(Double.self, forKey: .requestShare)
            tokenShare = try container.decode(Double.self, forKey: .tokenShare)
        }
    }

    public struct DailyPoint: Equatable, Sendable, Codable {
        public let day: Date
        public let spendUSD: Decimal
        public let costAvailable: Bool
        public let requests: Int64
        public let totalTokens: Int64
        public let isPartial: Bool

        public init(
            day: Date,
            spendUSD: Decimal,
            requests: Int64,
            totalTokens: Int64,
            isPartial: Bool,
            costAvailable: Bool = true
        ) {
            self.day = day
            self.spendUSD = spendUSD
            self.requests = requests
            self.totalTokens = totalTokens
            self.isPartial = isPartial
            self.costAvailable = costAvailable
        }

        private enum CodingKeys: String, CodingKey {
            case day
            case spendUSD
            case costAvailable
            case requests
            case totalTokens
            case isPartial
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            day = try container.decode(Date.self, forKey: .day)
            spendUSD = try container.decode(Decimal.self, forKey: .spendUSD)
            costAvailable = try container.decodeIfPresent(Bool.self, forKey: .costAvailable) ?? true
            requests = try container.decode(Int64.self, forKey: .requests)
            totalTokens = try container.decode(Int64.self, forKey: .totalTokens)
            isPartial = try container.decode(Bool.self, forKey: .isPartial)
        }
    }

    public let period: Period
    public let dataThrough: String
    public let metrics: Metrics
    public let modelShares: [ModelShare]
    public let dailySeries: [DailyPoint]
    public let refreshedAt: Date
    public let state: State
    public let staleReason: String?

    public var costAvailable: Bool { metrics.costAvailable }

    public var isEmpty: Bool {
            metrics.spendUSD == .zero
            && metrics.requests == 0
            && metrics.totalTokens == 0
            && modelShares.isEmpty
            && dailySeries.isEmpty
    }

    public init(
        period: Period,
        dataThrough: String,
        metrics: Metrics,
        modelShares: [ModelShare],
        dailySeries: [DailyPoint],
        refreshedAt: Date,
        state: State,
        staleReason: String?
    ) {
        self.period = period
        self.dataThrough = dataThrough
        self.metrics = metrics
        self.modelShares = modelShares
        self.dailySeries = dailySeries
        self.refreshedAt = refreshedAt
        self.state = state
        self.staleReason = staleReason
    }

    public init(
        overview: PersonalOverview,
        state: State,
        staleReason: String? = nil
    ) {
        let snapshot = overview.enmaasMTD
        let metrics = snapshot.metrics
        let costAvailable = snapshot.report.canDisplayEstimatedUSD
        let totalSpend = metrics.estimatedSpendUSD
        let totalRequests = metrics.requests
        let totalTokens = metrics.totalTokens

        func decimalShare(_ value: Decimal, of total: Decimal) -> Double {
            guard total > 0 else { return 0 }
            return NSDecimalNumber(decimal: value / total).doubleValue
        }

        func integerShare(_ value: Int64, of total: Int64) -> Double {
            guard total > 0 else { return 0 }
            return Double(value) / Double(total)
        }

        let modelShares = snapshot.modelRows
            .sorted { $0.metrics.estimatedSpendUSD > $1.metrics.estimatedSpendUSD }
            .map { row in
                ModelShare(
                    name: row.model,
                    spendUSD: row.metrics.estimatedSpendUSD,
                    costAvailable: costAvailable,
                    requests: row.metrics.requests,
                    totalTokens: row.metrics.totalTokens,
                    spendShare: decimalShare(row.metrics.estimatedSpendUSD, of: totalSpend),
                    requestShare: integerShare(row.metrics.requests, of: totalRequests),
                    tokenShare: integerShare(row.metrics.totalTokens, of: totalTokens)
                )
            }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"

        let dailySeries: [DailyPoint] = snapshot.dailyRows.compactMap { row in
            guard let day = formatter.date(from: row.day) else { return nil }
            return DailyPoint(
                day: day,
                spendUSD: row.metrics.estimatedSpendUSD,
                requests: row.metrics.requests,
                totalTokens: row.metrics.totalTokens,
                isPartial: row.partial,
                costAvailable: costAvailable
            )
        }
        .sorted { $0.day < $1.day }

        self.init(
            period: Period(start: snapshot.window.start, end: snapshot.window.end),
            dataThrough: snapshot.source.completeThrough ?? "unavailable",
            metrics: Metrics(
                spendUSD: metrics.estimatedSpendUSD,
                requests: metrics.requests,
                totalTokens: metrics.totalTokens,
                costAvailable: costAvailable
            ),
            modelShares: modelShares,
            dailySeries: dailySeries,
            refreshedAt: overview.refreshedAt,
            state: state,
            staleReason: staleReason
        )
    }
}

public struct WidgetSnapshotGeneration: Codable, Equatable, Sendable {
    fileprivate let id: UUID
}

public enum WidgetSnapshotInvalidation: Equatable, Sendable {
    case cleared(WidgetSnapshotGeneration)
    case incomplete
}

public enum WidgetSnapshotStorageIssue: Error, Equatable, Sendable {
    case cannotClear
    case cannotWrite
    case supersededGeneration

    public var message: String {
        switch self {
        case .cannotClear: "Could not clear local widget data"
        case .cannotWrite, .supersededGeneration: "Could not update local widget data"
        }
    }
}

public struct WidgetSnapshotStore: Sendable {
    public let fileURL: URL
    private let fallbackFileURLs: [URL]
    private let reloadTimelines: @Sendable () -> Void
    private let writerLockURL: URL
    private static let snapshotLimit = 2 * 1024 * 1024

    private var candidates: [URL] { [fileURL] + fallbackFileURLs }

    public init(
        fileURL: URL,
        onSuccessfulWrite: @escaping @Sendable () -> Void = {}
    ) {
        self.fileURL = fileURL
        self.fallbackFileURLs = []
        self.writerLockURL = fileURL.appendingPathExtension("lock")
        self.reloadTimelines = onSuccessfulWrite
    }

    init(
        groupFileURL: URL?,
        widgetFileURL: URL,
        applicationSupportFileURL: URL? = nil,
        onSuccessfulWrite: @escaping @Sendable () -> Void = {}
    ) {
        self.fileURL = groupFileURL ?? widgetFileURL
        self.fallbackFileURLs = (groupFileURL == nil ? [] : [widgetFileURL])
            + (applicationSupportFileURL.map { [$0] } ?? [])
        self.writerLockURL = (applicationSupportFileURL ?? widgetFileURL).appendingPathExtension("lock")
        self.reloadTimelines = onSuccessfulWrite
    }

    public static let appGroupIdentifier = "group.com.akundu.enmaas-menubar.shared"
    private static let widgetBundleIdentifier = "com.akundu.enmaas-menubar.widget"
    private static let snapshotFilename = "widget-snapshot.json"

    public static var defaultFileURL: URL { Self.default.fileURL }

    public static let `default`: WidgetSnapshotStore = {
        #if os(macOS)
        // Prefer the group for provisioned builds when macOS resolves it. Use the
        // widget's container next (first for ad-hoc builds), then the app's own
        // Application Support directory if the widget location is unavailable.
        return WidgetSnapshotStore(
            groupFileURL: groupSnapshotFileURL(appBundleURL: Bundle.main.bundleURL),
            widgetFileURL: widgetContainerFileURL(userHome: FileManager.default.homeDirectoryForCurrentUser),
            applicationSupportFileURL: applicationSupportFileURL,
            onSuccessfulWrite: reloadWidgetTimelines
        )
        #else
        return WidgetSnapshotStore(fileURL: applicationSupportFileURL)
        #endif
    }()

    #if os(macOS)
    public static var widgetReader: WidgetSnapshotStore {
        let appBundleURL = Bundle.main.bundleURL
            .deletingLastPathComponent() // PlugIns
            .deletingLastPathComponent() // Contents
            .deletingLastPathComponent() // Host app
        let sandboxHome = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return WidgetSnapshotStore(
            groupFileURL: groupSnapshotFileURL(appBundleURL: appBundleURL),
            widgetFileURL: snapshotFileURL(in: sandboxHome)
        )
    }

    private static func groupSnapshotFileURL(appBundleURL: URL) -> URL? {
        let appContents = appBundleURL.appendingPathComponent("Contents", isDirectory: true)
        let widgetContents = appContents
            .appendingPathComponent("PlugIns/EnMaaSWidget.appex/Contents", isDirectory: true)
        let profileName = "embedded.provisionprofile"
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: appContents.appendingPathComponent(profileName).path),
              fileManager.fileExists(atPath: widgetContents.appendingPathComponent(profileName).path)
        else { return nil }

        return fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent(snapshotFilename)
    }
    #endif

    static func widgetContainerFileURL(userHome: URL) -> URL {
        let sandboxHome = userHome.appendingPathComponent("Library/Containers", isDirectory: true)
            .appendingPathComponent(widgetBundleIdentifier, isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
        return snapshotFileURL(in: sandboxHome)
    }

    static func snapshotFileURL(in sandboxHome: URL) -> URL {
        sandboxHome.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(snapshotFilename)
    }

    private static let applicationSupportFileURL: URL = {
        let fileManager = FileManager.default
        #if os(macOS)
        let directory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #else
        let directory = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share", isDirectory: true)
        #endif
        return directory.appendingPathComponent("com.akundu.enmaas-menubar", isDirectory: true)
            .appendingPathComponent(snapshotFilename)
    }()

    @discardableResult
    public func save(_ snapshot: WidgetSnapshot) throws -> URL {
        try save(snapshot, generation: nil)
    }

    @discardableResult
    public func save(_ snapshot: WidgetSnapshot, generation: WidgetSnapshotGeneration) throws -> URL {
        try save(snapshot, generation: Optional(generation))
    }

    private func save(_ snapshot: WidgetSnapshot, generation: WidgetSnapshotGeneration?) throws -> URL {
        let written: URL
        do {
            written = try OwnerOnlyFile.withExclusiveLock(at: writerLockURL) {
                try publish(snapshot, generation: generation)
            }
        } catch let issue as WidgetSnapshotStorageIssue {
            throw issue
        } catch {
            throw WidgetSnapshotStorageIssue.cannotWrite
        }
        reloadTimelines()
        return written
    }

    private func publish(_ snapshot: WidgetSnapshot, generation: WidgetSnapshotGeneration?) throws -> URL {
        let current = latestStoredMarker()
        if let generation {
            guard current?.generation == generation else { throw WidgetSnapshotStorageIssue.supersededGeneration }
        } else if let current, current.publication == nil {
            throw WidgetSnapshotStorageIssue.supersededGeneration
        }
        let publication = UUID()
        let marker = Marker(
            revision: Self.nextRevision(after: current?.revision),
            generation: generation ?? current?.generation ?? WidgetSnapshotGeneration(id: UUID()),
            publication: publication
        )
        let record = Record(publication: publication, snapshot: snapshot)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let markerData = try encoder.encode(marker)
        let data = try encoder.encode(record)
        guard data.count <= Self.snapshotLimit else { throw WidgetSnapshotStorageIssue.cannotWrite }

        for url in candidates {
            do {
                try OwnerOnlyFile.write(data, to: url)
                try OwnerOnlyFile.write(markerData, to: Self.markerURL(for: url))
                return url
            } catch {
                // Trying the next location keeps the previous publication valid
                // only if its record still matches its marker.
                continue
            }
        }
        throw WidgetSnapshotStorageIssue.cannotWrite
    }

    /// Revoke prior publications before removing their payloads.
    public func invalidate() -> WidgetSnapshotInvalidation {
        let outcome = (try? OwnerOnlyFile.withExclusiveLock(at: writerLockURL, revokeSnapshots)) ?? .incomplete
        reloadTimelines()
        return outcome
    }

    private func revokeSnapshots() -> WidgetSnapshotInvalidation {
        let generation = WidgetSnapshotGeneration(id: UUID())
        let marker = Marker(
            revision: Self.nextRevision(after: latestStoredMarker()?.revision),
            generation: generation,
            publication: nil
        )
        guard let data = try? JSONEncoder().encode(marker) else { return .incomplete }

        var incomplete = false
        var wroteRevocation = false
        for url in candidates {
            let markerURL = Self.markerURL(for: url)
            do {
                try OwnerOnlyFile.write(data, to: markerURL)
                wroteRevocation = true
            } catch {
                // An absent location cannot expose a snapshot. A location we cannot
                // inspect may contain one and must be reported as incomplete.
                if !Self.isAbsent(url) || !Self.isAbsent(markerURL) {
                    incomplete = true
                    // A directory can deny replacement while its existing marker
                    // is writable. An empty marker makes readers fail closed.
                    try? OwnerOnlyFile.emptyExistingFile(markerURL)
                }
            }
        }
        for url in candidates {
            do {
                try OwnerOnlyFile.remove(url)
            } catch {
                if !Self.isAbsent(url) { incomplete = true }
            }
        }
        return incomplete || !wroteRevocation ? .incomplete : .cleared(generation)
    }

    public func load() throws -> WidgetSnapshot? {
        guard let (marker, url) = try latestReadableMarker(), let publication = marker.publication,
              let data = try OwnerOnlyFile.read(url, limit: Self.snapshotLimit)
        else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try decoder.decode(Record.self, from: data)
        guard record.publication == publication,
              let (current, currentURL) = try latestReadableMarker(), current == marker, currentURL == url
        else { return nil }
        return record.snapshot
    }

    private func latestReadableMarker() throws -> (Marker, URL)? {
        var latest: (Marker, URL)?
        for url in candidates {
            if let marker = try Self.readMarker(for: url), marker.revision > (latest?.0.revision ?? 0) {
                latest = (marker, url)
            }
        }
        return latest
    }

    private func latestStoredMarker() -> Marker? {
        candidates.compactMap { try? Self.readMarker(for: $0) }.max { $0.revision < $1.revision }
    }

    private static func readMarker(for url: URL) throws -> Marker? {
        let markerURL = markerURL(for: url)
        do {
            guard let data = try OwnerOnlyFile.read(markerURL, limit: 4096) else { return nil }
            let marker = try JSONDecoder().decode(Marker.self, from: data)
            guard marker.version == 1 else { throw WidgetSnapshotStorageIssue.cannotWrite }
            return marker
        } catch {
            if isAbsent(markerURL) { return nil }
            throw error
        }
    }

    private static func markerURL(for url: URL) -> URL {
        url.appendingPathExtension("state")
    }

    private static func nextRevision(after prior: Int64?) -> Int64 {
        max(Int64(Date().timeIntervalSince1970 * 1_000_000), min(prior ?? 0, Int64.max - 1) + 1)
    }

    private static func isAbsent(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    private struct Marker: Codable, Equatable {
        var version = 1
        let revision: Int64
        let generation: WidgetSnapshotGeneration
        let publication: UUID?
    }

    private struct Record: Codable {
        let publication: UUID
        let snapshot: WidgetSnapshot
    }

    private static let reloadWidgetTimelines: @Sendable () -> Void = {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
