import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

@MainActor
struct OnboardingTests {
    private let origin = "https://approved-air.example.test:8443"

    @Test(arguments: [AIRConnectionIssue.missingConfiguration, .missingCredential])
    func firstAssessmentOpensSetupOnlyOnce(_ reason: AIRConnectionIssue) throws {
        let fixture = try SetupPreferencesFixture()
        let policy = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        #expect(!policy.shouldOpen(for: .unassessed))
        #expect(policy.shouldOpen(for: .unavailable(reason)))
        #expect(!policy.shouldOpen(for: .unavailable(reason)))
        let relaunched = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        #expect(!relaunched.shouldOpen(for: .unavailable(reason)))
    }

    @Test func skipPersistsOnlyTheNonSecretDismissalFlag() throws {
        let fixture = try SetupPreferencesFixture()
        let policy = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        policy.dismiss()

        let relaunched = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        #expect(!relaunched.shouldOpen(for: .unavailable(.missingCredential)))
        #expect(fixture.preferences.setupDismissed)
        #expect(fixture.defaults.persistentDomain(forName: fixture.name)?.keys.sorted() == ["setupDismissed"])
        #expect(fixture.preferences.thresholdPercent == nil)
    }

    @Test func existingBindingDoesNotAutoOpenOnLaunchOrAfterRemoval() throws {
        let fixture = try SetupPreferencesFixture()
        let policy = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        let configuration = try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": origin])
        #expect(!policy.shouldOpen(for: .ready(configuration)))
        #expect(!policy.shouldOpen(for: .unavailable(.missingCredential)))
        let relaunched = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: true)
        #expect(!relaunched.shouldOpen(for: .unavailable(.missingCredential)))
    }

    @Test func isolatedDevelopmentAndSyntheticLaunchesNeverDismissProductionSetup() throws {
        let fixture = try SetupPreferencesFixture()
        let isolated = OnboardingLaunchPolicy(preferences: fixture.preferences, allowsAutomaticSetup: false)
        #expect(!isolated.shouldOpen(for: .unavailable(.missingConfiguration)))
        isolated.dismiss()
        #expect(!fixture.preferences.setupDismissed)
    }

    @Test func absentOriginCanBeEnteredAndGuideNeedsConfirmation() async throws {
        let fixture = try OnboardingFixture()
        let model = fixture.model
        #expect(model.step == .welcome)
        #expect(model.guideURL == nil)
        await model.begin()
        #expect(model.step == .origin)
        #expect(model.canEditOrigin)
        #expect(model.guideURL == nil)
        model.originText = origin
        #expect(model.guideURL == nil)
        await model.confirm()

        #expect(model.step == .guide)
        #expect(model.guideURL?.absoluteString == origin + "/developer-guide")
        #expect(model.guideURL?.fragment == nil)
        #expect(!fixture.hasConfiguration)
        #expect(await fixture.transport.requestCount == 0)
    }

    @Test func invalidEnvironmentOverrideCannotExposeGuideOrCredentialEntry() async throws {
        let fixture = try OnboardingFixture(environment: ["ENMAAS_AIR_ORIGIN": "http://wrong.example.test"])
        let model = fixture.model
        await model.begin()
        #expect(model.issue == .invalidConfiguration(.invalidOverride))
        #expect(!model.canEditOrigin)
        model.originText = origin
        await model.confirm()
        model.continueToConnect()
        #expect(model.step == .origin)
        #expect(model.guideURL == nil)
        #expect(await fixture.transport.requestCount == 0)
    }

    @Test func keychainDenialStaysOnTheOriginStepWithoutOpeningTheGuide() async {
        let transport = SetupTransport(gate: nil)
        let connection = AIRConnection(store: DeniedOnboardingKeychain(), transport: transport) {
            try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": "https://approved-air.example.test:8443"])
        }
        let model = OnboardingModel(connection: ConnectionModel(engine: UsageEngine(connection: connection)))

        await model.begin()
        await model.confirm()
        #expect(model.issue == .keychainAccessDenied)
        #expect(model.step == .origin)
        #expect(model.guideURL == nil)
        #expect(await transport.requestCount == 0)
    }

    @Test func completedConnectionPersistsTheConfirmedOriginAndBoundKey() async throws {
        let fixture = try OnboardingFixture()
        let model = fixture.model
        await model.begin()
        model.originText = origin
        await model.confirm()
        model.continueToConnect()
        try #require(model.step == .connect)
        model.key = "  synthetic-personal-key  "
        await model.submit()

        #expect(model.step == .finish)
        #expect(model.key.isEmpty)
        #expect(fixture.hasConfiguration)
        let saved = try AIROriginResolver.resolve(environment: [:], homeDirectory: fixture.home)
        #expect(saved.origin.absoluteString == origin)
        let configFile = fixture.home.appending(path: AIROriginResolver.configurationPath)
        let attributes = try FileManager.default.attributesOfItem(atPath: configFile.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(try fixture.hasBoundCredential(at: origin))
    }

    @Test func closingDuringVerificationNeverPersistsOriginOrKey() async throws {
        let gate = SetupVerificationGate()
        let fixture = try OnboardingFixture(gate: gate)
        let model = fixture.model
        await model.begin()
        model.originText = origin
        await model.confirm()
        model.continueToConnect()
        try #require(model.step == .connect)
        model.key = "synthetic-personal-key"
        async let submit: Void = model.submit()
        await gate.waitForRequest()
        model.close()
        await gate.release()
        await submit

        #expect(model.key.isEmpty)
        #expect(model.guideURL == nil)
        #expect(model.step == .welcome)
        #expect(!fixture.hasConfiguration)
        #expect(try !fixture.hasBoundCredential(at: origin))
    }

    @Test func validEnvironmentOverrideIsReadOnlyAndCanBeConfirmed() async throws {
        let fixture = try OnboardingFixture(environment: ["ENMAAS_AIR_ORIGIN": origin])
        let model = fixture.model
        await model.begin()
        #expect(model.candidate?.source == .environment)
        #expect(!model.canEditOrigin)

        model.originText = "https://ignored-input.example.test"
        #expect(model.guideURL == nil)
        await model.confirm()
        #expect(model.guideURL?.absoluteString == origin + "/developer-guide")
        #expect(await fixture.transport.requestCount == 0)
        #expect(!fixture.hasConfiguration)
    }

    @Test func changedEnvironmentCannotUseAnExistingBindingAtAnotherOrigin() async throws {
        let fixture = try OnboardingFixture(environment: ["ENMAAS_AIR_ORIGIN": origin])
        let unrelated = try #require(URL(string: "https://other-air.example.test"))
        try fixture.store.save("synthetic-data", for: unrelated)

        let model = fixture.model
        await model.begin()
        await model.confirm()
        model.continueToConnect()
        #expect(model.step == .origin)
        #expect(model.issue == .originMismatch)
        #expect(model.guideURL == nil)
        #expect(await fixture.transport.requestCount == 0)
    }

    @Test func legacyCredentialUsesTheSingleConfirmationWithoutRequiringKeyEntry() async throws {
        let fixture = try OnboardingFixture()
        try fixture.store.save("synthetic-legacy")
        let model = fixture.model

        await model.begin()
        model.originText = origin
        await model.confirm()
        #expect(model.step == .connect)
        #expect(model.hasLegacyCredential)
        #expect(await fixture.transport.requestCount == 0)
        await model.submit()

        #expect(model.step == .finish)
        #expect(try fixture.store.load() == nil)
        #expect(try fixture.hasBoundCredential(at: origin))
    }

    @Test func failureToSaveKeyRollsBackNewOriginAndLeavesSetupRetryable() async throws {
        let fixture = try OnboardingFixture()
        let model = fixture.model

        await model.begin()
        model.originText = origin
        await model.confirm()
        model.continueToConnect()
        model.key = "synthetic-data"
        let obstructedBinding = fixture.home.appending(path: "reporting-key.bound")
        try FileManager.default.createDirectory(at: obstructedBinding, withIntermediateDirectories: false)
        await model.submit()

        #expect(model.step == .connect)
        #expect(model.issue == .credentialFileUnavailable)
        #expect(!fixture.hasConfiguration)
        try FileManager.default.removeItem(at: obstructedBinding)
        await model.submit()
        #expect(model.step == .finish)
        #expect(try fixture.hasBoundCredential(at: origin))
    }

    @Test func editingAConfiguredOriginPreservesItUntilANewKeyVerifies() async throws {
        let fixture = try OnboardingFixture()
        let original = URL(string: "https://original-air.example.test")!
        let file = fixture.home.appending(path: AIROriginResolver.configurationPath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["airOrigin": original.absoluteString, "localSetting": "preserve"])
            .write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try fixture.store.save("synthetic-original-key", for: original)
        let model = fixture.model

        await model.begin(editingOrigin: true)
        #expect(model.canEditOrigin)
        #expect(model.originText == original.absoluteString)
        model.originText = origin
        await model.confirm()
        #expect(model.guideURL?.absoluteString == origin + "/developer-guide")
        #expect(try AIROriginResolver.resolve(environment: [:], homeDirectory: fixture.home).origin == original)
        #expect(await fixture.transport.requestCount == 0)

        model.continueToConnect()
        model.key = "synthetic-new-key"
        await model.submit()
        #expect(model.step == .finish)
        #expect(try fixture.hasBoundCredential(at: origin))
        let updated = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String]
        #expect(updated?["airOrigin"] == origin)
        #expect(updated?["localSetting"] == "preserve")
    }

    @Test func malformedCredentialCannotReachTransport() async throws {
        let fixture = try OnboardingFixture()
        let model = fixture.model
        await model.begin()
        model.originText = origin
        await model.confirm()
        model.continueToConnect()
        try #require(model.step == .connect)
        for invalid in ["", " \t ", "one\ntwo", "synthetic-key\r", "synthetic-\u{1}key"] {
            model.key = invalid
            await model.submit()
            #expect(model.issue == .invalidCredential)
            #expect(model.step == .connect)
        }
        #expect(await fixture.transport.requestCount == 0)
        #expect(!fixture.hasConfiguration)
    }
}

