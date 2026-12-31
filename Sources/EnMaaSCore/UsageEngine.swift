import Foundation

public enum EngineState: Equatable, Sendable {
    case needsSetup
    case loading
    case ready(PersonalOverview)
    case stale(PersonalOverview, reason: String)
    case failed(String)
}

public enum UsageResultStatus: Equatable, Sendable {
    case loading
    case ready
    case stale
    case failed(String)
}

public struct UsageResult: Equatable, Sendable {
    public let status: UsageResultStatus
    public let snapshot: UsageSnapshot?

    public init(status: UsageResultStatus, snapshot: UsageSnapshot? = nil) {
        self.status = status
        self.snapshot = snapshot
    }

    public var dataThrough: String? {
        snapshot?.source.completeThrough
    }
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
    public private(set) var selectedResult: UsageResult = .init(status: .loading) {
        didSet { publishPresentation() }
    }
    public private(set) var lastSuccessfulRefreshAt: Date? {
        didSet { publishPresentation() }
    }

    private let credentialStore: (any CredentialStoring)?
    private let reportingClient: (any AIRReporting)?
    private let connection: AIRConnection?
    private var supportsOverview: Bool { connection != nil || reportingClient is any AIROverviewReporting }
    private let clock: @Sendable () async -> Date
    private let timerSleep: @Sendable (TimeInterval) async throws -> Void
    private let widgetSnapshotStore: WidgetSnapshotStore?
    private var observers: [UUID: AsyncStream<EngineState>.Continuation] = [:]
    private var latestOverview: PersonalOverview?
    private var activeRefresh: Task<Void, Never>?
    private var activeOverviewRefresh: Task<Void, Never>?
    private var selectionOnlyRefreshRequested = false
    private var timer: Task<Void, Never>?
    private var generation = 0
    private var accountRevision = 0
    private var connectionOperationInFlight = false
    private var automaticRefreshRequested = false
    public private(set) var connectionStatus: AIRConnectionStatus = .unassessed {
        didSet {
            if oldValue != connectionStatus { publishPresentation() }
        }
    }
    private var presentationRevision = 0
    private var automaticRefreshSuspended: Bool {
        connectionStatus.issue?.isAuthorizationDenial == true
    }
    private var lastRefreshAt: Date?
    private var reportingAccount: ReportingAccount?
    private var widgetIsInitialized = false
    private var widgetGeneration: WidgetSnapshotGeneration?
    public private(set) var widgetStorageIssue: WidgetSnapshotStorageIssue? {
        didSet {
            if widgetStorageIssue != oldValue { publishPresentation() }
        }
    }

    private struct ReportingAccount: Equatable {
        let origin: URL?
        let key: String
    }

    private struct ReportingSession {
        let client: any AIRReporting
        let account: ReportingAccount
        let origin: AIROriginConfiguration?
    }

