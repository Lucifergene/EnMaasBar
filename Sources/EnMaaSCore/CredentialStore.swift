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

public enum CredentialStoreError: Error, Equatable, Sendable {
    case unexpectedStatus(Int32)
    case invalidValue
    case unsafePermissions
}

public enum DefaultCredentialStore {
    public static func make() -> any CredentialStoring {
        #if canImport(Security)
        KeychainCredentialStore()
        #else
        let configuredPath = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"]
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
public struct KeychainCredentialStore: CredentialStoring {
    private let service: String
    private let account: String

    public init(
        service: String = "com.akundu.enmaas-menubar.reporting",
        account: String = "air-personal-key"
    ) {
        self.service = service
        self.account = account
    }

    public func load() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw CredentialStoreError.unexpectedStatus(status)
        }

        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else {
            throw CredentialStoreError.invalidValue
        }
        return value
    }

    public func save(_ key: String) throws {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw CredentialStoreError.unexpectedStatus(updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw CredentialStoreError.unexpectedStatus(addStatus)
        }
    }

    public func remove() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.unexpectedStatus(status)
        }
    }
}
#endif
