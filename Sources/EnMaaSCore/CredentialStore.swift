import Foundation
#if canImport(Security)
import Security
#endif

public protocol CredentialStoring: Sendable {
    func load() throws -> String?
    func save(_ key: String) throws
    func remove() throws
}

public typealias CredentialStore = CredentialStoring

public protocol OriginCredentialStoring: CredentialStoring {
    func credentialState(for origin: URL) throws -> StoredAIRCredential
    func save(_ key: String, for origin: URL) throws
    func remove(for origin: URL) throws
}

public enum StoredAIRCredential: Sendable {
    case missing
    case legacy
    case mismatchedOrigin
    case bound(String)
}

public enum ReportingCredential {
    public static let maximumBytes = 4096

    public static func parse(_ data: Data) throws -> String {
        guard data.count <= maximumBytes, let text = String(data: data, encoding: .utf8) else {
            throw CredentialStoreError.invalidValue
        }
        return try validate(text)
    }

    static func validate(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, value.utf8.count <= maximumBytes,
              trimmed.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw CredentialStoreError.invalidValue }
        return trimmed
    }
}

public enum CredentialStoreError: Error, Equatable, Sendable {
    case unexpectedStatus(Int32)
    case invalidValue
    case unsafePermissions
    case fileAccessFailed
    case keychainAccessDenied
    case keychainUnavailable
}

public enum DefaultCredentialStore {
    public static func make(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> any OriginCredentialStoring {
        #if canImport(Security)
        KeychainCredentialStore()
        #else
        let configuredPath = environment["XDG_CONFIG_HOME"]
        let directory: URL
        if let configuredPath, configuredPath.hasPrefix("/") {
            directory = URL(fileURLWithPath: configuredPath, isDirectory: true)
        } else {
            directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config", isDirectory: true)
        }
        return FileCredentialStore(
            fileURL: directory.appendingPathComponent("enmaas/credential")
        )
        #endif
    }
}

#if canImport(Security)
public struct KeychainCredentialStore: OriginCredentialStoring {
    private let service: String
    private let account: String

    public init(
        service: String = "com.akundu.enmaas-menubar.reporting",
        account: String = "air-personal-key"
    ) {
        self.service = service
        self.account = account
    }

    public func credentialState(for origin: URL) throws -> StoredAIRCredential {
        if let key = try scopedStore(for: origin).load() {
            return .bound(try ReportingCredential.validate(key))
        }

        var query = baseQuery
        query.removeValue(forKey: kSecAttrAccount as String)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess else { throw Self.failure(status) }
        guard let items = result as? [[String: Any]] else { throw CredentialStoreError.invalidValue }
        let accounts = items.compactMap { $0[kSecAttrAccount as String] as? String }
        if accounts.contains(where: { $0.hasPrefix(scopedAccountPrefix) }) { return .mismatchedOrigin }
        return accounts.contains(account) ? .legacy : .missing
    }

    public func save(_ key: String, for origin: URL) throws {
        try scopedStore(for: origin).save(ReportingCredential.validate(key))
    }

    public func remove(for origin: URL) throws {
        try scopedStore(for: origin).remove()
    }

    private var scopedAccountPrefix: String { "\(account).origin.v1:" }

    private func scopedStore(for origin: URL) -> KeychainCredentialStore {
        KeychainCredentialStore(service: service, account: scopedAccountPrefix + origin.absoluteString)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    public func load() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Self.failure(status) }
        guard let data = result as? Data else { throw CredentialStoreError.invalidValue }
        return try ReportingCredential.parse(data)
    }

    public func save(_ key: String) throws {
        let data = Data(try ReportingCredential.validate(key).utf8)
        let query = baseQuery
        let updateAttributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw Self.failure(updateStatus) }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            let retryStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
            guard retryStatus == errSecSuccess else { throw Self.failure(retryStatus) }
        } else if addStatus != errSecSuccess {
            throw Self.failure(addStatus)
        }
    }

    public func remove() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.failure(status) }
    }

    private static func failure(_ status: OSStatus) -> CredentialStoreError {
        switch status {
        case errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed:
            .keychainAccessDenied
        case errSecNotAvailable, errSecNoSuchKeychain:
            .keychainUnavailable
        default:
            .unexpectedStatus(status)
        }
    }
}
#endif
