import Combine
import EnMaaSCore
import Foundation

@MainActor
final class ConnectionModel: ObservableObject {
    enum Operation: Equatable {
        case assessing, testing, connecting, migrating, removing

        var canCancel: Bool {
            switch self {
            case .testing, .connecting, .migrating: true
            case .assessing, .removing: false
            }
        }
    }

    enum Result: Equatable {
        case verified
        case saved
        case savedAccessNeeded(AIRConnectionIssue)
        case removed
        case cancelled
        case failed(AIRConnectionIssue)

        var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }

        var message: String? {
            switch self {
            case .verified: "AIR connection verified."
            case .saved: "Reporting key saved."
            case .savedAccessNeeded(let issue): ConnectionModel.savedAccessMessage(issue)
            case .removed: "Local reporting key removed."
            case .cancelled: nil
            case .failed(let issue): issue.message
            }
        }
    }

    @Published private(set) var status: AIRConnectionStatus = .unassessed
    @Published private(set) var operation: Operation?
    @Published private(set) var result: Result?
    @Published private(set) var lastCheckAt: Date?

    private let engine: UsageEngine
    private var action: Task<Result, Never>?

    init(engine: UsageEngine) {
        self.engine = engine
    }

    func applyEngineStatus(_ status: AIRConnectionStatus) {
        guard self.status != status else { return }
        self.status = status
        if !status.allowsRefresh, result == .verified || result == .saved {
            result = nil
        }
    }

    @discardableResult
    func assessLaunch() async -> AIRConnectionStatus {
        guard operation == nil else { return status }
        operation = .assessing
        defer { operation = nil }
        applyEngineStatus(await engine.assessConnection())
        return status
    }

    func candidate() async throws -> AIROriginConfiguration? {
        do {
            return try await engine.connectionCandidate()
        } catch {
            result = .failed(AIRConnectionIssue(error))
            throw error
        }
    }

    func setupCandidate() async throws -> AIROriginConfiguration? {
        try await engine.setupCandidate()
    }

    func confirmSetupOrigin(
        _ origin: String, isNew: Bool, replacingOrigin: URL? = nil
    ) async throws -> (confirmation: ConfirmedAIROrigin, hasLegacyCredential: Bool) {
        try await engine.confirmSetupOrigin(origin, isNew: isNew, replacingOrigin: replacingOrigin)
    }

    @discardableResult
    func connect(_ key: String, confirmation: ConfirmedAIROrigin) async -> Result {
        await perform(.connecting, success: .saved) { [engine] in
            try await engine.commitCredentialReplacement(key, confirmedOrigin: confirmation)
        }
    }

    @discardableResult
    func migrateLegacy(confirmation: ConfirmedAIROrigin) async -> Result {
        await perform(.migrating, success: .saved) { [engine] in
            try await engine.migrateLegacyCredential(at: confirmation)
        }
    }

    @discardableResult
    func test() async -> Result {
        await perform(.testing, success: .verified) { [engine] in
            try await engine.testConnection()
        }
    }

    @discardableResult
    func connect(_ key: String, confirmedOrigin: URL? = nil) async -> Result {
        await perform(.connecting, success: .saved) { [engine] in
            let confirmed: ConfirmedAIROrigin?
            if let confirmedOrigin {
                confirmed = try await engine.confirmConnectionOrigin(confirmedOrigin)
            } else {
                confirmed = nil
            }
            try await engine.commitCredentialReplacement(key, confirmedOrigin: confirmed)
        }
    }

    @discardableResult
    func migrateLegacy(confirmedOrigin: URL) async -> Result {
        await perform(.migrating, success: .saved) { [engine] in
            guard let confirmed = try await engine.confirmConnectionOrigin(confirmedOrigin) else {
                throw AIRConnectionIssue.confirmationRequired
            }
            try await engine.migrateLegacyCredential(at: confirmed)
        }
    }

    @discardableResult
    func remove() async -> Result {
        await perform(.removing, success: .removed) { [engine] in
            try await engine.removeCredential()
        }
    }

    func cancel() {
        if operation?.canCancel == true { action?.cancel() }
    }

    var setupActionTitle: String {
        if result == .removed || status.issue?.isAuthorizationDenial == true {
            return "Connect to AIR"
        }
        return OnboardingWindow.title
    }

    var statusMessage: String? {
        switch status {
        case .unassessed, .ready: nil
        case .unavailable(let issue): issue.message
        case .legacyCredential: "Confirm the AIR origin to verify your existing key."
        case .savedAccessNeeded(let issue): Self.savedAccessMessage(issue)
        }
    }

    private nonisolated static func savedAccessMessage(_ issue: AIRConnectionIssue) -> String {
        switch issue {
        case .keychainAccessDenied, .keychainUnavailable: "Saved, Keychain access needed."
        case .legacyRetirementFailed: issue.message
        default: "Saved, credential access needed."
        }
    }

    private func perform(
        _ operation: Operation,
        success: Result,
        work: @escaping @Sendable () async throws -> Void
    ) async -> Result {
        guard self.operation == nil else { return .failed(.busy) }
        self.operation = operation
        result = nil

        let task = Task { [engine] in
            do {
                try await work()
                if case .savedAccessNeeded(let issue) = await engine.connectionStatus {
                    return Result.savedAccessNeeded(issue)
                }
                return success
            } catch {
                if Task.isCancelled || error is CancellationError { return .cancelled }
                if operation == .testing,
                   case .savedAccessNeeded(let issue) = await engine.connectionStatus {
                    return .savedAccessNeeded(issue)
                }
                return .failed(AIRConnectionIssue(error))
            }
        }
        action = task
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        applyEngineStatus(await engine.connectionStatus)
        result = outcome
        if outcome != .cancelled, operation == .testing || operation == .connecting || operation == .migrating {
            lastCheckAt = Date()
        }
        action = nil
        self.operation = nil
        if outcome == .saved {
            Task { [engine] in await engine.refresh() }
        }
        return outcome
    }
}
