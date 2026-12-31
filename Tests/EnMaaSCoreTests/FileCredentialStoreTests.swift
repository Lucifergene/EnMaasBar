import EnMaaSCore
import Foundation
import Testing

struct FileCredentialStoreTests {
    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("enmaas-file-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func missingFileLoadsNil() throws {
        let store = FileCredentialStore(fileURL: try tempDirectory().appendingPathComponent("key"))
        #expect(try store.load() == nil)
    }

    @Test func loadTrimsTrailingWhitespaceFromShellWrittenFiles() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        try Data("synthetic-key\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(try FileCredentialStore(fileURL: url).load() == "synthetic-key")
    }

    @Test func emptyOrWhitespaceFileThrowsInvalidValue() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        try Data("\n \n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(throws: CredentialStoreError.invalidValue.self) {
            _ = try FileCredentialStore(fileURL: url).load()
        }
    }

    @Test func saveCreatesParentDirectoryWithOwnerOnlyPermissionsAndRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("enmaas-file-store-\(UUID().uuidString)/nested/key")
        let store = FileCredentialStore(fileURL: url)
        try store.save("synthetic-key")
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int
        #expect(permissions & 0o777 == 0o600)
        let parent = url.deletingLastPathComponent()
        let attributes = try FileManager.default.attributesOfItem(atPath: parent.path)
        #expect(attributes[.posixPermissions] as? Int == 0o700)
        #expect(try store.load() == "synthetic-key")
    }

    @Test func removeDeletesFileAndIsIdempotent() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        let store = FileCredentialStore(fileURL: url)
        try store.remove()
        #expect(try store.load() == nil)
        try store.save("synthetic-key")
        try store.remove()
        #expect(try store.load() == nil)
    }

    @Test func loadRejectsNonUTF8Data() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        try Data([0xFF, 0xFE, 0x00]).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(throws: CredentialStoreError.invalidValue.self) {
            _ = try FileCredentialStore(fileURL: url).load()
        }
    }

    @Test func zeroByteFileThrowsInvalidValue() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        try Data().write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(throws: CredentialStoreError.invalidValue.self) {
            _ = try FileCredentialStore(fileURL: url).load()
        }
    }

    @Test func repeatedSaveKeepsOwnerOnlyPermissions() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        let store = FileCredentialStore(fileURL: url)
        try store.save("synthetic-key")
        try store.save("replacement-key")
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int
        #expect(permissions & 0o777 == 0o600)
        #expect(try store.load() == "replacement-key")
    }

    @Test func saveOverWorldReadableFileEndsOwnerOnly() throws {
        let url = try tempDirectory().appendingPathComponent("key")
        try Data("old\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try FileCredentialStore(fileURL: url).save("synthetic-key")
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int
        #expect(permissions & 0o777 == 0o600)
    }
}

extension FileCredentialStoreTests {
    @Test func refusesOversizedKeyAndNonRegularFiles() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = directory.appendingPathComponent("key")
        let store = FileCredentialStore(fileURL: key)
        try Data(repeating: 120, count: 70_000).write(to: key)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.path)
        #expect(throws: CredentialStoreError.invalidValue) { try store.load() }
        try store.remove()
        try FileManager.default.createDirectory(at: key, withIntermediateDirectories: false)
        #expect(throws: CredentialStoreError.unsafePermissions) { try store.load() }
    }
}
