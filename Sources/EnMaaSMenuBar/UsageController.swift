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
    @Published public private(set) var lastError: String?

    private let engine: UsageEngine
    private var preferences: AppPreferences
    private var observation: Task<Void, Never>?
    private var wakeObservation: AnyCancellable?
    private var selectionUpdate: Task<Void, Never>?
    private var removal: Task<Void, Never>?
    private var removalCount = 0
    private var renderedRevision = 0

    public init(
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
        self.engine = engine
        self.preferences = preferences
        self.selection = initialSelection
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
        Task { [engine] in await engine.start() }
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

    func preferencesDidChange() async {
        await selectionUpdate?.value
        await engine.preferencesDidChange()
        await renderEngineState()
    }

    public func replaceCredential(_ key: String) async throws {
        await selectionUpdate?.value
        do {
            try await engine.replaceCredential(key)
        } catch {
            await renderEngineState()
            throw error
        }
        await renderEngineState()
    }

    public func removeCredential() throws {
        removal = try engine.removeCredentialImmediately()
        removalCount += 1
        snapshot = nil
        overview = nil
        lastError = nil
        engineState = .needsSetup
        state = .needsSetup
    }

    private func refreshAfterSelectionChange() async {
        await selectionUpdate?.value
        await engine.refreshUsingClock()
        await renderEngineState()
    }

    private func renderEngineState() async {
        let removalCount = self.removalCount
        await removal?.value
        let projection = await engine.presentation
        guard removalCount == self.removalCount, projection.revision > renderedRevision else { return }

        renderedRevision = projection.revision
        snapshot = projection.snapshot
        overview = projection.overview
        engineState = projection.state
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
            if reason == UsageEngine.airOriginNotConfiguredMessage {
                state = .configurationRequired
            } else {
                state = projection.unauthorized ? .unauthorized : .failed
            }
            lastError = reason
        }
    }
}