    public init(
        credentialStore: any CredentialStoring,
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

    public init(
        connection: AIRConnection,
        selection: UsageSelection = .today,
        clock: @escaping @Sendable () async -> Date = { Date() },
        widgetSnapshotStore: WidgetSnapshotStore? = nil
    ) {
        self.init(
            credentialStore: nil,
            reportingClient: nil,
            selection: selection,
            clock: clock,
            timerSleep: { try await Task.sleep(for: .seconds($0)) },
            widgetSnapshotStore: widgetSnapshotStore,
            connection: connection
        )
    }

    init(
        credentialStore: (any CredentialStoring)?,
        reportingClient: (any AIRReporting)?,
        selection: UsageSelection = .today,
        clock: @escaping @Sendable () async -> Date,
        timerSleep: @escaping @Sendable (TimeInterval) async throws -> Void,
        widgetSnapshotStore: WidgetSnapshotStore? = nil,
        connection: AIRConnection? = nil
    ) {
        self.credentialStore = credentialStore
        self.connection = connection
        self.reportingClient = reportingClient
        self.selection = selection
        self.clock = clock
        self.timerSleep = timerSleep
        self.widgetSnapshotStore = widgetSnapshotStore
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
        _ = assessConnection()
        await startAfterAssessment()
    }

    package func startAfterAssessment() async {
        automaticRefreshRequested = true
        guard timer == nil, connectionStatus.allowsRefresh else { return }
        startTimerIfUsable()
        await refreshUsingClock()
    }

    private func startTimerIfUsable() {
        guard automaticRefreshRequested, timer == nil, connectionStatus.allowsRefresh else { return }
        timer = Task { [weak self, timerSleep] in
            var delay = Self.refreshIntervalSeconds
            while !Task.isCancelled {
                do {
                    try await timerSleep(delay)
                } catch {
                    break
                }
                guard !Task.isCancelled, let self, let nextDelay = await self.timerTick() else { break }
                delay = nextDelay
            }
        }
    }

    private func stopAutomaticRefresh() {
        timer?.cancel()
        timer = nil
    }

    public func refresh() async {
        await performRefreshRequest(includeOverview: true)
    }

    private func performRefreshRequest(includeOverview: Bool) async {
        guard let session = assessReportingSession() else { return }
        if let activeRefresh {
            await activeRefresh.value
            return
        }

        let refreshGeneration = generation
        let requestedSelection = selection
        selectedResult = UsageResult(status: .loading)
        state = .loading
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh(
                generation: refreshGeneration,
                selection: requestedSelection,
                session: session,
                includeOverview: includeOverview
            )
        }
        activeRefresh = task
        await task.value
    }

    @discardableResult
    public func overview() async -> PersonalOverview? {
        guard let session = assessReportingSession() else { return nil }
        if let activeRefresh {
            await activeRefresh.value
        } else if let activeOverviewRefresh {
            await activeOverviewRefresh.value
        } else {
            let refreshGeneration = generation
            state = .loading
            let task = Task { [weak self] in
                guard let self else { return }
                await self.performOverviewRefresh(
                    generation: refreshGeneration, session: session
                )
            }
            activeOverviewRefresh = task
            await task.value
        }
        return automaticRefreshSuspended ? nil : latestOverview
    }

