import AppKit
import Combine
import EnMaaSCore
import Foundation
@preconcurrency import UserNotifications

enum NotificationAuthorization: Equatable {
    case unknown, notDetermined, authorized, denied, systemDisabled

    var needsSystemSettings: Bool { self == .denied || self == .systemDisabled }

    var message: String? {
        switch self {
        case .denied: "Notification permission is denied."
        case .systemDisabled: "Notifications are disabled in System Settings."
        default: nil
        }
    }
}

enum BudgetAvailability: Equatable {
    case unavailable
    case absent
    case configured(BudgetSnapshot)

    init(budget: BudgetSnapshot?, usageIsReady: Bool) {
        guard usageIsReady, let budget else {
            self = .unavailable
            return
        }
        if budget.monthlyBudget <= 0 {
            self = .absent
        } else if budget.mtdTarget <= 0 {
            self = .unavailable
        } else {
            self = .configured(budget)
        }
    }

    var hasTarget: Bool {
        if case .configured = self { return true }
        return false
    }

    var message: String? {
        switch self {
        case .unavailable: "Budget status unavailable"
        case .absent: "No budget configured"
        case .configured: nil
        }
    }
}

struct BudgetObservation: Equatable {
    let accountRevision: Int
    let availability: BudgetAvailability
}

@MainActor
protocol NotificationScheduling {
    func authorizationStatus() async -> NotificationAuthorization
    func requestAuthorization() async throws -> Bool
    func addBudgetThresholdNotification(body: String) async throws
}

@MainActor
private struct UserNotificationScheduler: NotificationScheduling {
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func authorizationStatus() async -> NotificationAuthorization {
        guard let center else { return .systemDisabled }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized, .provisional, .ephemeral:
            return settings.alertSetting == .enabled || settings.notificationCenterSetting == .enabled
                ? .authorized : .systemDisabled
        @unknown default: return .systemDisabled
        }
    }

    func requestAuthorization() async throws -> Bool {
        guard let center else { return false }
        return try await center.requestAuthorization(options: [.alert, .sound])
    }

    func addBudgetThresholdNotification(body: String) async throws {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = "EnMaasBar"
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "enmaas-budget-threshold-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try await center.add(request)
    }
}

@MainActor
public final class ThresholdNotifier: ObservableObject {
    public static let defaultThresholdPercent = 80

    @Published public private(set) var thresholdPercent: Int?
    @Published public private(set) var notificationError: String?
    @Published private(set) var authorization: NotificationAuthorization = .unknown
    @Published private(set) var isRequestingPermission = false
    @Published private(set) var budgetAvailability: BudgetAvailability = .unavailable

    private var preferences: AppPreferences
    private let scheduler: any NotificationScheduling
    private var budgetSubscription: AnyCancellable?
    private var activationSubscription: AnyCancellable?
    private var permissionPrompt: Task<Bool, Error>?
    private var evaluation: Task<Void, Never>?
    private var permissionRevision = 0
    private var evaluationRevision = 0
    private var accountRevision: Int?
    // Crossings are process-local. An already-above-threshold budget may alert on
    // its first current sample after relaunch. Persistence across launches is deferred.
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

