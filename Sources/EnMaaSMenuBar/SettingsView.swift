import AppKit
import EnMaaSCore
import ServiceManagement
import SwiftUI

struct SettingsMetricOption: Identifiable, Equatable {
    let metric: MenuMetric
    let title: String

    var id: MenuMetric { metric }

    static let all: [Self] = MenuMetric.allCases.filter { $0 == $0.canonicalValue }.map { metric in
        Self(metric: metric, title: Self.title(for: metric))
    }

    private static func title(for metric: MenuMetric) -> String {
        switch metric.canonicalValue {
        case .compactTokens: "Compact total tokens"
        case .allPlatformMTDSpend: "All-platform month-to-date spend"
        default: "EnMaaS month-to-date spend"
        }
    }
}

struct SettingsLabelStyleOption: Identifiable, Equatable {
    let style: MenuBarLabelStyle
    let title: String

    var id: MenuBarLabelStyle { style }

    static let all: [Self] = [
        Self(style: .compact, title: "Compact text"),
        Self(style: .iconOnly, title: "Icon only"),
    ]
}

struct SettingsThresholdState: Equatable {
    let budgetAvailability: BudgetAvailability
    let hasSavedOptIn: Bool

    var isEnabled: Bool { hasSavedOptIn || budgetAvailability.hasTarget }
    var disabledReason: String? { budgetAvailability.message }
}

enum LaunchAtLoginStatus: Equatable {
    case enabled, requiresApproval, notRegistered, unavailable

    var isRegistered: Bool { self == .enabled || self == .requiresApproval }
}

@MainActor
protocol LaunchAtLoginService {
    var status: LaunchAtLoginStatus { get }
    func setEnabled(_ enabled: Bool) throws
}

@MainActor
private struct SMAppServiceLaunchAtLogin: LaunchAtLoginService {
    private let service: SMAppService = .mainApp