    public func refreshIfDue(now: Date) async {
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

    package func connectionCandidate() throws -> AIROriginConfiguration? {
        try connection?.configuration()
    }

    package func confirmConnectionOrigin(_ origin: URL) throws -> ConfirmedAIROrigin? {
        try connection?.confirmOrigin(origin)
    }

    package func setupCandidate() throws -> AIROriginConfiguration? {
        try connection?.setupCandidate()
    }

    package func confirmSetupOrigin(
        _ origin: String, isNew: Bool, replacingOrigin: URL? = nil
    ) throws -> (confirmation: ConfirmedAIROrigin, hasLegacyCredential: Bool) {
        guard let connection else { throw AIRConnectionIssue.missingConfiguration }
        return try connection.confirmSetupOrigin(origin, isNew: isNew, replacingOrigin: replacingOrigin)
    }

    @discardableResult
    public func assessConnection() -> AIRConnectionStatus {
        guard !connectionOperationInFlight else { return connectionStatus }
        if !widgetIsInitialized { clearWidget() }
        do {
            let assessment: AIRConnectionStatus
            if let connection {
                switch try connection.preflight() {
                case .missingConfiguration: assessment = .unavailable(.missingConfiguration)
                case .invalidConfiguration(let error): assessment = .unavailable(.invalidConfiguration(error))
                case .missingCredential: assessment = .unavailable(.missingCredential)
                case .legacyCredential(let candidate): assessment = .legacyCredential(candidate)
                case .mismatchedOrigin: assessment = .unavailable(.originMismatch)
                case .bound(let origin): assessment = .ready(origin)
                }
            } else {
                assessment = try credentialStore?.load() == nil ? .unavailable(.missingCredential) : .ready(nil)
            }

            if case .ready(let origin) = assessment {
                if let reportingAccount, reportingAccount.origin != origin?.origin {
                    resetAccount()
                    state = .loading
                }
                if !automaticRefreshSuspended {
                    connectionStatus = assessment
                    startTimerIfUsable()
                }
            } else if case .savedAccessNeeded = connectionStatus {
                setSavedAccessNeeded(assessment.issue ?? .missingCredential)
            } else {
                applyUnusableConnection(assessment)
            }
        } catch {
            applyCredentialAccessFailure(error)
        }
        return connectionStatus
    }

    package func testConnection() async throws {
        try beginConnectionOperation()
        defer { connectionOperationInFlight = false }
        if !widgetIsInitialized { clearWidget() }
        let session: ReportingSession
        do {
            guard let saved = try readReportingSession() else { throw AIRConnectionIssue.missingCredential }
            session = saved
        } catch {
            applyCredentialAccessFailure(error)
            throw error
        }

        do {
            _ = try await session.client.identity(key: session.account.key)
            try Task.checkCancellation()
        } catch {
            try Task.checkCancellation()
            let issue = AIRConnectionIssue(error)
            if issue.isAuthorizationDenial {
                applyUnusableConnection(.unavailable(issue))
            } else if issue == .originMismatch || issue == .missingConfiguration || error is AIROriginResolverError {
                applyCredentialAccessFailure(error)
            } else if case .savedAccessNeeded = connectionStatus {
                connectionStatus = .ready(session.origin)
                state = .loading
                startTimerIfUsable()
            }
            throw error
        }

        do {
            try validateReportingSession(session.account)
        } catch {
            applyCredentialAccessFailure(error)
            throw error
        }
        let changedAccount = reportingAccount.map { $0 != session.account } ?? false
        let wasUnavailable = !connectionStatus.allowsRefresh
        if changedAccount { resetAccount() }
        reportingAccount = session.account
        connectionStatus = .ready(session.origin)
        if changedAccount || (wasUnavailable && latestOverview == nil) { state = .loading }
        startTimerIfUsable()
    }

    public func replaceCredential(_ key: String, confirmedOrigin: ConfirmedAIROrigin? = nil) async throws {
        try await commitCredentialReplacement(key, confirmedOrigin: confirmedOrigin)
        if connectionStatus.allowsRefresh, !Task.isCancelled { await refresh() }
    }

    package func commitCredentialReplacement(_ key: String, confirmedOrigin: ConfirmedAIROrigin?) async throws {
        try beginConnectionOperation()
        defer { connectionOperationInFlight = false }
        do {
            if let connection {
                guard let confirmedOrigin else { throw AIRConnectionError.originConfirmationRequired }
                let verified = try await connection.verify(key: key, at: confirmedOrigin)
                try connection.save(verified)
            } else {
                guard let reportingClient, let credentialStore else { throw AIRConnectionError.missingConfiguration }
                let candidate = try ReportingCredential.validate(key)
                _ = try await reportingClient.identity(key: candidate)
                try Task.checkCancellation()
                try credentialStore.save(candidate)
            }
        } catch AIRConnectionError.legacyRetirementFailed {
            resetAccount()
            setSavedAccessNeeded(.legacyRetirementFailed)
            return
        }
        finishCredentialSave()
    }

    package func migrateLegacyCredential(at origin: ConfirmedAIROrigin) async throws {
        try beginConnectionOperation()
        defer { connectionOperationInFlight = false }
        guard let connection else { throw AIRConnectionError.missingConfiguration }
        do {
            _ = try await connection.migrateLegacy(at: origin)
        } catch AIRConnectionError.legacyRetirementFailed {
            resetAccount()
            setSavedAccessNeeded(.legacyRetirementFailed)
            return
        }
        finishCredentialSave()
    }

    private func finishCredentialSave() {
        resetAccount()
        do {
            guard let saved = try readReportingSession() else { throw AIRConnectionIssue.missingCredential }
            reportingAccount = saved.account
            connectionStatus = .ready(saved.origin)
        } catch {
            setSavedAccessNeeded(AIRConnectionIssue(error))
            return
        }
        state = .loading
        startTimerIfUsable()
    }

    public func removeCredential() throws {
        try beginConnectionOperation()
        defer { connectionOperationInFlight = false }
        if let connection {
            try connection.removeCurrentCredential()
        } else {
            try credentialStore?.remove()
        }
        resetAccount()
        applyUnusableConnection(.unavailable(.missingCredential))
    }

    private func beginConnectionOperation() throws {
        try Task.checkCancellation()
        guard !connectionOperationInFlight else { throw AIRConnectionIssue.busy }
        connectionOperationInFlight = true
    }

    public func retryWidgetCleanup() async {
        clearWidget()
        guard widgetStorageIssue != .cannotClear else { return }
        if automaticRefreshSuspended {
            state = .failed(Self.signInMessage)
        } else {
            await refresh()
        }
    }

    package var presentation: (
        state: EngineState,
        snapshot: UsageSnapshot?,
        overview: PersonalOverview?,
        selectedResult: UsageResult,
        lastSuccessfulRefreshAt: Date?,
        connection: AIRConnectionStatus,
        widgetIssue: WidgetSnapshotStorageIssue?,
        accountRevision: Int,
        revision: Int
    ) {
        (
            state, snapshot, latestOverview, selectedResult, lastSuccessfulRefreshAt,
            connectionStatus,
            widgetStorageIssue, accountRevision, presentationRevision
        )
    }

    @discardableResult
    package func updateSelection(_ selection: UsageSelection) -> Bool {
        guard self.selection != selection else { return false }
        self.selection = selection
        invalidateRefresh()
        snapshot = nil
        selectedResult = UsageResult(status: .loading)
        selectionOnlyRefreshRequested = true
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
        let selectionOnly = selectionOnlyRefreshRequested
        selectionOnlyRefreshRequested = false
        if selectionOnly {
            await performRefreshRequest(includeOverview: false)
        } else {
            await refreshIfDue(now: now)
        }
    }

    private func timerTick() async -> TimeInterval? {
        let now = await clock()
        if let lastRefreshAt {
            let remaining = Self.refreshIntervalSeconds - now.timeIntervalSince(lastRefreshAt)
            if remaining > 0 {
                return min(Self.refreshIntervalSeconds, remaining)
            }
        }
        await refreshIfDue(now: now)
        return timer == nil ? nil : Self.refreshIntervalSeconds
    }

    private func invalidateRefresh() {
        generation += 1
        activeRefresh?.cancel()
        activeRefresh = nil
        activeOverviewRefresh?.cancel()
        activeOverviewRefresh = nil
        lastRefreshAt = nil
    }

    private func resetAccount() {
        accountRevision += 1
        invalidateRefresh()
        stopAutomaticRefresh()
        reportingAccount = nil
        snapshot = nil
        latestOverview = nil
        lastSuccessfulRefreshAt = nil
        selectedResult = UsageResult(status: .loading)
        clearWidget()
    }

    private func clearWidget() {
        widgetIsInitialized = true
        guard let widgetSnapshotStore else { return }
        switch widgetSnapshotStore.invalidate() {
        case .cleared(let generation):
            widgetGeneration = generation
            widgetStorageIssue = nil
        case .incomplete:
            widgetGeneration = nil
            widgetStorageIssue = .cannotClear
        }
    }

    private func readReportingSession() throws -> ReportingSession? {
        if let connection {
            guard let bound = try connection.session() else { return nil }
            let origin = bound.client.resolvedOriginConfiguration
            return ReportingSession(
                client: bound.client,
                account: ReportingAccount(origin: origin?.origin, key: bound.key),
                origin: origin
            )
        }
        guard let reportingClient, let key = try credentialStore?.load() else { return nil }
        return ReportingSession(client: reportingClient, account: ReportingAccount(origin: nil, key: key), origin: nil)
    }

    private func assessReportingSession() -> ReportingSession? {
        guard !automaticRefreshSuspended else { return nil }
        if !widgetIsInitialized { clearWidget() }
        do {
            guard let session = try readReportingSession() else {
                if case .savedAccessNeeded = connectionStatus {
                    setSavedAccessNeeded(.missingCredential)
                } else {
                    applyUnusableConnection(.unavailable(.missingCredential))
                }
                return nil
            }
            if let reportingAccount, reportingAccount != session.account {
                resetAccount()
            }
            reportingAccount = session.account
            connectionStatus = .ready(session.origin)
            startTimerIfUsable()
            return session
        } catch {
            applyCredentialAccessFailure(error)
            return nil
        }
    }

    private func validateReportingSession(_ account: ReportingAccount) throws {
        guard try readReportingSession()?.account == account else {
            resetAccount()
            connectionStatus = .unassessed
            showSetup()
            throw CancellationError()
        }
    }

    private func applyCredentialAccessFailure(_ error: Error) {
        if error is CancellationError { return }
        let issue = AIRConnectionIssue(error)
        if case .savedAccessNeeded = connectionStatus {
            setSavedAccessNeeded(issue)
        } else if (error as? AIRConnectionError) == .legacyConfirmationRequired,
                  let candidate = try? connection?.configuration() {
            applyUnusableConnection(.legacyCredential(candidate))
        } else {
            applyUnusableConnection(.unavailable(issue), message: Self.message(for: error))
        }
    }

    private func setSavedAccessNeeded(_ issue: AIRConnectionIssue) {
        stopAutomaticRefresh()
        connectionStatus = .savedAccessNeeded(issue)
        showSetup()
    }

    private func applyUnusableConnection(_ assessment: AIRConnectionStatus, message: String? = nil) {
        loseReportingAccount()
        connectionStatus = assessment
        if widgetStorageIssue == .cannotClear {
            state = .failed(WidgetSnapshotStorageIssue.cannotClear.message)
        } else if let issue = assessment.issue, issue != .missingCredential {
            switch issue {
            case .missingConfiguration: state = .failed(Self.airOriginNotConfiguredMessage)
            case .unauthorized: state = .failed(Self.signInMessage)
            case .forbidden: state = .failed("Access denied")
            default: state = .failed(message ?? issue.message)
            }
        } else {
            showSetup()
        }
    }

    private func performRefresh(
        generation refreshGeneration: Int,
        selection: UsageSelection,
        session: ReportingSession,
        includeOverview: Bool
    ) async {
        guard isCurrent(generation: refreshGeneration) else { return }
        defer {
            if generation == refreshGeneration {
                activeRefresh = nil
            }
        }
        do {
            let reportingClient = session.client
            let key = session.account.key
            let now = await clock()
            try Task.checkCancellation()
            let identity = try await reportingClient.identity(key: key)
            try Task.checkCancellation()

            let selectedWindow = try selection.window(now: now)
            let mtdWindow = try UsageSelection.thisMonth.window(now: now)
            let windowsMatch = selectedWindow == mtdWindow

            let selectedOutcome: SnapshotOutcome
            let mtdOutcome: SnapshotOutcome
            if includeOverview, windowsMatch {
                let sharedOutcome = await fetchSnapshot(
                    client: reportingClient,
                    key: key,
                    selection: selection,
                    now: now,
                    identity: identity
                )
                selectedOutcome = sharedOutcome
                mtdOutcome = sharedOutcome
            } else {
                async let selected = fetchSnapshot(
                    client: reportingClient,
                    key: key,
                    selection: selection,
                    now: now,
                    identity: identity
                )
                if includeOverview {
                    async let mtd = fetchSnapshot(
                        client: reportingClient,
                        key: key,
                        selection: .thisMonth,
                        now: now,
                        identity: identity
                    )
                    selectedOutcome = await selected
                    mtdOutcome = await mtd
                } else {
                    selectedOutcome = await selected
                    mtdOutcome = SnapshotOutcome(snapshot: nil, error: nil)
                }
            }

            guard isCurrent(generation: refreshGeneration) else { return }

            var publishedOverview = false
            if includeOverview, let mtd = mtdOutcome.snapshot {
                let result: PersonalOverview
                if let client = reportingClient as? any AIROverviewReporting {
                    result = try await fetchOverview(client: client, key: key, mtd: mtd)
                } else {
                    result = PersonalOverview(
                        enmaasMTD: mtd,
                        platforms: [],
                        refreshedAt: await clock()
                    )
                }
                guard isCurrent(generation: refreshGeneration), !automaticRefreshSuspended else { return }
                try validateReportingSession(session.account)
                publish(result)
                publishedOverview = true
            }

            guard isCurrent(generation: refreshGeneration) else { return }
            if let selectedSnapshot = selectedOutcome.snapshot {
                try validateReportingSession(session.account)
                snapshot = selectedSnapshot
                let successfulRefreshAt = max(
                    lastSuccessfulRefreshAt ?? selectedSnapshot.refreshedAt,
                    selectedSnapshot.refreshedAt
                )
                lastRefreshAt = successfulRefreshAt
                lastSuccessfulRefreshAt = successfulRefreshAt
                selectedResult = UsageResult(status: .ready, snapshot: selectedSnapshot)
                if !publishedOverview {
                    if let overview = latestOverview {
                        state = .ready(overview)
                    } else if let mtdError = mtdOutcome.error {
                        state = .failed(Self.message(for: mtdError))
                    } else {
                        state = .failed("Month-to-date overview unavailable")
                    }
                }
            } else {
                let selectedError = selectedOutcome.error ?? AIRClientError.sourceUnavailable
                selectedResult = UsageResult(status: .failed(Self.message(for: selectedError)))
                if !publishedOverview {
                    if !includeOverview, let overview = latestOverview {
                        state = .ready(overview)
                    } else {
                        recordFailure(selectedError)
                    }
                }
            }

            if !publishedOverview, let mtdError = mtdOutcome.error {
                recordRefreshFailure(mtdError)
            }
        } catch {
            if isCurrent(generation: refreshGeneration) {
                selectedResult = UsageResult(
                    status: .failed(Self.message(for: error))
                )
                recordRefreshFailure(error)
            }
        }
    }

    private struct SnapshotOutcome {
        let snapshot: UsageSnapshot?
        let error: Error?
    }

    private func fetchSnapshot(
        client: any AIRReporting,
        key: String,
        selection: UsageSelection,
        now: Date,
        identity: AIRIdentity
    ) async -> SnapshotOutcome {
        do {
            let snapshot = try await client.snapshot(
                key: key,
                selection: selection,
                now: now,
                identity: identity
            )
            return SnapshotOutcome(snapshot: snapshot, error: nil)
        } catch {
            return SnapshotOutcome(snapshot: nil, error: error)
        }
    }

    private func performOverviewRefresh(
        generation refreshGeneration: Int,
        session: ReportingSession
    ) async {
        guard isCurrent(generation: refreshGeneration) else { return }
        defer {
            if generation == refreshGeneration {
                activeOverviewRefresh = nil
            }
        }
        do {
            let reportingClient = session.client
            let key = session.account.key
            let now = await clock()
            try Task.checkCancellation()
            let identity = try await reportingClient.identity(key: key)
            try Task.checkCancellation()
            let mtdOutcome = await fetchSnapshot(
                client: reportingClient,
                key: key,
                selection: .thisMonth,
                now: now,
                identity: identity
            )
            guard isCurrent(generation: refreshGeneration) else { return }
            guard let mtd = mtdOutcome.snapshot else {
                throw mtdOutcome.error ?? AIRClientError.sourceUnavailable
            }

            let result: PersonalOverview
            if let client = reportingClient as? any AIROverviewReporting {
                result = try await fetchOverview(client: client, key: key, mtd: mtd)
            } else {
                result = PersonalOverview(
                    enmaasMTD: mtd,
                    platforms: [],
                    refreshedAt: await clock()
                )
            }
            guard isCurrent(generation: refreshGeneration), !automaticRefreshSuspended else { return }
            try validateReportingSession(session.account)
            publish(result)
        } catch {
            if isCurrent(generation: refreshGeneration) {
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

    private func isCurrent(generation refreshGeneration: Int) -> Bool {
        generation == refreshGeneration && !Task.isCancelled
    }

    private func showSetup() {
        snapshot = nil
        latestOverview = nil
        lastRefreshAt = nil
        lastSuccessfulRefreshAt = nil
        selectedResult = UsageResult(status: .loading)
        state = widgetStorageIssue == .cannotClear ? .failed(WidgetSnapshotStorageIssue.cannotClear.message) : .needsSetup
    }

    private func publish(_ overview: PersonalOverview) {
        latestOverview = overview
        lastRefreshAt = overview.refreshedAt
        lastSuccessfulRefreshAt = overview.refreshedAt
        persistWidgetSnapshot(
            state: Self.widgetState(for: overview)
        )
        state = .ready(overview)
    }

    private func recordRefreshFailure(_ error: Error) {
        guard !(error is CancellationError) else { return }
        if AIRConnectionIssue(error).isAuthorizationDenial {
            applyUnusableConnection(.unavailable(AIRConnectionIssue(error)))
        } else if error is AIRConnectionError || error is AIROriginResolverError || error is CredentialStoreError
            || (error as? AIRClientError) == .originNotConfigured || (error as? AIRClientError) == .invalidOrigin {
            applyCredentialAccessFailure(error)
        } else {
            recordFailure(error)
        }
    }

    private func loseReportingAccount() {
        if reportingAccount != nil {
            resetAccount()
        } else {
            invalidateRefresh()
            stopAutomaticRefresh()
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
        guard let overview = latestOverview, let widgetSnapshotStore, let widgetGeneration else { return }
        let diagnostic: String
        do {
            try widgetSnapshotStore.save(
                WidgetSnapshot(overview: overview, state: state, staleReason: staleReason),
                generation: widgetGeneration
            )
            widgetStorageIssue = nil
            diagnostic = "widget_snapshot_saved=1"
        } catch is CancellationError {
            return
        } catch {
            widgetStorageIssue = (error as? WidgetSnapshotStorageIssue) ?? .cannotWrite
            diagnostic = "widget_snapshot_error=write_failed"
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
            case .invalidOrigin:
                return "AIR origin configuration is invalid"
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
        switch error {
        case AIRConnectionError.missingConfiguration:
            return airOriginNotConfiguredMessage
        case AIRConnectionError.originConfirmationRequired:
            return "Confirm the configured AIR origin"
        case AIRConnectionError.legacyConfirmationRequired:
            return "Confirm the AIR origin to migrate the legacy key"
        case AIRConnectionError.missingLegacyCredential:
            return "Legacy credential unavailable"
        case AIRConnectionError.mismatchedOrigin:
            return "AIR origin mismatch"
        case AIROriginResolverError.unsafeConfigurationPermissions:
            return "AIR origin config file or parent has unsafe permissions"
        case is AIROriginResolverError:
            return "AIR origin configuration is invalid"
        case CredentialStoreError.keychainAccessDenied:
            return "Keychain access denied"
        case CredentialStoreError.keychainUnavailable, CredentialStoreError.unexpectedStatus:
            return "Keychain unavailable"
        case is CredentialStoreError:
            return "Credential access failed"
        case HTTPTransportError.redirectRejected:
            return "AIR redirect rejected"
        case HTTPTransportError.tlsFailure:
            return "AIR TLS verification failed"
        case HTTPTransportError.transientNetwork, HTTPTransportError.networkUnavailable:
            return "AIR network unavailable"
        default:
            return "Refresh failed"
        }
    }
}
