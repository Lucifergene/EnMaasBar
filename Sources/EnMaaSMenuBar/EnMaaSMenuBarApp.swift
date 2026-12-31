import AppKit
import EnMaaSCore
import SwiftUI

@main
struct EnMaaSMenuBarApp: App {
    @StateObject private var controller: UsageController
    @StateObject private var menuMetricModel: MenuMetricModel
    @StateObject private var thresholdNotifier: ThresholdNotifier
    private let isSynthetic: Bool
    @Environment(\.openWindow) private var openWindow

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let synthetic = arguments.contains("--synthetic")
        isSynthetic = synthetic
        let preferences = AppPreferences()
        _menuMetricModel = StateObject(
            wrappedValue: MenuMetricModel(preferences: preferences)
        )
        _thresholdNotifier = StateObject(
            wrappedValue: ThresholdNotifier(preferences: preferences)
        )

        let devKeyURL: URL?
        do {
            devKeyURL = try DevKeyArgument.parse(arguments)
        } catch {
            fatalError("usage: EnMaaSMenuBar --dev-key <path>")
        }

        if synthetic {
            _controller = StateObject(
                wrappedValue: UsageController(
                    credentialStore: SyntheticCredentialStore(),
                    reportingClient: SyntheticAIRClient(),
                    selection: preferences.usageSelection,
                    preferences: preferences,
                    widgetSnapshotStore: .default
                ).startInMenuBar()
            )
        } else if let devKeyURL {
            _controller = StateObject(
                wrappedValue: UsageController(
                    credentialStore: FileCredentialStore(fileURL: devKeyURL),
                    reportingClient: Self.makeAIRClient(),
                    selection: preferences.usageSelection,
                    preferences: preferences,
                    widgetSnapshotStore: .default
                ).startInMenuBar()
            )
        } else {
            _controller = StateObject(
                wrappedValue: UsageController(
                    credentialStore: KeychainCredentialStore(),
                    reportingClient: Self.makeAIRClient(),
                    selection: preferences.usageSelection,
                    preferences: preferences,
                    widgetSnapshotStore: .default
                ).startInMenuBar()
            )
        }
    }

    private static func makeAIRClient() -> AIRClient {
        let originConfiguration = try? AIROriginResolver.resolve()
        return AIRClient(
            transport: URLSessionTransport(),
            originConfiguration: originConfiguration ?? .placeholder
        )
    }

    var body: some Scene {
        MenuBarExtra {
            UsagePopover(
                controller: controller,
                isSynthetic: isSynthetic
            )
        } label: {
            menuBarLabelView
        }
        .menuBarExtraStyle(.window)

        Window("EnMaaS Usage", id: DashboardWindowID.id) {
            DashboardWindow(controller: controller, isSynthetic: isSynthetic)
        }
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
        }

        Settings {
            SettingsView(
                controller: controller,
                menuMetricModel: menuMetricModel,
                thresholdNotifier: thresholdNotifier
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
        .task(id: controller.overview) {
            await thresholdNotifier.evaluateAndNotify(budget: controller.overview?.budget)
        }
    }
}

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
