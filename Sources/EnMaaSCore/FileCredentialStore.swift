import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct FileCredentialStore: CredentialStore, Sendable {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> String? {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        if let permissions = attributes[.posixPermissions] as? Int {
            guard permissions & 0o077 == 0 else {
                throw CredentialStoreError.unsafePermissions
            }
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }

        guard let value = String(data: data, encoding: .utf8) else {
            throw CredentialStoreError.invalidValue
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CredentialStoreError.invalidValue
        }
        return trimmed
    }

    public func save(_ key: String) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        // The secret must never exist with permissions broader than 0600, so the
        // temporary file is created owner-only from its first byte and renamed
        // into place. `Data.write(options: .atomic)` would create it with the
        // process umask first.
        let temporaryURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(".\(fileURL.lastPathComponent).tmp-\(UUID().uuidString)")
        guard FileManager.default.createFile(
            atPath: temporaryURL.path,
            contents: Data(key.utf8),
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: CocoaError.fileWriteUnknown.rawValue,
                userInfo: nil
            )
        }

        if rename(temporaryURL.path, fileURL.path) != 0 {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: CocoaError.fileWriteUnknown.rawValue,
                userInfo: nil
            )
        }
    }

    public func remove() throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch let error as CocoaError
        where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
        }
    }
}