    func observe(_ controller: UsageController) {
        budgetSubscription = controller.$budgetObservation.removeDuplicates().sink { [weak self] observation in
            self?.updateBudget(observation)
        }
        activationSubscription = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.thresholdPercent != nil else { return }
                    await self.refreshAuthorization()
                }
            }
    }

    func setEnabled(_ enabled: Bool) async {
        if !enabled {
            permissionRevision += 1
            evaluation?.cancel()
            isRequestingPermission = false
            thresholdPercent = nil
            preferences.thresholdPercent = nil
            notificationError = nil
            crossing = false
            observedMonth = nil
            return
        }

        guard thresholdPercent == nil, !isRequestingPermission else { return }
        permissionRevision += 1
        let revision = permissionRevision
        notificationError = nil
        isRequestingPermission = true
        defer {
            if permissionRevision == revision { isRequestingPermission = false }
        }

        do {
            var permission = await scheduler.authorizationStatus()
            guard permissionRevision == revision else { return }
            if permission == .notDetermined {
                let allowed = try await requestPermission()
                guard permissionRevision == revision else { return }
                permission = allowed ? await scheduler.authorizationStatus() : .denied
            }
            guard permissionRevision == revision else { return }
            authorization = permission
            guard permission == .authorized else { return }
            thresholdPercent = Self.defaultThresholdPercent
            preferences.thresholdPercent = thresholdPercent
            isRequestingPermission = false
            await evaluateLatest()
        } catch {
            guard permissionRevision == revision else { return }
            notificationError = "Could not enable budget notifications."
        }
    }

    func setThresholdPercent(_ percent: Int) {
        guard thresholdPercent != nil else { return }
        let clampedPercent = min(max(percent, 1), 100)
        guard clampedPercent != thresholdPercent else { return }
        thresholdPercent = clampedPercent
        preferences.thresholdPercent = clampedPercent
        rearmIfNeeded()
        scheduleEvaluation()
    }

    func refreshAuthorization() async {
        await evaluateLatest(checkWhenDisabled: true)
    }

    @discardableResult
    func updateBudget(_ observation: BudgetObservation) -> Task<Void, Never> {
        if accountRevision != observation.accountRevision {
            accountRevision = observation.accountRevision
            crossing = false
            observedMonth = nil
        }
        budgetAvailability = observation.availability
        rearmIfNeeded()
        return scheduleEvaluation()
    }

    private func rearmIfNeeded() {
        guard case .configured(let budget) = budgetAvailability, let threshold = thresholdPercent else { return }
        if observedMonth != budget.month || !meetsThreshold(budget, at: threshold) {
            crossing = false
        }
    }

    func evaluate(
        budget: BudgetSnapshot?,
        threshold: Int?,
        crossing: inout Bool
    ) -> Bool {
        guard let threshold, threshold > 0, let budget, budget.mtdTarget > 0 else { return false }
        // AIR's budget month is a UTC reporting period.
        if observedMonth != budget.month {
            observedMonth = budget.month
            crossing = false
        }
        let above = meetsThreshold(budget, at: threshold)
        let crossed = above && !crossing
        crossing = above
        return crossed
    }

    private func meetsThreshold(_ budget: BudgetSnapshot, at percent: Int) -> Bool {
        budget.mtdSpendUSD >= budget.mtdTarget * (Decimal(percent) / 100)
    }

    static func notificationBody(for threshold: Int) -> String {
        "EnMaaS estimated spend has crossed \(threshold)% of your monthly budget."
    }

    @discardableResult
    private func scheduleEvaluation() -> Task<Void, Never> {
        evaluation?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.evaluateLatest()
        }
        evaluation = task
        return task
    }

    private func requestPermission() async throws -> Bool {
        if let permissionPrompt { return try await permissionPrompt.value }
        let task = Task { [scheduler] in try await scheduler.requestAuthorization() }
        permissionPrompt = task
        defer { permissionPrompt = nil }
        return try await task.value
    }

    private func evaluateLatest(checkWhenDisabled: Bool = false) async {
        guard !Task.isCancelled, !isRequestingPermission, checkWhenDisabled || thresholdPercent != nil else { return }
        evaluationRevision += 1
        let run = evaluationRevision
        let revision = permissionRevision
        let permission = await scheduler.authorizationStatus()
        guard run == evaluationRevision, revision == permissionRevision, !Task.isCancelled else { return }
        authorization = permission
        guard permission == .authorized, case .configured(let budget) = budgetAvailability,
              let threshold = thresholdPercent else { return }

        var currentCrossing = crossing
        let shouldNotify = evaluate(budget: budget, threshold: threshold, crossing: &currentCrossing)
        crossing = currentCrossing
        guard shouldNotify else { return }
        do {
            try await scheduler.addBudgetThresholdNotification(body: Self.notificationBody(for: threshold))
            if run == evaluationRevision, revision == permissionRevision {
                notificationError = nil
            }
        } catch {
            if run == evaluationRevision, revision == permissionRevision {
                notificationError = "Could not show the budget notification."
            }
        }
    }
}
