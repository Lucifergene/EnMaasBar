import EnMaaSCore
import Foundation
import UserNotifications

@MainActor
protocol NotificationScheduling {
    func requestAuthorization() async throws -> Bool
    func addBudgetThresholdNotification(body: String) async throws
}

@MainActor
private struct UserNotificationScheduler: NotificationScheduling, @unchecked Sendable {
    private let configuredCenter: UNUserNotificationCenter?

    init(center: UNUserNotificationCenter? = nil) {
        self.configuredCenter = center
    }

    private var center: UNUserNotificationCenter {
        configuredCenter ?? .current()
    }

    func requestAuthorization() async throws -> Bool {
        try await self.center.requestAuthorization(options: [.alert, .sound])
    }

    func addBudgetThresholdNotification(body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = "EnMaaS"
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "enmaas-budget-threshold-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try await self.center.add(request)
    }
}

@MainActor
public final class ThresholdNotifier: ObservableObject {
    public static let defaultThresholdPercent = 80

    @Published public private(set) var thresholdPercent: Int?
    @Published public private(set) var notificationError: String?

    private var preferences: AppPreferences
    private let scheduler: any NotificationScheduling
    private var crossing = false
    private var observedMonth: String?

    init(
        preferences: AppPreferences = AppPreferences(),
        scheduler: any NotificationScheduling = UserNotificationScheduler()
    ) {
        self.preferences = preferences
        self.scheduler = scheduler
        self.thresholdPercent = preferences.thresholdPercent
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            if thresholdPercent == nil {
                thresholdPercent = Self.defaultThresholdPercent
                preferences.thresholdPercent = thresholdPercent
            }
            await requestAuthorizationIfNeeded()
        } else {
            thresholdPercent = nil
            preferences.thresholdPercent = nil
            notificationError = nil
            crossing = false
            observedMonth = nil
        }
    }

    func setThresholdPercent(_ percent: Int) {
        let clampedPercent = min(max(percent, 1), 100)
        thresholdPercent = clampedPercent
        preferences.thresholdPercent = clampedPercent
    }

    func evaluate(
        budget: BudgetSnapshot?,
        threshold: Int?,
        crossing: inout Bool
    ) -> Bool {
        if let budget {
            if observedMonth != budget.month {
                observedMonth = budget.month
                crossing = false
            }
        } else {
            observedMonth = nil
            crossing = false
        }

        guard let threshold, threshold > 0, let budget, budget.mtdTarget > 0 else {
            crossing = false
            return false
        }

        let percentage = budget.mtdSpendUSD / budget.mtdTarget * 100
        if percentage >= Decimal(threshold) {
            if crossing {
                return false
            }
            crossing = true
            return true
        }

        crossing = false
        return false
    }

    func evaluateAndNotify(budget: BudgetSnapshot?) async {
        var crossing = self.crossing
        let shouldNotify = evaluate(
            budget: budget,
            threshold: thresholdPercent,
            crossing: &crossing
        )
        self.crossing = crossing

        guard shouldNotify, let threshold = thresholdPercent else { return }
        do {
            try await scheduler.addBudgetThresholdNotification(
                body: Self.notificationBody(for: threshold)
            )
            notificationError = nil
        } catch {
            notificationError = "Could not show the budget notification."
        }
    }

    static func notificationBody(for threshold: Int) -> String {
        "EnMaaS spend has crossed \(threshold)% of your monthly budget."
    }

    private func requestAuthorizationIfNeeded() async {
        guard thresholdPercent != nil else { return }
        do {
            if try await scheduler.requestAuthorization() {
                notificationError = nil
            } else {
                notificationError = "Budget notifications are disabled in System Settings."
            }
        } catch {
            notificationError = "Could not enable budget notifications."
        }
    }
}
