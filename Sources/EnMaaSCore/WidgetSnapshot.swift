import Foundation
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
        public let requests: Int64
        public let totalTokens: Int64

        public init(spendUSD: Decimal, requests: Int64, totalTokens: Int64) {
            self.spendUSD = spendUSD
            self.requests = requests
            self.totalTokens = totalTokens
        }
    }

    public struct ModelShare: Equatable, Sendable, Codable {
        public let name: String
        public let spendUSD: Decimal
        public let requests: Int64
        public let totalTokens: Int64
        public let spendShare: Double
        public let requestShare: Double
        public let tokenShare: Double

        public init(
            name: String,
            spendUSD: Decimal,
            requests: Int64,
            totalTokens: Int64,
            spendShare: Double,
            requestShare: Double,
            tokenShare: Double
        ) {
            self.name = name
            self.spendUSD = spendUSD
            self.requests = requests
            self.totalTokens = totalTokens
            self.spendShare = spendShare
            self.requestShare = requestShare
            self.tokenShare = tokenShare
        }
    }

    public struct DailyPoint: Equatable, Sendable, Codable {
        public let day: Date
        public let spendUSD: Decimal
        public let requests: Int64
        public let totalTokens: Int64
        public let isPartial: Bool

        public init(
            day: Date,
            spendUSD: Decimal,
            requests: Int64,
            totalTokens: Int64,
            isPartial: Bool
        ) {
            self.day = day
            self.spendUSD = spendUSD
            self.requests = requests
            self.totalTokens = totalTokens
            self.isPartial = isPartial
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

    public var isEmpty: Bool {
        metrics.spendUSD == 0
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
                isPartial: row.partial
            )
        }
        .sorted { $0.day < $1.day }

        self.init(
            period: Period(start: snapshot.window.start, end: snapshot.window.end),
            dataThrough: snapshot.source.completeThrough ?? "unavailable",
            metrics: Metrics(
                spendUSD: metrics.estimatedSpendUSD,
                requests: metrics.requests,
                totalTokens: metrics.totalTokens
            ),
            modelShares: modelShares,
            dailySeries: dailySeries,
            refreshedAt: overview.refreshedAt,
            state: state,
            staleReason: staleReason
        )
    }
}

public struct WidgetSnapshotStore: Sendable {
    public let fileURL: URL
    private let fallbackFileURLs: [URL]
    private let onSuccessfulWrite: @Sendable () -> Void

    public init(
        fileURL: URL,
        onSuccessfulWrite: @escaping @Sendable () -> Void = {}
    ) {
        self.fileURL = fileURL
        self.fallbackFileURLs = []
        self.onSuccessfulWrite = onSuccessfulWrite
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
        self.onSuccessfulWrite = onSuccessfulWrite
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
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)

        let writtenURL = try write(data)
        onSuccessfulWrite()
        return writtenURL
    }

    private func write(_ data: Data) throws -> URL {
        var destination = fileURL
        for fallback in fallbackFileURLs {
            do {
                try Self.write(data, to: destination)
                return destination
            } catch let error as CocoaError where Self.isUnavailable(error) {
                destination = fallback
            }
        }
        try Self.write(data, to: destination)
        return destination
    }

    private static func isUnavailable(_ error: CocoaError) -> Bool {
        let underlying = error.underlying as NSError?
        if underlying?.domain == NSPOSIXErrorDomain,
           underlying?.code == Int(POSIXErrorCode.ENOTDIR.rawValue) {
            return true
        }
        return [.fileWriteNoPermission, .fileNoSuchFile, .fileWriteFileExists, .fileWriteVolumeReadOnly]
            .contains(error.code)
    }

    private static func write(_ data: Data, to fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }

    public func load() throws -> WidgetSnapshot? {
        var source = fileURL
        for fallback in fallbackFileURLs {
            do {
                if let snapshot = try Self.load(from: source) { return snapshot }
            } catch let error as CocoaError where error.code == .fileReadNoPermission {
                // A provisioned group can still be unavailable to the extension.
            }
            source = fallback
        }
        return try Self.load(from: source)
    }

    private static func load(from url: URL) throws -> WidgetSnapshot? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WidgetSnapshot.self, from: data)
    }

    private static let reloadWidgetTimelines: @Sendable () -> Void = {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
