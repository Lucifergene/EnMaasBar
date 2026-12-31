import AppKit
import Combine
import EnMaaSCore
import Foundation

public enum UsageControllerState: Equatable, Sendable {
    case needsSetup
    case loading
    case ready
    case stale
    case failed
    case configurationRequired
    case unauthorized
}

@MainActor
public final class UsageController: ObservableObject {
    public static let refreshIntervalSeconds = UsageEngine.refreshIntervalSeconds

    @Published public private(set) var state: UsageControllerState = .needsSetup
    @Published public private(set) var engineState: EngineState = .needsSetup
    @Published public var selection: UsageSelection {
        didSet {
            guard selection != oldValue else { return }
            preferences.usageSelection = selection
            let previousUpdate = selectionUpdate
            selectionUpdate = Task { [engine, selection] in
                await previousUpdate?.value
                _ = await engine.updateSelection(selection)
            }
            Task { [weak self] in
                await self?.refreshAfterSelectionChange()
            }
        }
    }
    @Published public private(set) var snapshot: UsageSnapshot?
    @Published public private(set) var overview: PersonalOverview?
    @Published public private(set) var selectedResult: UsageResult
    @Published public private(set) var lastSuccessfulRefreshAt: Date?
    @Published public private(set) var lastError: String?
    @Published private(set) var launchAssessment: AIRConnectionStatus?
    @Published private(set) var budgetObservation = BudgetObservation(accountRevision: 0, availability: .unavailable)
    @Published public private(set) var widgetStorageIssue: WidgetSnapshotStorageIssue?

    private let engine: UsageEngine
    let connectionModel: ConnectionModel
    private var preferences: AppPreferences
    private var observation: Task<Void, Never>?
    private var wakeObservation: AnyCancellable?
    private var selectionUpdate: Task<Void, Never>?
    private var renderedRevision = 0

    public convenience init(
        credentialStore: CredentialStore,
        reportingClient: AIRReporting,
        selection: UsageSelection? = nil,
        clock: @escaping @MainActor () -> Date = { Date() },
        preferences: AppPreferences = AppPreferences(),
        widgetSnapshotStore: WidgetSnapshotStore? = nil
    ) {
        let initialSelection = selection ?? preferences.usageSelection
        let engine = UsageEngine(
            credentialStore: credentialStore,
            reportingClient: reportingClient,
            selection: initialSelection,
            clock: { await clock() },
            widgetSnapshotStore: widgetSnapshotStore
        )
        self.init(engine: engine, selection: initialSelection, preferences: preferences)
    }

    convenience init(
        connection: AIRConnection, preferences: AppPreferences, widgetSnapshotStore: WidgetSnapshotStore?
    ) {
        let selection = preferences.usageSelection
        let engine = UsageEngine(connection: connection, selection: selection, widgetSnapshotStore: widgetSnapshotStore)
        self.init(engine: engine, selection: selection, preferences: preferences)
    }

    private init(engine: UsageEngine, selection: UsageSelection, preferences: AppPreferences) {
        self.engine = engine
        self.connectionModel = ConnectionModel(engine: engine)
        self.preferences = preferences
        self.selection = selection
        self.selectedResult = UsageResult(status: .loading)
        observation = Task { [weak self] in
            for await _ in await engine.states() {
                await self?.renderEngineState()
            }
        }
    }

    deinit {
        observation?.cancel()
    }

    func startInMenuBar() -> Self {
        Task { [weak self, engine] in
            let assessment = await engine.assessConnection()
            self?.launchAssessment = assessment
            await engine.startAfterAssessment()
        }
        wakeObservation = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.refreshIfDue(now: Date())
                }
            }
        return self
    }

    public func refresh() async {
        await selectionUpdate?.value
        await engine.refresh()
        await renderEngineState()
    }

    public func refreshIfDue(now: Date) async {
        await selectionUpdate?.value
        await engine.refreshIfDue(now: now)
        await renderEngineState()
    }

    public func replaceCredential(_ key: String, confirmedOrigin: ConfirmedAIROrigin? = nil) async throws {
        await selectionUpdate?.value
        do {
            try await engine.replaceCredential(key, confirmedOrigin: confirmedOrigin)
        } catch {
            await renderEngineState()
            throw error
        }
        await renderEngineState()
    }

    public func removeCredential() async throws {
        try await engine.removeCredential()
        await renderEngineState()
    }

    func retryWidgetCleanup() async {
        await engine.retryWidgetCleanup()
        await renderEngineState()
    }

    func widgetShouldOpenDashboard() async -> Bool {
        await connectionModel.assessLaunch().allowsRefresh
    }

    private func refreshAfterSelectionChange() async {
        await selectionUpdate?.value
        await engine.refreshUsingClock()
        await renderEngineState()
    }

    private func renderEngineState() async {
        let projection = await engine.presentation
        guard projection.revision > renderedRevision else { return }

        renderedRevision = projection.revision
        snapshot = projection.snapshot
        overview = projection.overview
        selectedResult = projection.selectedResult
        lastSuccessfulRefreshAt = projection.lastSuccessfulRefreshAt
        engineState = projection.state
        widgetStorageIssue = projection.widgetIssue
        let usageIsReady: Bool
        if case .ready = projection.state { usageIsReady = true } else { usageIsReady = false }
        let newBudget = BudgetObservation(
            accountRevision: projection.accountRevision,
            availability: BudgetAvailability(budget: projection.overview?.budget, usageIsReady: usageIsReady)
        )
        if budgetObservation != newBudget { budgetObservation = newBudget }
        connectionModel.applyEngineStatus(projection.connection)
        switch projection.state {
        case .needsSetup:
            state = .needsSetup
            lastError = nil
        case .loading:
            state = .loading
            lastError = nil
        case .ready:
            state = .ready
            lastError = nil
        case .stale(_, let reason):
            state = .stale
            lastError = reason
        case .failed(let reason):
            if projection.connection == .unavailable(.missingConfiguration) {
                state = .configurationRequired
            } else {
                state = projection.connection.issue?.isAuthorizationDenial == true ? .unauthorized : .failed
            }
            lastError = reason
        }
    }
}
