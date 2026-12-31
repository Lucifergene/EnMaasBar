import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct FileCredentialStore: OriginCredentialStoring {
    // A legacy reader rejects this marker even if it is pointed at the bound file.
    private static let bindingMarker: UInt8 = 0xFF
    private let fileURL: URL
    private var bindingURL: URL { fileURL.appendingPathExtension("bound") }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> String? {
        guard let data = try OwnerOnlyFile.read(fileURL, limit: ReportingCredential.maximumBytes) else {
            return nil
        }
        return try ReportingCredential.parse(data)
    }

    public func save(_ key: String) throws {
        let value = try ReportingCredential.validate(key)
        try OwnerOnlyFile.write(Data(value.utf8), to: fileURL)
    }

    public func remove() throws {
        try OwnerOnlyFile.remove(fileURL)
    }

    public func credentialState(for origin: URL) throws -> StoredAIRCredential {
        if let data = try OwnerOnlyFile.read(bindingURL, limit: 16_384) {
            guard data.first == Self.bindingMarker,
                  let record = try? JSONDecoder().decode(Binding.self, from: data.dropFirst()),
                  record.version == 1,
                  let storedOrigin = AIROriginResolver.canonicalOrigin(record.origin),
                  storedOrigin.absoluteString == record.origin,
                  storedOrigin != AIROriginConfiguration.placeholderOrigin
            else { throw CredentialStoreError.invalidValue }
            guard storedOrigin == origin else { return .mismatchedOrigin }
            return .bound(try ReportingCredential.validate(record.key))
        }
        return try OwnerOnlyFile.exists(fileURL) ? .legacy : .missing
    }

    public func save(_ key: String, for origin: URL) throws {
        let value = try ReportingCredential.validate(key)
        let record = Binding(version: 1, origin: origin.absoluteString, key: value)
        var data = Data([Self.bindingMarker])
        data.append(try JSONEncoder().encode(record))
        try OwnerOnlyFile.write(data, to: bindingURL)
    }

    public func remove(for origin: URL) throws {
        if case .bound = try credentialState(for: origin) {
            try OwnerOnlyFile.remove(bindingURL)
        }
    }

    private struct Binding: Codable {
        let version: Int
        let origin: String
        let key: String
    }
}

