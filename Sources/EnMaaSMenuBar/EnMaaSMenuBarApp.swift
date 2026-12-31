import AppKit
import EnMaaSCore
import SwiftUI

@main
struct EnMaaSMenuBarApp: App {
    @StateObject private var controller: UsageController
    @StateObject private var menuMetricModel: MenuMetricModel
    @StateObject private var thresholdNotifier: ThresholdNotifier
    @StateObject private var settingsNavigation = SettingsNavigation()
    private let runMode: AppRunMode
    private let isSynthetic: Bool
    private let setupLaunchPolicy: OnboardingLaunchPolicy
    private let usesProductionConnection: Bool
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @NSApplicationDelegateAdaptor(WidgetURLRouter.self) private var widgetURLRouter

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let synthetic = arguments.contains("--synthetic")
        isSynthetic = synthetic
        let preferences = AppPreferences()
        _menuMetricModel = StateObject(
            wrappedValue: MenuMetricModel(preferences: preferences)
        )
        let devKeyURL: URL?
        do {
            devKeyURL = try DevKeyArgument.parse(arguments)
        } catch {
            FileHandle.standardError.write(Data("usage: EnMaaSMenuBar --dev-key <path>\n".utf8))
            exit(2)
        }

        usesProductionConnection = !synthetic && devKeyURL == nil
        setupLaunchPolicy = OnboardingLaunchPolicy(
            preferences: preferences, allowsAutomaticSetup: usesProductionConnection
        )

        runMode = synthetic ? .preview : (devKeyURL == nil ? .production : .development)
        let usageController: UsageController
        if synthetic {
            usageController = UsageController(
                credentialStore: SyntheticCredentialStore(),
                reportingClient: SyntheticAIRClient(),
                selection: preferences.usageSelection,
                preferences: preferences,
                widgetSnapshotStore: Self.widgetStore(isSynthetic: synthetic, devKeyURL: devKeyURL)
            )
        } else {
            let store: any OriginCredentialStoring
            if let devKeyURL {
                store = FileCredentialStore(fileURL: devKeyURL)
            } else {
                store = KeychainCredentialStore()
            }
            usageController = UsageController(
                connection: AIRConnection(store: store),
                preferences: preferences,
                widgetSnapshotStore: Self.widgetStore(isSynthetic: synthetic, devKeyURL: devKeyURL)
            )
        }
        let notifier = ThresholdNotifier(preferences: preferences)
        notifier.observe(usageController)
        _thresholdNotifier = StateObject(wrappedValue: notifier)
        _controller = StateObject(wrappedValue: usageController.startInMenuBar())
    }

    static func widgetStore(isSynthetic: Bool, devKeyURL: URL?) -> WidgetSnapshotStore? {
        guard !isSynthetic, devKeyURL == nil else { return nil }
        return .default
    }

    var body: some Scene {
        MenuBarExtra {
            UsagePopover(
                controller: controller,
                isSynthetic: isSynthetic
            )
        } label: {
            menuBarLabelView.onReceive(controller.$launchAssessment) { assessment in
                if let assessment, setupLaunchPolicy.shouldOpen(for: assessment) {
                    OnboardingWindow.open(using: openWindow)
                }
            }
            .onAppear {
                widgetURLRouter.attach { _ in
                    Task { @MainActor in
                        NSApp.activate()
                        if await controller.widgetShouldOpenDashboard() {
                            openWindow(id: DashboardWindowID.id)
                        } else {
                            OnboardingWindow.open(using: openWindow)
                        }
                    }
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("EnMaaS Usage", id: DashboardWindowID.id) {
            DashboardWindow(controller: controller, isSynthetic: isSynthetic)
        }
        .handlesExternalEvents(matching: [])
        .commands {
            CommandMenu("Dashboard") {
                Button("Open Window") {
                    let opener = DashboardWindowOpener { windowID in
                        openWindow(id: windowID)
                    }
                    opener.openFromMenuBar()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .appSettings) {
                Button("Connection Settings…") {
                    settingsNavigation.openConnection(using: openSettings)
                }
            }
        }

        Window(OnboardingWindow.title, id: OnboardingWindow.id) {
            OnboardingView(
                controller: controller, launchPolicy: setupLaunchPolicy,
                usesKeychain: usesProductionConnection, settingsNavigation: settingsNavigation
            )
        }
        .windowResizability(.contentSize)
        .handlesExternalEvents(matching: [])

        Settings {
            SettingsView(
                controller: controller,
                menuMetricModel: menuMetricModel,
                thresholdNotifier: thresholdNotifier,
                navigation: settingsNavigation,
                runMode: runMode
            )
        }
    }

    private var menuBarLabelView: some View {
        let label = menuBarLabel(
            overview: controller.overview,
            state: controller.engineState,
            metric: menuMetricModel.menuMetric
        )

        return Group {
            switch menuMetricModel.labelStyle {
            case .compact:
                Text(label.compactText)
            case .iconOnly:
                Image(systemName: label.symbolName)
                    .renderingMode(.template)
            }
        }
    }
}

@MainActor
final class MenuMetricModel: ObservableObject {
    @Published var menuMetric: MenuMetric {
        didSet {
            preferences.menuMetric = menuMetric
        }
    }

    @Published var labelStyle: MenuBarLabelStyle {
        didSet {
            preferences.labelStyle = labelStyle
        }
    }

    private var preferences: AppPreferences

    init(preferences: AppPreferences) {
        self.preferences = preferences
        self.menuMetric = preferences.menuMetric
        self.labelStyle = preferences.labelStyle
    }
}

private struct SyntheticCredentialStore: CredentialStore {
    func load() throws -> String? {
        "synthetic-key"
    }

    func save(_ key: String) throws {}

    func remove() throws {}
}

private struct SyntheticAIRClient: AIRReporting {
    func identity(key: String) async throws -> AIRIdentity {
        AIRIdentity(username: "synthetic-user", appliedRole: "ic")
    }

    func snapshot(
        key: String,
        selection: UsageSelection,
        now: Date
    ) async throws -> UsageSnapshot {
        let window = try selection.window(now: now)
        let metrics = UsageMetrics(
            requests: 12,
            inputTokens: 120,
            outputTokens: 130,
            totalTokens: 250,
            cacheReadTokens: 140,
            cacheWriteTokens: 150,
            reasoningTokens: 160,
            estimatedSpendUSD: Decimal(string: "1.25")!
        )
        let source = UsageSourceMetadata(
            status: .ready,
            coverageStart: window.start,
            completeThrough: formatUTCDate(window.end),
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
}