@MainActor
private final class SetupPreferencesFixture {
    let name = "enmaas.onboarding.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let preferences: AppPreferences

    init() throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        self.defaults = defaults
        self.preferences = AppPreferences(defaults: defaults)
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: name) }
}

@MainActor
private final class OnboardingFixture {
    let home: URL
    let store: FileCredentialStore
    let transport: SetupTransport
    let model: OnboardingModel

    init(environment: [String: String] = [:], gate: SetupVerificationGate? = nil) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        self.home = home
        store = FileCredentialStore(fileURL: home.appending(path: "reporting-key"))
        transport = SetupTransport(gate: gate)
        let connection = AIRConnection(
            store: store, transport: transport, homeDirectory: home, environment: environment
        )
        model = OnboardingModel(connection: ConnectionModel(engine: UsageEngine(connection: connection)))
    }

    var hasConfiguration: Bool {
        FileManager.default.fileExists(atPath: home.appending(path: AIROriginResolver.configurationPath).path)
    }

    func hasBoundCredential(at origin: String) throws -> Bool {
        let url = try #require(URL(string: origin))
        if case .bound = try store.credentialState(for: url) { return true }
        return false
    }

    deinit { try? FileManager.default.removeItem(at: home) }
}

private struct DeniedOnboardingKeychain: OriginCredentialStoring {
    func credentialState(for origin: URL) throws -> StoredAIRCredential {
        throw CredentialStoreError.keychainAccessDenied
    }
    func save(_ key: String, for origin: URL) throws { throw CredentialStoreError.keychainAccessDenied }
    func remove(for origin: URL) throws { throw CredentialStoreError.keychainAccessDenied }
    func load() throws -> String? { throw CredentialStoreError.keychainAccessDenied }
    func save(_ key: String) throws { throw CredentialStoreError.keychainAccessDenied }
    func remove() throws { throw CredentialStoreError.keychainAccessDenied }
}

private actor SetupTransport: HTTPTransport {
    let gate: SetupVerificationGate?
    private(set) var requestCount = 0

    init(gate: SetupVerificationGate?) { self.gate = gate }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requestCount += 1
        if requestCount == 1 { await gate?.receive() }
        return HTTPResponse(
            statusCode: 200, headers: ["Content-Type": "application/json"],
            body: Data(#"{"username":"synthetic","applied_role":"ic"}"#.utf8)
        )
    }
}

private actor SetupVerificationGate {
    private var started = false
    private var observer: CheckedContinuation<Void, Never>?
    private var sender: CheckedContinuation<Void, Never>?

    func waitForRequest() async {
        if !started { await withCheckedContinuation { observer = $0 } }
    }

    func receive() async {
        started = true
        observer?.resume()
        observer = nil
        await withCheckedContinuation { sender = $0 }
    }

    func release() {
        sender?.resume()
        sender = nil
    }
}
