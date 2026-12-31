import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

private func makeBudget(
    month: String = "2026-12",
    spend: String,
    target: String
) -> BudgetSnapshot {
    BudgetSnapshot(
        month: month,
        monthlyBudget: Decimal(string: target)!,
        dailyBudget: Decimal(string: target)! / 31,
        mtdSpendUSD: Decimal(string: spend)!,
        mtdTarget: Decimal(string: target)!
    )
}

private func makeFreshDefaults() -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "com.akundu.enmaas-menubar.tests.threshold.\(UUID().uuidString)"
    return (UserDefaults(suiteName: suiteName)!, suiteName)
}

@MainActor
private final class RecordingNotificationScheduler: NotificationScheduling {
    private(set) var authorizationRequestCount = 0
    private(set) var notificationBodies: [String] = []
    var authorization: NotificationAuthorization = .notDetermined

    func authorizationStatus() async -> NotificationAuthorization { authorization }

    func requestAuthorization() async throws -> Bool {
        authorizationRequestCount += 1
        authorization = .authorized
        return true
    }

    func addBudgetThresholdNotification(body: String) async throws {
        notificationBodies.append(body)
    }
}

@MainActor
private final class RecordingLaunchAtLoginService: LaunchAtLoginService {
    private(set) var isEnabled = false
    private(set) var registerCallCount = 0
    private(set) var unregisterCallCount = 0
    var status: LaunchAtLoginStatus { isEnabled ? .enabled : .notRegistered }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            registerCallCount += 1
        } else {
            unregisterCallCount += 1
        }
        isEnabled = enabled
    }
}

@MainActor
struct ThresholdNotifierTests {
    @Test func testThresholdFiresOncePerCrossing() {
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(preferences: AppPreferences(defaults: defaults))
        var crossing = false

        #expect(notifier.evaluate(
            budget: makeBudget(spend: "80", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(crossing)

        #expect(!notifier.evaluate(
            budget: makeBudget(spend: "81", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(crossing)

        #expect(!notifier.evaluate(
            budget: makeBudget(spend: "79", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(!crossing)

        #expect(notifier.evaluate(
            budget: makeBudget(spend: "80", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(crossing)
    }

    @Test func testMonthRolloverResetsCrossing() {
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(preferences: AppPreferences(defaults: defaults))
        var crossing = false

        #expect(notifier.evaluate(
            budget: makeBudget(month: "2026-12", spend: "90", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(!notifier.evaluate(
            budget: makeBudget(month: "2026-12", spend: "91", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(notifier.evaluate(
            budget: makeBudget(month: "2027-01", spend: "81", target: "100"),
            threshold: 80,
            crossing: &crossing
        ))
    }

    @Test func testNoThresholdNeverFiresAndPreferenceDefaultsOff() throws {
        let suiteName = "com.akundu.enmaas-menubar.tests.threshold-default.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var preferences = AppPreferences(defaults: defaults)
        #expect(preferences.thresholdPercent == nil)

        preferences.thresholdPercent = 80
        #expect(AppPreferences(defaults: defaults).thresholdPercent == 80)

        preferences.thresholdPercent = nil
        #expect(AppPreferences(defaults: defaults).thresholdPercent == nil)

        let (thresholdDefaults, thresholdSuiteName) = makeFreshDefaults()
        defer { thresholdDefaults.removePersistentDomain(forName: thresholdSuiteName) }
        let notifier = ThresholdNotifier(preferences: AppPreferences(defaults: thresholdDefaults))
        var crossing = false
        #expect(!notifier.evaluate(
            budget: makeBudget(spend: "100", target: "100"),
            threshold: nil,
            crossing: &crossing
        ))
        #expect(!crossing)
    }

    @Test func testZeroTargetNeverFires() {
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(preferences: AppPreferences(defaults: defaults))
        var crossing = false

        #expect(!notifier.evaluate(
            budget: makeBudget(spend: "80", target: "0"),
            threshold: 80,
            crossing: &crossing
        ))
        #expect(!crossing)

        #expect(!notifier.evaluate(
            budget: nil,
            threshold: 80,
            crossing: &crossing
        ))
        #expect(!crossing)
    }

    @Test func testNotificationsFireOnceAndUseExactCopy() async throws {
        let scheduler = RecordingNotificationScheduler()
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(
            preferences: AppPreferences(defaults: defaults),
            scheduler: scheduler
        )
        let budget = makeBudget(spend: "80", target: "100")

        await notifier.setEnabled(true)
        #expect(notifier.thresholdPercent == ThresholdNotifier.defaultThresholdPercent)
        #expect(scheduler.authorizationRequestCount == 1)

        await notifier.updateBudget(BudgetObservation(accountRevision: 0, availability: .configured(budget))).value
        await notifier.updateBudget(BudgetObservation(accountRevision: 0, availability: .configured(budget))).value
        await notifier.updateBudget(BudgetObservation(
            accountRevision: 0, availability: .configured(makeBudget(spend: "79", target: "100"))
        )).value
        await notifier.updateBudget(BudgetObservation(accountRevision: 0, availability: .configured(budget))).value

        #expect(scheduler.notificationBodies == [
            "EnMaaS estimated spend has crossed 80% of your monthly budget.",
            "EnMaaS estimated spend has crossed 80% of your monthly budget.",
        ])
    }

