import AppKit
import EnMaaSCore
import SwiftUI

enum OnboardingWindow {
    static let id = "air-setup"
    static let title = "Set up EnMaasBar"

    @MainActor
    static func open(using openWindow: OpenWindowAction) {
        NSApp.activate()
        openWindow(id: id)
    }
}

@MainActor
final class OnboardingLaunchPolicy {
    private let preferences: AppPreferences
    private let allowsAutomaticSetup: Bool
    private var handledLaunch = false

    init(preferences: AppPreferences, allowsAutomaticSetup: Bool) {
        self.preferences = preferences
        self.allowsAutomaticSetup = allowsAutomaticSetup
    }

    func shouldOpen(for assessment: AIRConnectionStatus) -> Bool {
        guard allowsAutomaticSetup, !handledLaunch, assessment != .unassessed else { return false }
        handledLaunch = true
        guard !preferences.setupDismissed else { return false }
        dismiss()
        return !assessment.allowsRefresh
    }

    func dismiss() {
        if allowsAutomaticSetup { preferences.setupDismissed = true }
    }
}

@MainActor
final class OnboardingModel: ObservableObject {
    enum Step: Equatable {
        case welcome, origin, guide, connect, finish
    }

    @Published private(set) var step: Step = .welcome
    @Published private(set) var candidate: AIROriginConfiguration?
    @Published var originText = ""
    @Published var key = ""
    @Published private(set) var issue: AIRConnectionIssue?
    @Published private(set) var hasLegacyCredential = false
    @Published private(set) var isWorking = false
    @Published private(set) var savedAccessNeeded = false
    @Published private(set) var acceptsNewOrigin = false
    @Published private(set) var confirmation: ConfirmedAIROrigin?

    private let connection: ConnectionModel
    private var session = UUID()
    private var submitting = false
    private var isEditingOrigin = false

    init(connection: ConnectionModel) {
        self.connection = connection
    }

    var canEditOrigin: Bool {
        step == .origin && (acceptsNewOrigin || (isEditingOrigin && candidate?.source == .configurationFile))
    }
    var guideURL: URL? { confirmation?.developerGuideURL }

