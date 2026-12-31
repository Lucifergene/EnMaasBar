import Foundation

public enum AIRConnectionPreflight: Equatable, Sendable {
    case missingConfiguration
    case invalidConfiguration(AIROriginResolverError)
    case missingCredential(AIROriginConfiguration)
    case legacyCredential(AIROriginConfiguration)
    case mismatchedOrigin(AIROriginConfiguration)
    case bound(AIROriginConfiguration)
}

public enum AIRConnectionError: Error, Equatable, Sendable {
    case missingConfiguration
    case originConfirmationRequired
    case mismatchedOrigin
    case legacyConfirmationRequired
    case missingLegacyCredential
    case legacyRetirementFailed
}

public struct ConfirmedAIROrigin: Equatable, Sendable {
    public let configuration: AIROriginConfiguration
    fileprivate let savesConfiguration: Bool
    fileprivate let replacesOrigin: URL?

    package var developerGuideURL: URL {
        configuration.origin.appending(path: "developer-guide")
    }

    fileprivate init(
        configuration: AIROriginConfiguration, savesConfiguration: Bool = false, replacesOrigin: URL? = nil
    ) {
        self.configuration = configuration
        self.savesConfiguration = savesConfiguration
        self.replacesOrigin = replacesOrigin
    }
}

public struct VerifiedAIRCredential: Sendable {
    public let identity: AIRIdentity
    public let origin: ConfirmedAIROrigin
    fileprivate let key: String
}

public struct AIRConnection: Sendable {
    private static let mutations = NSLock()
    private let store: any OriginCredentialStoring
    private let transport: any HTTPTransport
    private let resolveOrigin: @Sendable () throws -> AIROriginConfiguration
    private let configurationFile: URL?

    public init(
        store: any OriginCredentialStoring,
        transport: any HTTPTransport = URLSessionTransport(),
        homeDirectory: URL? = nil,
        environment: [String: String]? = nil,
        resolveOrigin: (@Sendable () throws -> AIROriginConfiguration)? = nil
    ) {
        self.store = store
        self.transport = transport
        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        self.configurationFile = resolveOrigin == nil ? home.appending(path: AIROriginResolver.configurationPath) : nil
        self.resolveOrigin = resolveOrigin ?? {
            try AIROriginResolver.resolve(
                environment: environment ?? ProcessInfo.processInfo.environment, homeDirectory: home
            )
        }
    }

    public func configuration() throws -> AIROriginConfiguration {
        let candidate = try resolveOrigin()
        guard !candidate.isPlaceholder else { throw AIRConnectionError.missingConfiguration }
        return candidate
    }

    public func preflight() throws -> AIRConnectionPreflight {
        let candidate: AIROriginConfiguration
        do {
            candidate = try configuration()
        } catch AIRConnectionError.missingConfiguration {
            return .missingConfiguration
        } catch let error as AIROriginResolverError {
            return .invalidConfiguration(error)
        }
        switch try store.credentialState(for: candidate.origin) {
        case .missing: return .missingCredential(candidate)
        case .legacy: return .legacyCredential(candidate)
        case .mismatchedOrigin: return .mismatchedOrigin(candidate)
        case .bound: return .bound(candidate)
        }
    }

    public func confirmOrigin(_ approvedOrigin: URL) throws -> ConfirmedAIROrigin {
        let candidate = try configuration()
        guard AIROriginResolver.explicitConfiguration(approvedOrigin)?.origin == candidate.origin else {
            throw AIRConnectionError.originConfirmationRequired
        }
        return ConfirmedAIROrigin(configuration: candidate)
    }

    package func setupCandidate() throws -> AIROriginConfiguration? {
        let candidate = try resolveOrigin()
        guard candidate.isPlaceholder else { return candidate }
        if candidate.source == .environment { throw AIROriginResolverError.invalidOverride }
        return nil
    }