enum OwnerOnlyFile {
    static func read(_ url: URL, limit: Int) throws -> Data? {
        try withFile(url) { descriptor, file in
            guard file.st_size >= 0, file.st_size <= limit else { throw CredentialStoreError.invalidValue }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: min(limit + 1, 4096))
            while data.count <= limit {
                let remaining = min(buffer.count, limit + 1 - data.count)
                let count = buffer.withUnsafeMutableBytes { readBytes(descriptor, $0.baseAddress, remaining) }
                if count == 0 { return data }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw CredentialStoreError.fileAccessFailed }
                data.append(contentsOf: buffer.prefix(count))
            }
            throw CredentialStoreError.invalidValue
        }
    }

    static func exists(_ url: URL) throws -> Bool {
        try withFile(url) { _, _ in true } ?? false
    }

    static func write(_ data: Data, to url: URL) throws {
        guard let directory = try openParent(url, create: true) else {
            throw CredentialStoreError.fileAccessFailed
        }
        defer { close(directory) }
        let temporary = ".enmaas-\(UUID().uuidString).tmp"
        let descriptor = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CredentialStoreError.fileAccessFailed }
        defer {
            close(descriptor)
            _ = unlinkat(directory, temporary, 0)
        }

        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = writeBytes(descriptor, bytes.baseAddress?.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw CredentialStoreError.fileAccessFailed }
                offset += count
            }
        }
        guard fsync(descriptor) == 0,
              renameat(directory, temporary, directory, url.lastPathComponent) == 0,
              fsync(directory) == 0
        else { throw CredentialStoreError.fileAccessFailed }
    }

    static func emptyExistingFile(_ url: URL) throws {
        _ = try withFile(url, accessMode: O_WRONLY) { descriptor, _ in
            guard ftruncate(descriptor, 0) == 0, fsync(descriptor) == 0 else {
                throw CredentialStoreError.fileAccessFailed
            }
        }
    }

    static func withExclusiveLock<T>(at url: URL, _ operation: () throws -> T) throws -> T {
        guard let directory = try openParent(url, create: true) else {
            throw CredentialStoreError.fileAccessFailed
        }
        defer { close(directory) }
        let descriptor = openat(directory, url.lastPathComponent, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CredentialStoreError.fileAccessFailed }
        defer { close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0
        else { throw CredentialStoreError.unsafePermissions }

        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else { throw CredentialStoreError.fileAccessFailed }
        }
        return try operation()
    }

    static func remove(_ url: URL) throws {
        guard let directory = try openParent(url, create: false) else { return }
        defer { close(directory) }
        guard unlinkat(directory, url.lastPathComponent, 0) == 0 || errno == ENOENT else {
            throw CredentialStoreError.fileAccessFailed
        }
    }

    private static func withFile<T>(
        _ url: URL, accessMode: Int32 = O_RDONLY, _ operation: (Int32, stat) throws -> T
    ) throws -> T? {
        guard let directory = try openParent(url, create: false) else { return nil }
        defer { close(directory) }
        // Nonblocking open avoids waiting on a FIFO before we can inspect its type.
        let descriptor = openat(directory, url.lastPathComponent, accessMode | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            if errno == ELOOP { throw CredentialStoreError.unsafePermissions }
            throw CredentialStoreError.fileAccessFailed
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw CredentialStoreError.fileAccessFailed }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
              info.st_mode & 0o077 == 0
        else { throw CredentialStoreError.unsafePermissions }
        guard info.st_mode & S_IRUSR != 0 else { throw CredentialStoreError.fileAccessFailed }
        return try operation(descriptor, info)
    }

    private static func openParent(
        _ url: URL, create: Bool, allowStickyAncestor: Bool = false
    ) throws -> Int32? {
        guard url.isFileURL, url.lastPathComponent != "/", !url.lastPathComponent.isEmpty else {
            throw CredentialStoreError.fileAccessFailed
        }
        let parent = url.deletingLastPathComponent()
        let descriptor = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if descriptor < 0 {
            switch errno {
            case ENOENT where create:
                guard let ancestor = try openParent(parent, create: true, allowStickyAncestor: true) else {
                    throw CredentialStoreError.fileAccessFailed
                }
                defer { close(ancestor) }
                guard mkdirat(ancestor, parent.lastPathComponent, 0o700) == 0 || errno == EEXIST else {
                    throw CredentialStoreError.fileAccessFailed
                }
                let created = openat(ancestor, parent.lastPathComponent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard created >= 0 else { throw CredentialStoreError.unsafePermissions }
                return try validateParent(created)
            case ENOENT: return nil
            case ELOOP, ENOTDIR: throw CredentialStoreError.unsafePermissions
            default: throw CredentialStoreError.fileAccessFailed
            }
        }
        return try validateParent(descriptor, allowStickyAncestor: allowStickyAncestor)
    }

    private static func validateParent(_ descriptor: Int32, allowStickyAncestor: Bool = false) throws -> Int32 {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            close(descriptor)
            throw CredentialStoreError.fileAccessFailed
        }
        let trustedOwner = info.st_uid == geteuid()
        let protectedDirectory = trustedOwner && info.st_mode & 0o022 == 0
        // A sticky ancestor such as /tmp can hold a new private directory.
        // The actual config or credential parent must still be user-owned and non-writable by others.
        let stickyAncestor = allowStickyAncestor && (trustedOwner || info.st_uid == 0) && info.st_mode & S_ISVTX != 0
        guard protectedDirectory || stickyAncestor else {
            close(descriptor)
            throw CredentialStoreError.unsafePermissions
        }
        return descriptor
    }

    #if canImport(Darwin)
    private static let readBytes = Darwin.read
    private static let writeBytes = Darwin.write
    #elseif canImport(Glibc)
    private static let readBytes = Glibc.read
    private static let writeBytes = Glibc.write
    #endif
}
