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

    func requestAuthorization() async throws -> Bool {
        authorizationRequestCount += 1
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

        await notifier.evaluateAndNotify(budget: budget)
        await notifier.evaluateAndNotify(budget: budget)
        await notifier.evaluateAndNotify(budget: makeBudget(spend: "79", target: "100"))
        await notifier.evaluateAndNotify(budget: budget)

        #expect(scheduler.notificationBodies == [
            "EnMaaS spend has crossed 80% of your monthly budget.",
            "EnMaaS spend has crossed 80% of your monthly budget.",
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

    @Test func testSettingsMetricPickerIncludesAllCasesWithHumanLabels() {
        #expect(SettingsMetricOption.all.map(\.metric) == MenuMetric.allCases)
        #expect(SettingsMetricOption.all.map(\.title) == [
            "Estimated spend (legacy)",
            "This month spend (legacy)",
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
        let configured = SettingsThresholdState(hasBudgetConfigured: true)
        let unconfigured = SettingsThresholdState(hasBudgetConfigured: false)

        #expect(configured.isEnabled)
        #expect(configured.disabledReason == nil)
        #expect(!unconfigured.isEnabled)
        #expect(unconfigured.disabledReason == "no budget configured")
    }

    @Test func testPermissionIsNotRequestedWhileThresholdIsOff() async throws {
        let scheduler = RecordingNotificationScheduler()
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifier = ThresholdNotifier(
            preferences: AppPreferences(defaults: defaults),
            scheduler: scheduler
        )

        await notifier.evaluateAndNotify(budget: makeBudget(spend: "100", target: "100"))

        #expect(scheduler.authorizationRequestCount == 0)
        #expect(scheduler.notificationBodies.isEmpty)
    }
}