    var canConfirm: Bool {
        if isWorking { return false }
        if canEditOrigin { return !originText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let candidate {
            return !(candidate.source == .environment && issue == .originMismatch)
        }
        return false
    }

    func begin(editingOrigin: Bool = false) async {
        guard !isWorking else { return }
        isEditingOrigin = editingOrigin
        step = .origin
        issue = nil
        key = ""
        confirmation = nil
        hasLegacyCredential = false
        savedAccessNeeded = false
        let current = session
        isWorking = true
        defer { if session == current { isWorking = false } }
        do {
            let candidate = try await connection.setupCandidate()
            guard session == current else { return }
            self.candidate = candidate
            acceptsNewOrigin = candidate == nil
            if isEditingOrigin, candidate?.source == .configurationFile, originText.isEmpty {
                originText = candidate?.origin.absoluteString ?? ""
            }
        } catch {
            guard session == current else { return }
            candidate = nil
            acceptsNewOrigin = false
            issue = AIRConnectionIssue(error)
        }
    }

    func confirm() async {
        guard step == .origin, canConfirm else { return }
        let current = session
        isWorking = true
        issue = nil
        defer { if session == current { isWorking = false } }
        do {
            let approval = try await connection.confirmSetupOrigin(
                canEditOrigin ? originText : candidate?.origin.absoluteString ?? "",
                isNew: candidate == nil,
                replacingOrigin: isEditingOrigin && canEditOrigin ? candidate?.origin : nil
            )
            guard session == current else { return }
            confirmation = approval.confirmation
            hasLegacyCredential = approval.hasLegacyCredential
            step = hasLegacyCredential ? .connect : .guide
        } catch {
            guard session == current else { return }
            issue = AIRConnectionIssue(error)
        }
    }

    func continueToConnect() {
        guard step == .guide, confirmation != nil else { return }
        step = .connect
    }

    func returnToOrigin() async {
        guard !isWorking else { return }
        confirmation = nil
        hasLegacyCredential = false
        key = ""
        await begin(editingOrigin: isEditingOrigin)
    }

    func submit() async {
        guard step == .connect, !isWorking, !savedAccessNeeded, let confirmation else { return }
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        if !hasLegacyCredential {
            let forbidden = CharacterSet.controlCharacters.union(.newlines)
            guard !trimmed.isEmpty, !key.unicodeScalars.contains(where: forbidden.contains) else {
                issue = .invalidCredential
                return
            }
        }

        let current = session
        issue = nil
        isWorking = true
        submitting = true
        let outcome: ConnectionModel.Result
        if hasLegacyCredential {
            outcome = await connection.migrateLegacy(confirmation: confirmation)
        } else {
            outcome = await connection.connect(trimmed, confirmation: confirmation)
        }
        guard session == current else { return }
        isWorking = false
        submitting = false
        switch outcome {
        case .saved:
            key = ""
            step = .finish
        case .savedAccessNeeded(let failure):
            key = ""
            issue = failure
            savedAccessNeeded = true
        case .failed(let failure):
            issue = failure
        case .cancelled:
            key = ""
        case .verified, .removed:
            break
        }
    }

    func retryAccess() async {
        guard savedAccessNeeded, !isWorking else { return }
        let current = session
        isWorking = true
        submitting = true
        let outcome = await connection.test()
        guard session == current else { return }
        isWorking = false
        submitting = false
        switch outcome {
        case .verified:
            issue = nil
            savedAccessNeeded = false
            step = .finish
        case .savedAccessNeeded(let failure), .failed(let failure):
            issue = failure
        default:
            break
        }
    }

    func close() {
        if submitting { connection.cancel() }
        session = UUID()
        key = ""
        originText = ""
        candidate = nil
        confirmation = nil
        issue = nil
        hasLegacyCredential = false
        isWorking = false
        submitting = false
        savedAccessNeeded = false
        acceptsNewOrigin = false
        isEditingOrigin = false
        step = .welcome
    }
}

struct OnboardingView: View {
    private enum EntryField: Hashable { case origin, key }

    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @FocusState private var focusedField: EntryField?
    @StateObject private var model: OnboardingModel
    @ObservedObject private var controller: UsageController
    @ObservedObject private var settingsNavigation: SettingsNavigation
    private let launchPolicy: OnboardingLaunchPolicy
    private let usesKeychain: Bool