    var status: LaunchAtLoginStatus {
        switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered: .notRegistered
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case connection, general, notifications, about

    var id: Self { self }

    var title: String {
        switch self {
        case .connection: "Connection"
        case .general: "General"
        case .notifications: "Notifications"
        case .about: "About & Privacy"
        }
    }

    var symbol: String {
        switch self {
        case .connection: "link"
        case .general: "gearshape"
        case .notifications: "bell"
        case .about: "info.circle"
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var pane: SettingsPane = .connection
    @Published private(set) var editingOrigin = false

    func editOrigin(using openWindow: OpenWindowAction) {
        editingOrigin = true
        OnboardingWindow.open(using: openWindow)
    }

    func consumeOriginEditRequest() -> Bool {
        guard editingOrigin else { return false }
        editingOrigin = false
        return true
    }

    func openConnection(using openSettings: OpenSettingsAction) {
        pane = .connection
        NSApp.activate()
        openSettings()
    }
}

struct SettingsView: View {
    @ObservedObject var controller: UsageController
    @ObservedObject var menuMetricModel: MenuMetricModel
    @ObservedObject var thresholdNotifier: ThresholdNotifier
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject private var connectionModel: ConnectionModel
    @StateObject private var formModel = SettingsFormModel()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL

    let runMode: AppRunMode
    private let build = SettingsBuildInfo()

    init(
        controller: UsageController,
        menuMetricModel: MenuMetricModel,
        thresholdNotifier: ThresholdNotifier,
        navigation: SettingsNavigation,
        runMode: AppRunMode
    ) {
        self.controller = controller
        self.connectionModel = controller.connectionModel
        self.menuMetricModel = menuMetricModel
        self.thresholdNotifier = thresholdNotifier
        self.navigation = navigation
        self.runMode = runMode
    }

    var body: some View {
        TabView(selection: $navigation.pane) {
            ForEach(SettingsPane.allCases) { pane in
                paneBody(pane)
                    .formStyle(.grouped)
                    .tabItem { Label(pane.title, systemImage: pane.symbol) }
                    .tag(pane)
            }
        }
        .frame(width: 560, height: 480)
        .task(id: navigation.pane) {
            switch navigation.pane {
            case .connection: await updateConnectionDisplay()
            case .general: formModel.syncLaunchAtLogin()
            case .notifications: await thresholdNotifier.refreshAuthorization()
            case .about: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            formModel.syncLaunchAtLogin()
            if navigation.pane == .connection {
                Task { await updateConnectionDisplay() }
            }
        }
        .onChange(of: connectionModel.status) { _, _ in
            Task { await updateConnectionDisplay() }
        }
        .onDisappear {
            if formModel.isSubmittingKey {
                connectionModel.cancel()
            }
            formModel.clearKey()
        }
        .confirmationDialog(
            "Confirm your organization’s AIR origin", isPresented: $formModel.confirmingOrigin,
            titleVisibility: .visible, presenting: formModel.pendingOrigin
        ) { candidate in
            Button("Confirm \(candidate.origin.absoluteString)") {
                formModel.confirmedOrigin = candidate
            }
            Button("Cancel", role: .cancel) { formModel.clearKey() }
        }
        .alert("Remove local reporting key?", isPresented: $formModel.confirmingRemoval) {
            Button("Remove Local Key", role: .destructive) {
                Task {
                    if await connectionModel.remove() == .removed { formModel.clearKey() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The key remains active in AIR. Removing it clears this app’s local connection.")
        }
    }

    @ViewBuilder private func paneBody(_ pane: SettingsPane) -> some View {
        switch pane {
        case .connection: connectionPane
        case .general: generalPane
        case .notifications: notificationsPane
        case .about: aboutPane
        }
    }

    private var connectionPane: some View {
        Form {
            Section("AIR connection") {
                LabeledContent("Status", value: connectionStatusTitle)
                if let origin = formModel.effectiveOrigin {
                    LabeledContent("AIR origin", value: origin.origin.absoluteString)
                    LabeledContent("Source", value: origin.source == .environment ? "Environment override" : "Local configuration")
                    if origin.source == .environment {
                        Text("ENMAAS_AIR_ORIGIN takes precedence. Change it at its source and relaunch EnMaasBar.")
                            .foregroundStyle(.secondary)
                    } else if origin.source == .configurationFile {
                        Button("Edit AIR Origin…") { navigation.editOrigin(using: openWindow) }
                            .disabled(connectionModel.operation != nil)
                    }
                }
                if runMode != .production {
                    LabeledContent("Run mode", value: runMode.title)
                }
                if let message = connectionModel.statusMessage {
                    Text(message).foregroundStyle(.secondary)
                }
                if let result = connectionModel.result, let message = result.message,
                   message != connectionModel.statusMessage {
                    Text(message).foregroundStyle(result.isFailure ? Color.red : Color.secondary)
                }

                LabeledContent("Last connection check") { dateValue(connectionModel.lastCheckAt) }
                LabeledContent("Last successful usage refresh") { dateValue(controller.overview?.refreshedAt) }

                Button(connectionTestTitle) {
                    Task { await connectionModel.test() }
                }
                .disabled(connectionModel.operation != nil)
                if let url = confirmedGuideURL {
                    Link("Open Developer Guide", destination: url)
                }
                Button("Add or Replace Personal API Key…") {
                    Task { await prepareKeyEntry() }
                }
                .disabled(connectionModel.operation != nil)
                if !connectionModel.status.allowsRefresh {
                    Button(connectionModel.setupActionTitle) {
                        OnboardingWindow.open(using: openWindow)
                    }
                }
                if formModel.confirmedOrigin != nil {
                    SecureField("AIR personal API key", text: $formModel.replacementKey)
                        .autocorrectionDisabled()
                        .disabled(connectionModel.operation != nil)
                    Button("Verify & Save") {
                        Task { await saveKey() }
                    }
                    .disabled(formModel.replacementKey.isEmpty || connectionModel.operation != nil)
                }
                if connectionModel.operation?.canCancel == true, formModel.isSubmittingKey {
                    Button("Cancel connection check") {
                        connectionModel.cancel()
                        formModel.clearKey()
                    }
                } else if formModel.confirmedOrigin != nil {
                    Button("Cancel key entry") { formModel.clearKey() }
                }

                Button("Remove Local Key…", role: .destructive) { formModel.confirmingRemoval = true }
                    .disabled(connectionModel.operation != nil)
            }

            if let issue = controller.widgetStorageIssue {
                Section("Widget data") {
                    Text(issue.message).foregroundStyle(.red)
                    if issue == .cannotClear {
                        Button("Retry widget cleanup") { Task { await controller.retryWidgetCleanup() } }
                        Text("Remove the placed widget if it still shows previous usage.")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Retry widget update") { Task { await controller.refresh() } }
                    }
                }
            }

            Section {
                DisclosureGroup("Diagnostics") {
                    Text(diagnostics.text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button("Copy Diagnostics") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(diagnostics.text, forType: .string)
                    }
                }
            }
        }
    }

    private var generalPane: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: $formModel.launchAtLogin)
                if formModel.launchStatus == .requiresApproval {
                    Text("Allow EnMaasBar in Login Items to finish enabling launch at login.")
                        .foregroundStyle(.secondary)
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = formModel.settingsError {
                    Text(error).foregroundStyle(.red)
                    Button("Retry Launch at Login") { formModel.retryLaunchAtLogin() }
                }
            }

            Section("Menu bar") {
                Picker("Metric", selection: $menuMetricModel.menuMetric) {
                    ForEach(SettingsMetricOption.all) { option in
                        Text(option.title).tag(option.metric)
                    }
                }
                Picker("Label style", selection: $menuMetricModel.labelStyle) {
                    ForEach(SettingsLabelStyleOption.all) { option in
                        Text(option.title).tag(option.style)
                    }
                }
            }

            Section("Refresh") {
                Text("Automatic refresh every \(Int(UsageController.refreshIntervalSeconds / 60)) minutes while connected.")
                    .foregroundStyle(.secondary)
                LabeledContent("Last successful usage refresh") { dateValue(controller.overview?.refreshedAt) }
                Button("Refresh Now") {
                    Task { await formModel.refresh(using: controller) }
                }
                .disabled(!connectionModel.status.allowsRefresh || formModel.isRefreshing || controller.state == .loading)
                if formModel.isRefreshing || controller.state == .loading {
                    ProgressView("Refreshing AIR usage").controlSize(.small)
                }
            }
        }
    }

    private var notificationsPane: some View {
        let thresholdState = SettingsThresholdState(
            budgetAvailability: thresholdNotifier.budgetAvailability,
            hasSavedOptIn: thresholdNotifier.thresholdPercent != nil || thresholdNotifier.isRequestingPermission
        )
        return Form {
            Section("Budget notifications") {
                Toggle("Notify when estimated spend crosses the budget threshold", isOn: thresholdEnabledBinding)
                    .disabled(!thresholdState.isEnabled)

                if let reason = thresholdState.disabledReason {
                    Text(reason).foregroundStyle(.secondary)
                }
                if thresholdNotifier.isRequestingPermission {
                    ProgressView("Waiting for notification permission").controlSize(.small)
                }
                if thresholdNotifier.thresholdPercent != nil {
                    Stepper("Threshold: \(thresholdPercentBinding.wrappedValue)%", value: thresholdPercentBinding, in: 1...100)
                        .accessibilityLabel("Estimated spend threshold percent")
                        .accessibilityValue("\(thresholdPercentBinding.wrappedValue) percent")
                        .disabled(!thresholdState.budgetAvailability.hasTarget)
                }
                if let message = thresholdNotifier.authorization.message {
                    Text(message).foregroundStyle(.secondary)
                }
                if thresholdNotifier.authorization.needsSystemSettings {
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            openURL(url)
                        }
                    }
                }
                if let error = thresholdNotifier.notificationError {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
    }

    private var aboutPane: some View {
        Form {
            Section("EnMaasBar") {
                LabeledContent("Version", value: build.version ?? "Unavailable")
                if let fullVersion = build.fullVersion {
                    LabeledContent("Full build version", value: fullVersion)
                }
                if let revision = build.revision {
                    LabeledContent("Source revision") {
                        Text(revision).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
                if let channel = build.channel { LabeledContent("Release channel", value: channel) }
                if let url = build.repository?.appending(path: "releases") {
                    Link("View Releases", destination: url)
                }
                Text("If you installed with Homebrew, use Homebrew to upgrade.")
                    .foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Text("In normal launches, EnMaasBar keeps your personal key in Keychain. Authenticated requests go to your approved AIR host.")
                Text("EnMaasBar saves a local usage summary for WidgetKit. Placed widgets can show that summary on your desktop. Add or remove widgets through macOS.")
                if let privacy = build.sourceLink("SECURITY.md") {
                    Link("Privacy & Security", destination: privacy)
                }
                if let license = build.sourceLink("LICENSE") {
                    Link("License", destination: license)
                }
                if let support = build.repository?.appending(path: "issues") {
                    Link("Support", destination: support)
                }
            }
        }
    }

    private var connectionStatusTitle: String {
        switch connectionModel.status {
        case .unassessed: "Checking"
        case .ready: "Verified"
        case .legacyCredential: "Existing key needs confirmation"
        case .savedAccessNeeded: "Saved key needs access"
        case .unavailable(.missingConfiguration), .unavailable(.missingCredential): "Disconnected"
        case .unavailable: "Needs attention"
        }
    }

    private var confirmedGuideURL: URL? {
        guard case .ready(let approved?) = connectionModel.status,
              approved.origin == formModel.effectiveOrigin?.origin else { return nil }
        return approved.origin.appending(path: "developer-guide")
    }

    private var connectionTestTitle: String {
        switch connectionModel.status {
        case .savedAccessNeeded(.keychainAccessDenied), .savedAccessNeeded(.keychainUnavailable):
            "Retry Keychain Access"
        case .savedAccessNeeded:
            "Retry Credential Access"
        default:
            "Test Connection"
        }
    }

    private var diagnostics: SettingsDiagnostics {
        SettingsDiagnostics(
            build: build, os: ProcessInfo.processInfo.operatingSystemVersion,
            connection: connectionModel.status, origin: formModel.effectiveOrigin,
            lastCheck: connectionModel.lastCheckAt, lastRefresh: controller.overview?.refreshedAt,
            mode: runMode
        )
    }

    private func dateValue(_ date: Date?) -> some View {
        Text(date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Unavailable")
    }

    private var thresholdEnabledBinding: Binding<Bool> {
        Binding(
            get: { thresholdNotifier.thresholdPercent != nil || thresholdNotifier.isRequestingPermission },
            set: { enabled in Task { await thresholdNotifier.setEnabled(enabled) } }
        )
    }

    private var thresholdPercentBinding: Binding<Int> {
        Binding(
            get: { thresholdNotifier.thresholdPercent ?? ThresholdNotifier.defaultThresholdPercent },
            set: { thresholdNotifier.setThresholdPercent($0) }
        )
    }

    private func updateConnectionDisplay() async {
        await connectionModel.assessLaunch()
        let origin = try? await connectionModel.setupCandidate()
        if let expectedOrigin = formModel.confirmedOrigin?.origin ?? formModel.pendingOrigin?.origin,
           expectedOrigin != origin?.origin {
            formModel.clearKey()
            formModel.confirmingOrigin = false
        }
        formModel.effectiveOrigin = origin
    }

    private func prepareKeyEntry() async {
        do {
            if let candidate = try await connectionModel.candidate(),
               !(candidate.source == .environment && connectionModel.status.issue == .originMismatch) {
                formModel.pendingOrigin = candidate
                formModel.confirmingOrigin = true
                return
            }
        } catch {
            // The setup window presents origin validation and correction.
        }
        OnboardingWindow.open(using: openWindow)
    }

    private func saveKey() async {
        guard let origin = formModel.confirmedOrigin else { return }
        formModel.isSubmittingKey = true
        defer { formModel.isSubmittingKey = false }
        switch await connectionModel.connect(formModel.replacementKey, confirmedOrigin: origin.origin) {
        case .saved, .savedAccessNeeded, .cancelled: formModel.clearKey()
        default: break
        }
    }
}

@MainActor
final class SettingsFormModel: ObservableObject {
    @Published var replacementKey = ""
    @Published var confirmingRemoval = false
    @Published var pendingOrigin: AIROriginConfiguration?
    @Published var confirmedOrigin: AIROriginConfiguration?
    @Published var effectiveOrigin: AIROriginConfiguration?
    @Published var confirmingOrigin = false
    @Published var isSubmittingKey = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var launchStatus: LaunchAtLoginStatus = .notRegistered
    @Published private(set) var settingsError: String?
    @Published var launchAtLogin = false {
        didSet {
            guard !isSynchronizingLaunchAtLogin, oldValue != launchAtLogin else { return }
            changeLaunchAtLogin(launchAtLogin)
        }
    }

    private let launchAtLoginService: any LaunchAtLoginService
    private var isSynchronizingLaunchAtLogin = false
    private var failedLaunchRequest: Bool?

    init(launchAtLoginService: any LaunchAtLoginService = SMAppServiceLaunchAtLogin()) {
        self.launchAtLoginService = launchAtLoginService
    }

    func syncLaunchAtLogin() {
        isSynchronizingLaunchAtLogin = true
        launchStatus = launchAtLoginService.status
        launchAtLogin = launchStatus.isRegistered
        isSynchronizingLaunchAtLogin = false
        if failedLaunchRequest == launchAtLogin {
            failedLaunchRequest = nil
            settingsError = nil
        }
    }

    func retryLaunchAtLogin() {
        if let failedLaunchRequest { changeLaunchAtLogin(failedLaunchRequest) }
    }

    private func changeLaunchAtLogin(_ enabled: Bool) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            failedLaunchRequest = nil
            settingsError = nil
        } catch {
            failedLaunchRequest = enabled
            settingsError = "Could not update login registration."
        }
        syncLaunchAtLogin()
    }

    func clearKey() {
        replacementKey = ""
        pendingOrigin = nil
        confirmedOrigin = nil
    }

    func refresh(using controller: UsageController) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await controller.refresh()
    }
}