    package func confirmSetupOrigin(
        _ origin: String, isNew: Bool, replacingOrigin: URL? = nil
    ) throws -> (confirmation: ConfirmedAIROrigin, hasLegacyCredential: Bool) {
        guard let url = AIROriginResolver.canonicalOrigin(origin),
              url != AIROriginConfiguration.placeholderOrigin
        else { throw AIROriginResolverError.invalidConfiguration }

        let confirmation: ConfirmedAIROrigin
        if let replacingOrigin, replacingOrigin == url {
            confirmation = try confirmOrigin(url)
        } else if isNew || replacingOrigin != nil {
            guard configurationFile != nil, let candidate = AIROriginResolver.explicitConfiguration(url)
            else { throw AIRConnectionIssue.configurationWriteFailed }
            confirmation = ConfirmedAIROrigin(
                configuration: candidate, savesConfiguration: true, replacesOrigin: replacingOrigin
            )
            try requireCurrent(confirmation)
        } else {
            confirmation = try confirmOrigin(url)
        }

        let stored = try store.credentialState(for: confirmation.configuration.origin)
        if case .mismatchedOrigin = stored, confirmation.configuration.source == .environment {
            throw AIRConnectionError.mismatchedOrigin
        }
        if confirmation.replacesOrigin == nil, case .legacy = stored { return (confirmation, true) }
        return (confirmation, false)
    }

    public func verify(key: String, at origin: ConfirmedAIROrigin) async throws -> VerifiedAIRCredential {
        try requireCurrent(origin)
        let key = try ReportingCredential.validate(key)
        let client = AIRClient(transport: transport, originConfiguration: origin.configuration) {
            try requireCurrent(origin)
        }
        let identity = try await client.identity(key: key)
        try Task.checkCancellation()
        try requireCurrent(origin)
        return VerifiedAIRCredential(identity: identity, origin: origin, key: key)
    }

    public func save(_ credential: VerifiedAIRCredential) throws {
        try Self.mutations.withLock {
            try commit(credential)
        }
    }

    public func migrateLegacy(at origin: ConfirmedAIROrigin) async throws -> AIRIdentity {
        let candidate = origin.configuration
        try requireCurrent(origin)
        guard case .legacy = try store.credentialState(for: candidate.origin),
              let key = try store.load()
        else { throw AIRConnectionError.missingLegacyCredential }
        let verified = try await verify(key: key, at: origin)
        try Self.mutations.withLock {
            // Another mutation may have finished while the identity request was pending.
            guard case .legacy = try store.credentialState(for: candidate.origin),
                  try store.load() == key
            else { throw AIRConnectionError.missingLegacyCredential }
            try commit(verified)
        }
        return verified.identity
    }

    public func credential(for origin: URL) throws -> String? {
        let candidate = try configuration()
        guard AIROriginResolver.explicitConfiguration(origin)?.origin == candidate.origin else { return nil }
        return try credential(for: candidate)
    }

    package func session() throws -> (client: AIRClient, key: String)? {
        let candidate = try configuration()
        guard let key = try credential(for: candidate) else { return nil }
        return (client(for: candidate), key)
    }

    package func removeCurrentCredential() throws {
        try Self.mutations.withLock {
            let candidate = try configuration()
            switch try store.credentialState(for: candidate.origin) {
            case .bound:
                try store.remove()
                try store.remove(for: candidate.origin)
            case .legacy:
                try store.remove()
            case .missing:
                break
            case .mismatchedOrigin:
                throw AIRConnectionError.mismatchedOrigin
            }
        }
    }

    private func credential(for candidate: AIROriginConfiguration) throws -> String? {
        switch try store.credentialState(for: candidate.origin) {
        case .missing: return nil
        case .legacy: throw AIRConnectionError.legacyConfirmationRequired
        case .mismatchedOrigin: throw AIRConnectionError.mismatchedOrigin
        case .bound(let key):
            return try ReportingCredential.validate(key)
        }
    }