    @Test func testLaunchAtLoginStillWired() throws {
        let service = RecordingLaunchAtLoginService()
        let formModel = SettingsFormModel(launchAtLoginService: service)

        formModel.launchAtLogin = true
        #expect(service.isEnabled)
        #expect(service.registerCallCount == 1)

        formModel.launchAtLogin = false
        #expect(!service.isEnabled)
        #expect(service.unregisterCallCount == 1)
        #expect(formModel.settingsError == nil)
    }

    @Test func testDevKeyFlagStillHandled() throws {
        #expect(try DevKeyArgument.parse(["EnMaaSMenuBar", "--dev-key", "/tmp/reporting-key"])
            == URL(fileURLWithPath: "/tmp/reporting-key"))
        #expect(try DevKeyArgument.parse(["EnMaaSMenuBar"]) == nil)
        #expect(throws: DevKeyArgumentError.missingPath.self) {
            _ = try DevKeyArgument.parse(["EnMaaSMenuBar", "--dev-key"])
        }
    }

    @Test func testSettingsMetricPickerIncludesCanonicalCasesWithHumanLabels() {
        #expect(SettingsMetricOption.all.map(\.metric) == [.compactTokens, .enmaasMTDSpend, .allPlatformMTDSpend])
        #expect(SettingsMetricOption.all.map(\.title) == [
            "Compact total tokens",
            "EnMaaS month-to-date spend",
            "All-platform month-to-date spend",
        ])
        #expect(!SettingsMetricOption.all.contains { $0.title.contains(MenuMetric.enmaasMTDSpend.rawValue) })
    }

    @Test func testSettingsLabelStyleControlIncludesAllCasesWithHumanLabels() {
        #expect(SettingsLabelStyleOption.all.map(\.style) == MenuBarLabelStyle.allCases)
        #expect(SettingsLabelStyleOption.all.map(\.title) == [
            "Compact text",
            "Icon only",
        ])
    }

    @Test func testThresholdControlsDisableWithoutConfiguredBudget() {
        let configured = SettingsThresholdState(
            budgetAvailability: .configured(makeBudget(spend: "0", target: "100")), hasSavedOptIn: false
        )
        let unconfigured = SettingsThresholdState(budgetAvailability: .absent, hasSavedOptIn: false)

        #expect(configured.isEnabled)
        #expect(configured.disabledReason == nil)
        #expect(!unconfigured.isEnabled)
        #expect(unconfigured.disabledReason == "No budget configured")
    }

    @Test func testPermissionIsNotRequestedWhileThresholdIsOff() async throws {
        let scheduler = RecordingNotificationScheduler()
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(
            preferences: AppPreferences(defaults: defaults),
            scheduler: scheduler
        )

        await notifier.updateBudget(BudgetObservation(
            accountRevision: 0, availability: .configured(makeBudget(spend: "100", target: "100"))
        )).value

        #expect(scheduler.authorizationRequestCount == 0)
        #expect(scheduler.notificationBodies.isEmpty)
    }
}

@MainActor
private final class DeferredNotificationScheduler: NotificationScheduling {
    private(set) var bodies: [String] = []
    private(set) var requestCount = 0
    private var prompt: CheckedContinuation<Bool, Never>?
    private var promptStarted: CheckedContinuation<Void, Never>?
    private var authorization: NotificationAuthorization = .notDetermined

    func authorizationStatus() async -> NotificationAuthorization { authorization }

    func requestAuthorization() async throws -> Bool {
        requestCount += 1
        promptStarted?.resume()
        promptStarted = nil
        return await withCheckedContinuation { prompt = $0 }
    }

    func waitForPrompt() async {
        if requestCount == 0 { await withCheckedContinuation { promptStarted = $0 } }
    }

    func respond(allowed: Bool) {
        authorization = allowed ? .authorized : .denied
        prompt?.resume(returning: allowed)
        prompt = nil
    }

    func addBudgetThresholdNotification(body: String) async throws {
        bodies.append(body)
    }
}

extension ThresholdNotifierTests {
    @Test func pendingPromptDoesNotPersistOrDeliverAndDenialLeavesOptInOff() async throws {
        let scheduler = DeferredNotificationScheduler()
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = AppPreferences(defaults: defaults)
        let notifier = ThresholdNotifier(preferences: preferences, scheduler: scheduler)

        async let enable: Void = notifier.setEnabled(true)
        await scheduler.waitForPrompt()
        #expect(preferences.thresholdPercent == nil)
        await notifier.updateBudget(BudgetObservation(
            accountRevision: 0, availability: .configured(makeBudget(spend: "90", target: "100"))
        )).value
        #expect(scheduler.bodies.isEmpty)
        scheduler.respond(allowed: false)
        await enable
        #expect(preferences.thresholdPercent == nil)
        #expect(notifier.thresholdPercent == nil)
    }