    init(
        controller: UsageController, launchPolicy: OnboardingLaunchPolicy,
        usesKeychain: Bool, settingsNavigation: SettingsNavigation
    ) {
        self.controller = controller
        self.settingsNavigation = settingsNavigation
        self.launchPolicy = launchPolicy
        self.usesKeychain = usesKeychain
        _model = StateObject(wrappedValue: OnboardingModel(connection: controller.connectionModel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch model.step {
            case .welcome: welcome
            case .origin: origin
            case .guide: guide
            case .connect: connect
            case .finish: finish
            }
        }
        .padding(24)
        .frame(width: 430, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.step) { _, step in
            switch step {
            case .origin: focusedField = .origin
            case .connect: focusedField = model.hasLegacyCredential ? nil : .key
            default: focusedField = nil
            }
        }
        .onChange(of: model.canEditOrigin) { _, editing in
            if editing { focusedField = .origin }
        }
        .onReceive(settingsNavigation.$editingOrigin) { requested in
            if requested {
                Task {
                    guard settingsNavigation.consumeOriginEditRequest() else { return }
                    await model.begin(editingOrigin: true)
                }
            }
        }
        .background(NonrestorableSetupWindow())
        .onDisappear(perform: closeSetup)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("See your EnMaaS usage in the menu bar.")
            Text("Connect your AIR personal API key to see your usage, estimated spend, and budget status.")
            HStack {
                Button("Skip for Now", role: .cancel, action: dismissSetup)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Continue") { Task { await model.begin() } }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var origin: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Confirm your AIR origin")
            Text("Confirm this is the AIR address supplied by your organization.")
            if model.canEditOrigin {
                TextField("HTTPS origin", text: $model.originText, prompt: Text(AIROriginConfiguration.placeholderOrigin.absoluteString))
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .origin)
                    .disabled(model.isWorking)
                if model.candidate != nil {
                    Text("To change origins, verify a personal key for the new AIR address.")
                        .foregroundStyle(.secondary)
                }
            } else if let candidate = model.candidate {
                Text(candidate.origin.absoluteString).font(.body.monospaced())
                    .textSelection(.enabled)
                Text(sourceDescription(candidate.source))
                    .foregroundStyle(.secondary)
            }
            if model.issue == .invalidConfiguration(.invalidOverride) {
                Text("ENMAAS_AIR_ORIGIN takes precedence. Correct it at its source and relaunch EnMaasBar.")
                    .foregroundStyle(.red)
            } else if model.issue == .originMismatch, model.candidate?.source == .environment {
                Text("The environment override does not match the saved connection. Correct ENMAAS_AIR_ORIGIN at its source and relaunch EnMaasBar.")
                    .foregroundStyle(.red)
            } else {
                feedback
            }
            HStack {
                cancelButton
                Spacer()
                if model.candidate == nil, model.issue != nil, !model.canEditOrigin {
                    Button("Check Again") { Task { await model.begin() } }
                        .disabled(model.isWorking)
                }
                Button("Confirm Origin") { Task { await model.confirm() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canConfirm)
            }
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Get your personal API key")
            Text("Open the AIR Developer Guide and find **Personal API key**.")
            if let guideURL = model.guideURL {
                Button("Open Developer Guide") { openURL(guideURL) }
            }
            Text("If you’ve lost your key, use AIR to manage its replacement.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Back") { Task { await model.returnToOrigin() } }
                cancelButton
                Spacer()
                Button("Continue", action: model.continueToConnect).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(model.hasLegacyCredential ? "Verify your existing key" : "Connect to AIR")
            if let confirmed = model.confirmation {
                Text(confirmed.configuration.origin.absoluteString).font(.body.monospaced())
            }
            if model.savedAccessNeeded {
                Text(usesKeychain ? "Saved, Keychain access needed." : "Saved, credential access needed.")
                    .foregroundStyle(.secondary)
            } else if model.hasLegacyCredential {
                Text("Verify your saved key with the confirmed AIR origin.")
            } else {
                SecureField("AIR personal API key", text: $model.key)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .key)
                    .disabled(model.isWorking)
            }
            feedback
            HStack {
                Button("Back") { Task { await model.returnToOrigin() } }
                    .disabled(model.isWorking || model.savedAccessNeeded)
                cancelButton
                Spacer()
                if model.savedAccessNeeded {
                    Button("Retry Access") {
                        Task {
                            await model.retryAccess()
                            if model.step == .finish { await controller.refresh() }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isWorking)
                } else {
                    Button("Verify & Save") { Task { await model.submit() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isWorking || (!model.hasLegacyCredential && model.key.isEmpty))
                }
            }
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("AIR connection verified.")
            Text(usesKeychain ? "Your key is saved in Keychain." : "Your key is saved in the local credential file.")
            if let error = controller.lastError {
                Text(error).foregroundStyle(.secondary)
            } else if controller.overview == nil {
                Text("Waiting for your first refresh").foregroundStyle(.secondary)
            }
            HStack {
                Button("Open Usage") {
                    openWindow(id: DashboardWindowID.id)
                    dismissSetup()
                }
                Spacer()
                Button("Done", action: dismissSetup).keyboardShortcut(.defaultAction)
            }
        }
    }

    @ViewBuilder private var feedback: some View {
        if model.isWorking {
            ProgressView("Checking AIR connection").controlSize(.small)
        } else if let issue = model.issue {
            Text(issue.message).foregroundStyle(.red)
        }
    }

    private var cancelButton: some View {
        Button("Cancel", role: .cancel, action: dismissSetup).keyboardShortcut(.cancelAction)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
    }

    private func sourceDescription(_ source: AIROriginConfiguration.Source) -> String {
        switch source {
        case .environment: "ENMAAS_AIR_ORIGIN takes precedence over the local configuration."
        case .configurationFile: "From the local configuration file."
        case .explicit, .placeholder: "Entered during setup."
        }
    }

    private func closeSetup() {
        launchPolicy.dismiss()
        model.close()
    }

    private func dismissSetup() {
        closeSetup()
        dismissWindow(id: OnboardingWindow.id)
    }
}

private struct NonrestorableSetupWindow: NSViewRepresentable {
    final class WindowMarker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.isRestorable = false
        }
    }

    func makeNSView(context: Context) -> WindowMarker { WindowMarker() }
    func updateNSView(_ view: WindowMarker, context: Context) {}
}