    private func commit(_ credential: VerifiedAIRCredential) throws {
        try Task.checkCancellation()
        let confirmed = credential.origin
        let candidate = confirmed.configuration
        if confirmed.savesConfiguration {
            guard let configurationFile else { throw AIRConnectionIssue.configurationWriteFailed }
            let outcome: Result<Void, Error>
            do {
                outcome = try OwnerOnlyFile.withExclusiveLock(at: configurationFile.appendingPathExtension("lock")) {
                    Result {
                        try requireCurrent(confirmed)
                        try AIROriginResolver.saveSetupOrigin(
                            candidate.origin, replacing: confirmed.replacesOrigin, at: configurationFile
                        ) {
                            try Task.checkCancellation()
                            try requireCurrent(candidate)
                            try store.save(credential.key, for: candidate.origin)
                        }
                    }
                }
            } catch {
                throw AIRConnectionIssue.configurationWriteFailed
            }
            try outcome.get()
        } else {
            try requireCurrent(confirmed)
            try store.save(credential.key, for: candidate.origin)
        }
        // A cleanup failure cannot undo the already committed bound credential.
        do {
            try store.remove()
        } catch {
            throw AIRConnectionError.legacyRetirementFailed
        }
    }

    private func client(for candidate: AIROriginConfiguration) -> AIRClient {
        AIRClient(transport: transport, originConfiguration: candidate) {
            try requireCurrent(candidate)
        }
    }

    private func requireCurrent(_ confirmed: ConfirmedAIROrigin) throws {
        if let previous = confirmed.replacesOrigin {
            guard let current = try setupCandidate(), current.source == .configurationFile, current.origin == previous
            else { throw AIRConnectionError.mismatchedOrigin }
        } else if confirmed.savesConfiguration {
            guard try setupCandidate() == nil else { throw AIRConnectionError.mismatchedOrigin }
        } else {
            try requireCurrent(confirmed.configuration)
        }
    }

    private func requireCurrent(_ candidate: AIROriginConfiguration) throws {
        guard try configuration().origin == candidate.origin else { throw AIRConnectionError.mismatchedOrigin }
    }

    public static func diagnosticCode(for error: Error) -> String {
        switch error {
        case AIRConnectionError.missingConfiguration: "origin_missing"
        case AIROriginResolverError.invalidOverride: "origin_override_invalid"
        case AIROriginResolverError.invalidConfiguration: "origin_config_invalid"
        case AIROriginResolverError.unsafeConfigurationPermissions: "origin_config_unsafe"
        case AIRConnectionError.originConfirmationRequired: "origin_confirmation_required"
        case AIRConnectionError.mismatchedOrigin: "origin_mismatch"
        case AIRConnectionError.legacyConfirmationRequired: "legacy_confirmation_required"
        case AIRConnectionError.missingLegacyCredential: "legacy_credential_missing"
        case AIRConnectionError.legacyRetirementFailed: "legacy_retirement_failed"
        case CredentialStoreError.unsafePermissions: "credential_file_unsafe"
        case CredentialStoreError.invalidValue: "credential_invalid"
        case CredentialStoreError.fileAccessFailed: "credential_file_unavailable"
        case CredentialStoreError.keychainAccessDenied: "keychain_access_denied"
        case CredentialStoreError.keychainUnavailable: "keychain_unavailable"
        case is CredentialStoreError: "keychain_error"
        case AIRClientError.unauthorized: "unauthorized"
        case AIRClientError.forbidden: "forbidden"
        case HTTPTransportError.redirectRejected: "redirect_rejected"
        case HTTPTransportError.tlsFailure: "tls_failure"
        case HTTPTransportError.networkUnavailable, HTTPTransportError.transientNetwork: "network_unavailable"
        case AIRClientError.unexpectedStatusCode(429): "http_429"
        case AIRClientError.unexpectedStatusCode(503): "http_503"
        case is CancellationError: "cancelled"
        default: "request_failed"
        }
    }
}
