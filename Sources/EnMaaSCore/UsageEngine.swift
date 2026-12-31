import Foundation

public enum EngineState: Equatable, Sendable {
    case needsSetup
    case loading
    case ready(PersonalOverview)
    case stale(PersonalOverview, reason: String)
    case failed(String)
}

public actor UsageEngine {
    public static let refreshIntervalSeconds: TimeInterval = 300
    private static let signInMessage = "Sign-in required"
    public static let airOriginNotConfiguredMessage =
        "AIR origin not configured — set ENMAAS_AIR_ORIGIN or create ~/.config/enmaas-menubar/config.json"

    public private(set) var state: EngineState = .needsSetup {
        didSet { publishPresentation() }
    }
    public private(set) var selection: UsageSelection
    public private(set) var snapshot: UsageSnapshot?

    private let credentials: CredentialAccess
    private let reportingClient: any AIRReporting
    private let clock: @Sendable () async -> Date
    private let timerSleep: @Sendable (TimeInterval) async throws -> Void
    private let widgetSnapshotStore: WidgetSnapshotStore?
    private var observers: [UUID: AsyncStream<EngineState>.Continuation] = [:]
    private var latestOverview: PersonalOverview?
    private var activeRefresh: Task<Void, Never>?
    private var activeOverviewRefresh: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var generation = 0
    private var credentialRevision = 0
    private var replacementAttempt = 0
    private var presentationRevision = 0
    private var automaticRefreshSuspended = false
    private var lastRefreshAt: Date?

    public init(
        credentialStore: any CredentialStoring = DefaultCredentialStore.make(),
        reportingClient: any AIRReporting,
        selection: UsageSelection = .today,
        clock: @escaping @Sendable () async -> Date = { Date() },
        widgetSnapshotStore: WidgetSnapshotStore? = nil
    ) {
        self.init(
            credentialStore: credentialStore,
            reportingClient: reportingClient,
            selection: selection,
            clock: clock,
            timerSleep: { try await Task.sleep(for: .seconds($0)) },
            widgetSnapshotStore: widgetSnapshotStore
        )
    }

    init(
        credentialStore: any CredentialStoring,
        reportingClient: any AIRReporting,
        selection: UsageSelection = .today,
        clock: @escaping @Sendable () async -> Date,
        timerSleep: @escaping @Sendable (TimeInterval) async throws -> Void,
        widgetSnapshotStore: WidgetSnapshotStore? = nil
    ) {
        self.credentials = CredentialAccess(store: credentialStore)
        self.reportingClient = reportingClient
        self.selection = selection
        self.clock = clock
        self.timerSleep = timerSleep
        #if os(macOS)
        self.widgetSnapshotStore = widgetSnapshotStore
            ?? (Bundle.main.bundleIdentifier == "com.akundu.enmaas-menubar" ? .default : nil)
        #else
        self.widgetSnapshotStore = widgetSnapshotStore
        #endif
    }

    deinit {
        timer?.cancel()
        activeRefresh?.cancel()
        activeOverviewRefresh?.cancel()
        for observer in observers.values {
            observer.finish()
        }
    }

    public func states() -> AsyncStream<EngineState> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: EngineState.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        observers[id] = continuation
        continuation.yield(state)
        return stream
    }

    public func start() async {
        guard timer == nil else { return }
        timer = Task { [weak self, timerSleep] in
            var delay = Self.refreshIntervalSeconds
            while !Task.isCancelled {
                do {
                    try await timerSleep(delay)
                } catch {
                    break
                }
                guard !Task.isCancelled, let nextDelay = await self?.timerTick() else { break }
                delay = nextDelay
            }
        }
        await refreshUsingClock()
    }

    public func refresh() async {
        synchronizeCredentialRemoval()
        if let activeRefresh {
            await activeRefresh.value
            return
        }

        let refreshGeneration = generation
        let revision = credentialRevision
        let requestedSelection = selection
        if !(reportingClient is any AIROverviewReporting) {
            state = .loading
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh(
                generation: refreshGeneration,
                credentialRevision: revision,
                selection: requestedSelection
            )
        }
        activeRefresh = task
        await task.value
    }

    @discardableResult
    public func overview() async -> PersonalOverview? {
        synchronizeCredentialRemoval()
        if let activeOverviewRefresh {
            await activeOverviewRefresh.value
        } else {
            let refreshGeneration = generation
            let revision = credentialRevision
            state = .loading
            let task = Task { [weak self] in
                guard let self else { return }
                await self.performOverviewRefresh(generation: refreshGeneration, credentialRevision: revision)
            }
            activeOverviewRefresh = task
            await task.value
        }
        synchronizeCredentialRemoval()
        return automaticRefreshSuspended ? nil : latestOverview
    }

    public func refreshIfDue(now: Date) async {
        synchronizeCredentialRemoval()
        guard !automaticRefreshSuspended else { return }
        if let lastRefreshAt, now.timeIntervalSince(lastRefreshAt) < Self.refreshIntervalSeconds {
            return
        }
        await refresh()
    }

    public func setSelection(_ selection: UsageSelection) async {
        if updateSelection(selection) {
            await refreshUsingClock()
        }
    }

    public func preferencesDidChange() async {
        invalidateRefresh()
        await refreshUsingClock()
    }

    public func replaceCredential(_ key: String) async throws {
        synchronizeCredentialRemoval()
        let revision = credentialRevision
        replacementAttempt += 1
        let attempt = replacementAttempt
        do {
            _ = try await reportingClient.identity(key: key)
            try Task.checkCancellation()
            guard attempt == replacementAttempt else { throw CancellationError() }
            let updatedRevision = try credentials.save(key, replacing: revision)
            resetAccount(revision: updatedRevision)
        } catch {
            if attempt == replacementAttempt, credentials.revision == revision,
               !(error is CancellationError) {
                recordFailure(error)
            }
            throw error
        }
        await refresh()
    }

    public func removeCredential() throws {
        try credentials.remove()
        synchronizeCredentialRemoval()
    }

    // Settings exposes a synchronous throwing removal API on macOS.
    package nonisolated func removeCredentialImmediately() throws -> Task<Void, Never> {
        try credentials.remove()
        return Task { await synchronizeCredentialRemoval() }
    }

    package var presentation: (
        state: EngineState,
        snapshot: UsageSnapshot?,
        overview: PersonalOverview?,
        unauthorized: Bool,
        revision: Int
    ) {
        (
            state, snapshot, latestOverview,
            automaticRefreshSuspended && state == .failed(Self.signInMessage),
            presentationRevision
        )
    }

    @discardableResult
    package func updateSelection(_ selection: UsageSelection) -> Bool {
        guard self.selection != selection else { return false }
        self.selection = selection
        invalidateRefresh()
        snapshot = nil
        if !(reportingClient is any AIROverviewReporting) {
            latestOverview = nil
        }
        state = automaticRefreshSuspended ? .failed(Self.signInMessage) : .loading
        return true
    }

    private func publishPresentation() {
        presentationRevision += 1
        for observer in observers.values {
            observer.yield(state)
        }
    }

    private func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    package func refreshUsingClock() async {
        let now = await clock()
        await refreshIfDue(now: now)
    }

    private func timerTick() async -> TimeInterval {
        let now = await clock()
        synchronizeCredentialRemoval()
        if let lastRefreshAt {
            let remaining = Self.refreshIntervalSeconds - now.timeIntervalSince(lastRefreshAt)
            if remaining > 0 {
                return min(Self.refreshIntervalSeconds, remaining)
            }
        }
        await refreshIfDue(now: now)
        return Self.refreshIntervalSeconds
    }

    private func invalidateRefresh() {
        generation += 1
        activeRefresh?.cancel()
        activeRefresh = nil
        activeOverviewRefresh?.cancel()
        activeOverviewRefresh = nil
        lastRefreshAt = nil
    }

    private func synchronizeCredentialRemoval() {
        let revision = credentials.revision
        guard revision != credentialRevision else { return }
        resetAccount(revision: revision)
        state = .needsSetup
    }

    private func resetAccount(revision: Int) {
        invalidateRefresh()
        credentialRevision = revision
        snapshot = nil
        latestOverview = nil
        automaticRefreshSuspended = false
    }

    private func performRefresh(
        generation refreshGeneration: Int,
        credentialRevision revision: Int,
        selection: UsageSelection
    ) async {
        guard isCurrent(generation: refreshGeneration, credentialRevision: revision) else { return }
        defer {
            if generation == refreshGeneration {
                activeRefresh = nil
            }
        }
        do {
            guard let key = try credentials.load(revision: revision) else {
                showSetup()
                return
            }
            let now = await clock()
            try Task.checkCancellation()
            if reportingClient is any AIROverviewReporting {
                async let selectedSnapshot = Self.optionalEndpoint {
                    try await reportingClient.snapshot(key: key, selection: selection, now: now)
                }
                await overview()
                let fetched = try await selectedSnapshot
                guard isCurrent(generation: refreshGeneration, credentialRevision: revision),
                      !automaticRefreshSuspended, let fetched else { return }
                snapshot = fetched
                publishPresentation()
                return
            }

            // Keep the selected-range presentation for clients that only implement AIRReporting.
            let fetched = try await reportingClient.snapshot(key: key, selection: selection, now: now)
            let refreshedAt = await clock()
            guard isCurrent(generation: refreshGeneration, credentialRevision: revision) else { return }

            snapshot = fetched
            publish(PersonalOverview(enmaasMTD: fetched, platforms: [], refreshedAt: refreshedAt))
        } catch {
            if isCurrent(generation: refreshGeneration, credentialRevision: revision) {
                recordRefreshFailure(error)
            }
        }
    }

    private func performOverviewRefresh(generation refreshGeneration: Int, credentialRevision revision: Int) async {
        guard isCurrent(generation: refreshGeneration, credentialRevision: revision) else { return }
        defer {
            if generation == refreshGeneration {
                activeOverviewRefresh = nil
            }
        }
        do {
            guard let key = try credentials.load(revision: revision) else {
                showSetup()
                return
            }
            let now = await clock()
            try Task.checkCancellation()
            let mtd = try await reportingClient.snapshot(key: key, selection: .thisMonth, now: now)
            try Task.checkCancellation()

            let result: PersonalOverview
            if let client = reportingClient as? any AIROverviewReporting {
                result = try await fetchOverview(client: client, key: key, mtd: mtd)
            } else {
                result = PersonalOverview(enmaasMTD: mtd, platforms: [], refreshedAt: await clock())
            }
            guard isCurrent(generation: refreshGeneration, credentialRevision: revision) else { return }
            publish(result)
        } catch {
            if isCurrent(generation: refreshGeneration, credentialRevision: revision) {
                recordRefreshFailure(error)
            }
        }
    }

    private enum OverviewComponent: Sendable {
        case platform(PlatformActivitySnapshot)
        case trend([TrendPoint]?)
        case monthOverMonth(MonthOverMonth?)
        case kpis(InsightKPIs?)
        case freshness(DataFreshness?)
        case budget(BudgetSnapshot?)
        case catalog([ModelCatalogEntry]?)
    }

    private func fetchOverview(
        client: any AIROverviewReporting,
        key: String,
        mtd: UsageSnapshot
    ) async throws -> PersonalOverview {
        try await withThrowingTaskGroup(of: OverviewComponent.self) { group in
            var platforms: [UsagePlatform: PlatformActivitySnapshot] = [:]
            var trend: [TrendPoint] = []
            var monthOverMonth: MonthOverMonth?
            var kpis: InsightKPIs?
            var freshness: DataFreshness?
            var budget: BudgetSnapshot?
            var catalog: [ModelCatalogEntry]?

            for platform in UsagePlatform.allCases {
                if mtd.identity.platformFlags[platform] == false {
                    platforms[platform] = Self.unavailablePlatform(platform, state: .disabled)
                    continue
                }
                group.addTask {
                    do {
                        return try await .platform(client.platformActivity(key: key, platform: platform))
                    } catch {
                        try Self.propagateCredentialOrCancellation(error)
                        return .platform(Self.unavailablePlatform(platform, state: .failed(Self.message(for: error))))
                    }
                }
            }
            group.addTask { try await .trend(Self.optionalEndpoint { try await client.trend(key: key) }) }
            group.addTask {
                try await .monthOverMonth(Self.optionalEndpoint { try await client.monthOverMonth(key: key) })
            }
            group.addTask {
                try await .catalog(Self.optionalEndpoint { try await client.catalog(key: key) })
            }
            group.addTask { try await .kpis(Self.optionalEndpoint { try await client.kpis(key: key) }) }
            group.addTask { try await .freshness(Self.optionalEndpoint { try await client.dataFreshness(key: key) }) }
            group.addTask { try await .budget(Self.optionalEndpoint { try await client.budget(key: key) }) }

            for try await component in group {
                switch component {
                case .platform(let value): platforms[value.platform] = value
                case .trend(let value): trend = value ?? []
                case .monthOverMonth(let value): monthOverMonth = value
                case .kpis(let value): kpis = value
                case .freshness(let value): freshness = value
                case .budget(let value): budget = value
                case .catalog(let value): catalog = value
                }
            }
            return PersonalOverview(
                enmaasMTD: mtd,
                platforms: UsagePlatform.allCases.compactMap { platforms[$0] },
                trend: trend,
                monthOverMonth: monthOverMonth,
                kpis: kpis,
                freshness: freshness,
                budget: budget,
                catalog: catalog ?? [],
                refreshedAt: await clock()
            )
        }
    }

    private static func optionalEndpoint<Value: Sendable>(
        _ fetch: @Sendable () async throws -> Value
    ) async throws -> Value? {
        do {
            return try await fetch()
        } catch {
            try propagateCredentialOrCancellation(error)
            return nil
        }
    }

    private static func propagateCredentialOrCancellation(_ error: Error) throws {
        if error is CancellationError || (error as? AIRClientError) == .unauthorized {
            throw error
        }
    }

    private static func unavailablePlatform(
        _ platform: UsagePlatform,
        state: PlatformDataState
    ) -> PlatformActivitySnapshot {
        PlatformActivitySnapshot(
            platform: platform,
            period: nil,
            spendUSD: nil,
            requests: nil,
            totalTokens: nil,
            daysWithUsage: nil,
            primaryModel: nil,
            coverage: nil,
            costBasis: platform.costBasis,
            state: state
        )
    }

    private func isCurrent(generation refreshGeneration: Int, credentialRevision revision: Int) -> Bool {
        generation == refreshGeneration && credentials.revision == revision && !Task.isCancelled
    }

    private func showSetup() {
        snapshot = nil
        latestOverview = nil
        lastRefreshAt = nil
        state = .needsSetup
    }

    private func publish(_ overview: PersonalOverview) {
        latestOverview = overview
        lastRefreshAt = overview.refreshedAt
        automaticRefreshSuspended = false
        persistWidgetSnapshot(
            state: Self.widgetState(for: overview)
        )
        state = .ready(overview)
    }

    private func recordRefreshFailure(_ error: Error) {
        guard !(error is CancellationError) else { return }
        if (error as? AIRClientError) == .unauthorized {
            invalidateRefresh()
            automaticRefreshSuspended = true
            state = .failed(Self.signInMessage)
        } else {
            recordFailure(error)
        }
    }

    private func recordFailure(_ error: Error) {
        let reason = Self.message(for: error)
        if let overview = latestOverview {
            persistWidgetSnapshot(state: .stale, staleReason: reason)
            state = .stale(overview, reason: reason)
        } else {
            state = .failed(reason)
        }
    }

    private func persistWidgetSnapshot(
        state: WidgetSnapshot.State,
        staleReason: String? = nil
    ) {
        guard let overview = latestOverview, let widgetSnapshotStore else { return }
        let diagnostic: String
        do {
            let writtenURL = try widgetSnapshotStore.save(
                WidgetSnapshot(
                    overview: overview,
                    state: state,
                    staleReason: staleReason
                )
            )
            diagnostic = "widget_snapshot_saved=\(writtenURL.path)"
        } catch {
            diagnostic = "widget_snapshot_error=\(widgetSnapshotStore.fileURL.path) \(error.localizedDescription)"
        }
        if ProcessInfo.processInfo.environment["ENMAAS_WIDGET_SNAPSHOT_DIAGNOSTICS"] == "1" {
            try? FileHandle.standardError.write(contentsOf: Data("\(diagnostic)\n".utf8))
        }
    }

    private static func widgetState(for overview: PersonalOverview) -> WidgetSnapshot.State {
        overview.combinedIsPartial || overview.enmaasMTD.source.status == .partial
            ? .partial
            : .ready
    }

    package static func message(for error: Error) -> String {
        if let airError = error as? AIRClientError {
            switch airError {
            case .originNotConfigured:
                return airOriginNotConfiguredMessage
            case .unauthorized:
                return signInMessage
            case .forbidden:
                return "Access denied"
            case .unexpectedStatusCode:
                return "Service unavailable"
            case .unexpectedResponse:
                return "Unexpected response"
            case .sourceUnavailable:
                return "Source unavailable"
            case .integerOverflow:
                return "Usage data overflow"
            case .mixedSourceMetadata:
                return "Source changed during refresh"
            }
        }
        if error is CredentialStoreError {
            return "Credential access failed"
        }
        return "Refresh failed"
    }
}

// Serialize store access with the synchronous macOS removal API.
private final class CredentialAccess: @unchecked Sendable {
    private let store: any CredentialStoring
    private let lock = NSLock()
    private var version = 0

    init(store: any CredentialStoring) {
        self.store = store
    }

    var revision: Int {
        lock.withLock { version }
    }

    func load(revision: Int) throws -> String? {
        try lock.withLock {
            guard version == revision else { throw CancellationError() }
            return try store.load()
        }
    }

    func save(_ key: String, replacing revision: Int) throws -> Int {
        try lock.withLock {
            guard version == revision else { throw CancellationError() }
            try store.save(key)
            version += 1
            return version
        }
    }

    func remove() throws {
        try lock.withLock {
            try store.remove()
            version += 1
        }
    }
}
