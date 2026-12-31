import Foundation

public enum AIRConnectionIssue: Error, Equatable, Sendable {
    case missingConfiguration
    case invalidConfiguration(AIROriginResolverError)
    case configurationWriteFailed
    case missingCredential
    case originMismatch
    case confirmationRequired
    case invalidCredential
    case keychainAccessDenied
    case keychainUnavailable
    case credentialFileUnavailable
    case unauthorized
    case forbidden
    case networkUnavailable
    case tlsFailure
    case redirectRejected
    case serviceUnavailable
    case unexpectedResponse
    case legacyRetirementFailed
    case busy
}

public enum AIRConnectionStatus: Equatable, Sendable {
    case unassessed
    case unavailable(AIRConnectionIssue)
    case legacyCredential(AIROriginConfiguration)
    case ready(AIROriginConfiguration?)
    case savedAccessNeeded(AIRConnectionIssue)
}

extension AIRConnectionIssue {
    public init(_ error: Error) {
        switch error {
        case let issue as AIRConnectionIssue: self = issue
        case let error as AIROriginResolverError: self = .invalidConfiguration(error)
        case AIRConnectionError.missingConfiguration, AIRClientError.originNotConfigured:
            self = .missingConfiguration
        case AIRClientError.invalidOrigin: self = .invalidConfiguration(.invalidConfiguration)
        case AIRConnectionError.missingLegacyCredential: self = .missingCredential
        case AIRConnectionError.originConfirmationRequired, AIRConnectionError.legacyConfirmationRequired:
            self = .confirmationRequired
        case AIRConnectionError.mismatchedOrigin: self = .originMismatch
        case AIRConnectionError.legacyRetirementFailed: self = .legacyRetirementFailed
        case CredentialStoreError.invalidValue: self = .invalidCredential
        case CredentialStoreError.keychainAccessDenied: self = .keychainAccessDenied
        case CredentialStoreError.keychainUnavailable, CredentialStoreError.unexpectedStatus:
            self = .keychainUnavailable
        case CredentialStoreError.unsafePermissions, CredentialStoreError.fileAccessFailed:
            self = .credentialFileUnavailable
        case AIRClientError.unauthorized: self = .unauthorized
        case AIRClientError.forbidden: self = .forbidden
        case HTTPTransportError.networkUnavailable, HTTPTransportError.transientNetwork:
            self = .networkUnavailable
        case HTTPTransportError.tlsFailure: self = .tlsFailure
        case HTTPTransportError.redirectRejected: self = .redirectRejected
        case AIRClientError.unexpectedStatusCode(let status) where status == 429 || (500..<600).contains(status):
            self = .serviceUnavailable
        default: self = .unexpectedResponse
        }
    }

    public var message: String {
        switch self {
        case .missingConfiguration: "Configure the AIR address supplied by your organization."
        case .invalidConfiguration(.unsafeConfigurationPermissions): "The AIR configuration file has unsafe permissions."
        case .invalidConfiguration: "The AIR configuration is invalid."
        case .configurationWriteFailed: "Could not save the local AIR configuration."
        case .missingCredential: "Add your AIR personal key."
        case .originMismatch: "The saved key belongs to a different AIR origin."
        case .confirmationRequired: "Confirm your organization's AIR origin."
        case .invalidCredential: "Enter a valid AIR personal key."
        case .keychainAccessDenied: "Keychain access was denied. Unlock or allow access and try again."
        case .keychainUnavailable: "Could not access Keychain."
        case .credentialFileUnavailable: "Could not access the local credential file."
        case .unauthorized: "AIR didn’t accept this key. Check the personal key and try again."
        case .forbidden: "AIR denied access. Check that your account is eligible for reporting."
        case .networkUnavailable: "Could not reach AIR. Check your network and try again."
        case .tlsFailure: "Could not verify the AIR connection’s TLS certificate."
        case .redirectRejected: "AIR returned a redirect. Check the configured AIR origin."
        case .serviceUnavailable: "AIR is temporarily unavailable. Try again."
        case .unexpectedResponse: "Could not verify the AIR connection."
        case .legacyRetirementFailed: "Saved, previous local key could not be removed."
        case .busy: "A connection operation is already in progress."
        }
    }

    package var isAuthorizationDenial: Bool {
        self == .unauthorized || self == .forbidden
    }
}

extension AIRConnectionStatus {
    public var allowsRefresh: Bool {
        if case .ready = self { return true }
        return false
    }

    public var issue: AIRConnectionIssue? {
        switch self {
        case .unavailable(let issue), .savedAccessNeeded(let issue): issue
        default: nil
        }
    }
}