    @Test func disablingWhilePromptIsPendingIgnoresItsLateDenial() async throws {
        let scheduler = DeferredNotificationScheduler()
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = AppPreferences(defaults: defaults)
        let notifier = ThresholdNotifier(preferences: preferences, scheduler: scheduler)
        async let enable: Void = notifier.setEnabled(true)
        await scheduler.waitForPrompt()
        await notifier.setEnabled(false)
        scheduler.respond(allowed: false)
        await enable

        #expect(preferences.thresholdPercent == nil)
        #expect(notifier.notificationError == nil)
        #expect(scheduler.requestCount == 1)
    }

    @Test func savedOptInDoesNotDeliverWhileSystemDisabledAndReauthorizationDoesNotPrompt() async {
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var preferences = AppPreferences(defaults: defaults)
        preferences.thresholdPercent = 80
        let scheduler = RecordingNotificationScheduler()
        scheduler.authorization = .systemDisabled
        let notifier = ThresholdNotifier(preferences: preferences, scheduler: scheduler)
        let budget = makeBudget(spend: "90", target: "100")
        let observation = BudgetObservation(accountRevision: 1, availability: .configured(budget))

        await notifier.updateBudget(observation).value
        #expect(notifier.authorization == .systemDisabled)
        #expect(scheduler.notificationBodies.isEmpty)
        #expect(preferences.thresholdPercent == 80)

        scheduler.authorization = .authorized
        await notifier.refreshAuthorization()
        await notifier.updateBudget(BudgetObservation(accountRevision: 1, availability: .unavailable)).value
        await notifier.updateBudget(observation).value
        #expect(scheduler.authorizationRequestCount == 0)
        #expect(scheduler.notificationBodies.count == 1)

        let rollOver = makeBudget(month: "2027-01", spend: "89", target: "100")
        await notifier.updateBudget(.init(accountRevision: 1, availability: .configured(rollOver))).value
        #expect(scheduler.notificationBodies.count == 2)
        await notifier.updateBudget(.init(accountRevision: 2, availability: .configured(rollOver))).value
        #expect(scheduler.notificationBodies.count == 3)
    }

    @Test func unavailableBudgetDiffersFromConfirmedAbsentBudgetAndSavedOptInCanBeDisabled() {
        let unavailable = SettingsThresholdState(
            budgetAvailability: BudgetAvailability(budget: nil, usageIsReady: false), hasSavedOptIn: false
        )
        let absentBudget = BudgetAvailability(budget: makeBudget(spend: "0", target: "0"), usageIsReady: true)
        let absent = SettingsThresholdState(budgetAvailability: absentBudget, hasSavedOptIn: false)
        let noTargetButEnabled = SettingsThresholdState(budgetAvailability: absentBudget, hasSavedOptIn: true)
        #expect(unavailable.budgetAvailability == .unavailable)
        #expect(absent.budgetAvailability == .absent)
        #expect(!absent.isEnabled)
        #expect(noTargetButEnabled.isEnabled)
    }

    @Test func loginReconciliationShowsSystemApprovalWithoutRegisteringAgain() {
        let service = ApprovalLaunchService()
        let model = SettingsFormModel(launchAtLoginService: service)
        model.launchAtLogin = true
        #expect(model.launchStatus == .requiresApproval)
        #expect(model.launchAtLogin)
        #expect(service.registerCalls == 1)

        service.status = .enabled
        model.syncLaunchAtLogin()
        #expect(model.launchStatus == .enabled)
        #expect(service.registerCalls == 1)
    }

    @Test func diagnosticsPreserveBuildVersionAndTypedStateWithoutCopyingHostOrPaths() throws {
        let origin = try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": "https://private-origin.example.test:9443"])
        let build = SettingsBuildInfo(info: [
            "CFBundleShortVersionString": "1.2.3",
            "EnMaaSBuildVersion": "1.2.3-rc.1",
            "EnMaaSSourceRevision": "0123456789abcdef0123456789abcdef01234567",
            "EnMaaSToolchain": "/private/user/secret/path",
            "Account": "private-account",
        ])
        let diagnostics = SettingsDiagnostics(
            build: build, os: OperatingSystemVersion(majorVersion: 14, minorVersion: 1, patchVersion: 0),
            connection: .ready(origin), origin: origin,
            lastCheck: Date(timeIntervalSince1970: 1_700_000_000), lastRefresh: nil
        ).text
        #expect(diagnostics.contains("1.2.3-rc.1"))
        #expect(diagnostics.contains("0123456789abcdef0123456789abcdef01234567"))
        #expect(diagnostics.contains("14.1.0"))
        #expect(diagnostics.contains("environment"))
        #expect(diagnostics.contains("ready"))
        #expect(!diagnostics.contains("private-origin"))
        #expect(!diagnostics.contains("9443"))
        #expect(!diagnostics.contains("private-account"))
        #expect(!diagnostics.contains("/private/user"))
    }
}

@MainActor
private final class ApprovalLaunchService: LaunchAtLoginService {
    var status: LaunchAtLoginStatus = .notRegistered
    var isEnabled: Bool { status == .enabled }
    private(set) var registerCalls = 0

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            registerCalls += 1
            status = .requiresApproval
        } else {
            status = .notRegistered
        }
    }
}
