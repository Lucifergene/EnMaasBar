#if canImport(Security)
import Foundation
import Security
import Testing
@testable import EnMaaSCore

private func uniqueSyntheticKeychainName() -> String {
    "com.akundu.enmaas-menubar.tests.\(UUID().uuidString)"
}

private func keychainItemExists(
    service: String,
    account: String,
    synchronizable: Bool,
    accessibility: String
) throws -> Bool {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any,
        kSecAttrAccessible as String: accessibility,
        kSecReturnAttributes as String: kCFBooleanFalse as Any,
        kSecReturnData as String: kCFBooleanFalse as Any,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]

    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    return status == errSecSuccess
}

struct CredentialStoreTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["ENMAAS_KEYCHAIN_INTEGRATION_TESTS"] == "1"
        )
    )
    func syntheticKeychainItemIsLocalAndNonSynchronizing() throws {
        let service = uniqueSyntheticKeychainName()
        let account = uniqueSyntheticKeychainName()
        let store = KeychainCredentialStore(service: service, account: account)
        defer { try? store.remove() }

        try store.remove()
        #expect(try store.load() == nil)

        try store.save("synthetic-value")
        #expect(try store.load() == "synthetic-value")

        let expectedAccessibility = kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        let matchingItemExists = try keychainItemExists(
            service: service,
            account: account,
            synchronizable: false,
            accessibility: expectedAccessibility
        )
        let synchronizedItemExists = try keychainItemExists(
            service: service,
            account: account,
            synchronizable: true,
            accessibility: expectedAccessibility
        )

        #expect(matchingItemExists)
        #expect(!synchronizedItemExists)

        try store.remove()
        #expect(try store.load() == nil)
    }
}
#endif
