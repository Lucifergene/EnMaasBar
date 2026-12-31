import EnMaaSCore
import ServiceManagement
import SwiftUI

struct SettingsMetricOption: Identifiable, Equatable {
    let metric: MenuMetric
    let title: String

    var id: MenuMetric { metric }

    static let all: [Self] = MenuMetric.allCases.map { metric in
        Self(metric: metric, title: Self.title(for: metric))
    }

    private static func title(for metric: MenuMetric) -> String {
        switch metric {
        case .estimatedSpend:
            return "Estimated spend (legacy)"
        case .thisMonthSpend:
            return "This month spend (legacy)"
        case .compactTokens:
            return "Compact total tokens"
        case .enmaasMTDSpend:
            return "EnMaaS month-to-date spend"
        case .allPlatformMTDSpend:
            return "All-platform month-to-date spend"
        }
    }
}

struct SettingsLabelStyleOption: Identifiable, Equatable {
    let style: MenuBarLabelStyle
    let title: String

    var id: MenuBarLabelStyle { style }

    static let all: [Self] = MenuBarLabelStyle.allCases.map { style in
        Self(style: style, title: Self.title(for: style))
    }

    private static func title(for style: MenuBarLabelStyle) -> String {
        switch style {
        case .compact:
            return "Compact text"
        case .iconOnly:
            return "Icon only"
        }
    }
}

struct SettingsThresholdState: Equatable {
    let hasBudgetConfigured: Bool

    var isEnabled: Bool { hasBudgetConfigured }
    var disabledReason: String? { hasBudgetConfigured ? nil : "no budget configured" }
}

@MainActor
protocol LaunchAtLoginService {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

@MainActor
private struct SMAppServiceLaunchAtLogin: LaunchAtLoginService {
    private let service: SMAppService

    init(service: SMAppService = .mainApp) {
        self.service = service
    }

    var isEnabled: Bool {
        service.status == .enabled
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }
}

struct SettingsView: View {
    @ObservedObject var controller: UsageController
    @ObservedObject var menuMetricModel: MenuMetricModel
    @ObservedObject var thresholdNotifier: ThresholdNotifier
    @StateObject private var formModel: SettingsFormModel

    init(
        controller: UsageController,
        menuMetricModel: MenuMetricModel,
        thresholdNotifier: ThresholdNotifier
    ) {
        self.controller = controller
        self.menuMetricModel = menuMetricModel
        self.thresholdNotifier = thresholdNotifier
        _formModel = StateObject(
            wrappedValue: SettingsFormModel()
        )
    }

    var body: some View {
        let thresholdState = SettingsThresholdState(
            hasBudgetConfigured: controller.overview?.hasBudgetConfigured ?? false
        )

        Form {
            Section("Reporting key") {
                SecureField("New reporting key", text: $formModel.replacementKey)
                Button("Verify and replace") {
                    Task {
                        do {
                            try await controller.replaceCredential(formModel.replacementKey)
                            formModel.replacementKey = ""
                            formModel.settingsError = nil
                        } catch {
                            formModel.settingsError = "Could not verify or save the reporting key."
                        }
                    }
                }
                .disabled(formModel.replacementKey.isEmpty)

                if formModel.confirmingRemoval {
                    Button("Confirm local removal", role: .destructive) {
                        do {
                            try controller.removeCredential()
                            formModel.confirmingRemoval = false
                            formModel.settingsError = nil
                        } catch {
                            formModel.settingsError = "Could not remove the local reporting key."
                        }
                    }
                } else {
                    Button("Remove local key", role: .destructive) {
                        formModel.confirmingRemoval = true
                    }
                }
            }

            Section("Menu-bar label") {
                Picker("Metric", selection: $menuMetricModel.menuMetric) {
                    ForEach(SettingsMetricOption.all) { option in
                        Text(option.title).tag(option.metric)
                    }
                }
                .pickerStyle(.radioGroup)
                .onChange(of: menuMetricModel.menuMetric) { _, _ in
                    Task { await controller.preferencesDidChange() }
                }

                Picker("Label style", selection: $menuMetricModel.labelStyle) {
                    ForEach(SettingsLabelStyleOption.all) { option in
                        Text(option.title).tag(option.style)
                    }
                }
                .onChange(of: menuMetricModel.labelStyle) { _, _ in
                    Task { await controller.preferencesDidChange() }
                }
            }

            Section("Budget threshold") {
                Toggle(
                    "Notify when spend crosses a threshold",
                    isOn: thresholdEnabledBinding
                )
                .disabled(!thresholdState.isEnabled)

                if let disabledReason = thresholdState.disabledReason {
                    Text(disabledReason)
                        .foregroundStyle(.secondary)
                }

                if thresholdNotifier.thresholdPercent != nil {
                    HStack {
                        TextField(
                            "Percent",
                            value: thresholdPercentBinding,
                            format: .number
                        )
                        .frame(width: 70)
                        .disabled(!thresholdState.isEnabled)

                        Stepper(
                            "Percent",
                            value: thresholdPercentBinding,
                            in: 1...100
                        )
                        .disabled(!thresholdState.isEnabled)
                    }
                }

                if let notificationError = thresholdNotifier.notificationError {
                    Text(notificationError)
                        .foregroundStyle(.red)
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: $formModel.launchAtLogin)
            }

            if let error = formModel.settingsError {
                Text(error)
                    .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .frame(width: 430, height: 560)
        .onAppear {
            formModel.syncLaunchAtLogin()
        }
    }

    private var thresholdEnabledBinding: Binding<Bool> {
        Binding(
            get: { thresholdNotifier.thresholdPercent != nil },
            set: { enabled in
                Task {
                    await setThresholdEnabled(enabled)
                }
            }
        )
    }

    private var thresholdPercentBinding: Binding<Int> {
        Binding(
            get: {
                thresholdNotifier.thresholdPercent ?? ThresholdNotifier.defaultThresholdPercent
            },
            set: { percent in
                thresholdNotifier.setThresholdPercent(percent)
                Task {
                    await thresholdNotifier.evaluateAndNotify(budget: controller.overview?.budget)
                }
            }
        )
    }

    private func setThresholdEnabled(_ enabled: Bool) async {
        await thresholdNotifier.setEnabled(enabled)
        await thresholdNotifier.evaluateAndNotify(budget: controller.overview?.budget)
    }
}

@MainActor
final class SettingsFormModel: ObservableObject {
    @Published var replacementKey = ""
    @Published var confirmingRemoval = false
    @Published var launchAtLogin = false {
        didSet {
            guard !isSynchronizingLaunchAtLogin else { return }
            do {
                try launchAtLoginService.setEnabled(launchAtLogin)
                settingsError = nil
            } catch {
                isSynchronizingLaunchAtLogin = true
                launchAtLogin = launchAtLoginService.isEnabled
                isSynchronizingLaunchAtLogin = false
                settingsError = "Could not update login registration."
            }
        }
    }
    @Published var settingsError: String?

    private let launchAtLoginService: any LaunchAtLoginService
    private var isSynchronizingLaunchAtLogin = false

    init(launchAtLoginService: any LaunchAtLoginService = SMAppServiceLaunchAtLogin()) {
        self.launchAtLoginService = launchAtLoginService
    }

    func syncLaunchAtLogin() {
        isSynchronizingLaunchAtLogin = true
        launchAtLogin = launchAtLoginService.isEnabled
        isSynchronizingLaunchAtLogin = false
    }
}
