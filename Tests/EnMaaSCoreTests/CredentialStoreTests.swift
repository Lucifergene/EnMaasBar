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

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ENMAAS_KEYCHAIN_INTEGRATION_TESTS"] == "1"))
    func syntheticLegacyKeychainMigrationCommitsScopedItem() async throws {
        let service = uniqueSyntheticKeychainName()
        let account = uniqueSyntheticKeychainName()
        let store = KeychainCredentialStore(service: service, account: account)
        let approved = try #require(URL(string: "https://approved.example.test"))
        let changed = try #require(URL(string: "https://changed.example.test"))
        defer {
            try? store.remove(for: approved)
            try? store.remove()
        }
        try store.save("synthetic-legacy")

        let connection = AIRConnection(store: store, transport: IdentityTransport(status: 200)) {
            try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": approved.absoluteString])
        }
        let candidate = try connection.configuration()
        #expect(try connection.preflight() == .legacyCredential(candidate))
        #expect(throws: AIRConnectionError.originConfirmationRequired) {
            try connection.confirmOrigin(changed)
        }

        let confirmed = try connection.confirmOrigin(approved)
        let rejected = AIRConnection(store: store, transport: IdentityTransport(status: 401)) {
            candidate
        }
        await #expect(throws: AIRClientError.unauthorized) {
            try await rejected.migrateLegacy(at: confirmed)
        }
        #expect(try store.load() == "synthetic-legacy")
        #expect(try connection.preflight() == .legacyCredential(candidate))
        _ = try await connection.migrateLegacy(at: confirmed)

        #expect(try store.load() == nil)
        #expect(try connection.preflight() == .bound(candidate))
        #expect(try connection.credential(for: approved) == "synthetic-legacy")
        if case .mismatchedOrigin = try store.credentialState(for: changed) {
        } else {
            Issue.record("Expected the Keychain store to identify the origin mismatch")
        }
        #expect(try keychainItemExists(
            service: service, account: "\(account).origin.v1:\(approved.absoluteString)",
            synchronizable: false, accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        ))
    }
}

private struct IdentityTransport: HTTPTransport {
    let status: Int

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        #expect(request.url?.absoluteString == "https://approved.example.test/api/v1/me")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-legacy")
        return HTTPResponse(
            statusCode: status, headers: ["Content-Type": "application/json"],
            body: Data(#"{"username":"synthetic","applied_role":"ic"}"#.utf8)
        )
    }
}
#endif
