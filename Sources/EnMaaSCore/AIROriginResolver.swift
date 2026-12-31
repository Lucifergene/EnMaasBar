import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum AIROriginResolverError: Error, Equatable, Sendable {
    case invalidOverride
    case invalidConfiguration
    case unsafeConfigurationPermissions
}

public struct AIROriginConfiguration: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        case environment, configurationFile, explicit, placeholder
    }

    public static let placeholderOrigin = URL(string: "https://air-reporting.example.internal")!
    public static let placeholder = Self(origin: placeholderOrigin, source: .placeholder)

    public let origin: URL
    public let source: Source
    public var isPlaceholder: Bool { origin == Self.placeholderOrigin }

    fileprivate init(origin: URL, source: Source) {
        self.origin = origin
        self.source = source
    }
}

public enum AIROriginResolver {
    public static let environmentVariable = "ENMAAS_AIR_ORIGIN"
    public static let configurationPath = ".config/enmaas-menubar/config.json"

    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL? = nil
    ) throws -> AIROriginConfiguration {
        if let override = environment[environmentVariable] {
            guard let origin = canonicalOrigin(override) else { throw AIROriginResolverError.invalidOverride }
            return AIROriginConfiguration(origin: origin, source: .environment)
        }

        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        do {
            guard let data = try OwnerOnlyFile.read(home.appending(path: configurationPath), limit: 16_384) else {
                return .placeholder
            }
            let decoded = try JSONDecoder().decode(ConfigurationFile.self, from: data)
            guard let origin = canonicalOrigin(decoded.airOrigin) else {
                throw AIROriginResolverError.invalidConfiguration
            }
            return AIROriginConfiguration(origin: origin, source: .configurationFile)
        } catch CredentialStoreError.unsafePermissions {
            throw AIROriginResolverError.unsafeConfigurationPermissions
        } catch {
            throw AIROriginResolverError.invalidConfiguration
        }
    }

    static func explicitConfiguration(_ url: URL) -> AIROriginConfiguration? {
        canonicalOrigin(url.absoluteString).map { AIROriginConfiguration(origin: $0, source: .explicit) }
    }

    static func canonicalOrigin(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              components.percentEncodedPath.isEmpty,
              components.query == nil, components.fragment == nil,
              let encodedHost = components.percentEncodedHost?.lowercased(), !encodedHost.isEmpty,
              !encodedHost.contains("%"),
              components.port.map({ (1...65535).contains($0) }) ?? true,
              !trimmed.hasSuffix(":")
        else { return nil }

        if encodedHost.hasPrefix("[") {
            guard encodedHost.hasSuffix("]"),
                  let normalized = canonicalIPv6(String(encodedHost.dropFirst().dropLast()))
            else { return nil }
            components.percentEncodedHost = "[\(normalized)]"
        } else {
            let host = encodedHost.hasSuffix(".") ? String(encodedHost.dropLast()) : encodedHost
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            let hostCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
            guard !host.isEmpty, labels.allSatisfy({
                !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
                    $0.unicodeScalars.allSatisfy(hostCharacters.contains)
            }) else { return nil }
            components.percentEncodedHost = host
        }
        components.scheme = "https"
        if components.port == 443 { components.port = nil }
        return components.url
    }

    private static func canonicalIPv6(_ host: String) -> String? {
        var address = in6_addr()
        guard inet_pton(AF_INET6, host, &address) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func saveSetupOrigin(
        _ origin: URL, replacing previousOrigin: URL?, at file: URL, saveCredential: () throws -> Void
    ) throws {
        let prior: Data?
        var object: [String: Any]
        let data: Data
        do {
            prior = try OwnerOnlyFile.read(file, limit: 16_384)
            if let prior {
                guard let existing = try JSONSerialization.jsonObject(with: prior) as? [String: Any],
                      let rawOrigin = existing["airOrigin"] as? String,
                      canonicalOrigin(rawOrigin) == (previousOrigin ?? AIROriginConfiguration.placeholderOrigin)
                else { throw AIRConnectionError.mismatchedOrigin }
                object = existing
            } else {
                guard previousOrigin == nil else { throw AIRConnectionError.mismatchedOrigin }
                object = [:]
            }
            object["airOrigin"] = origin.absoluteString
            data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        } catch AIRConnectionError.mismatchedOrigin {
            throw AIRConnectionError.mismatchedOrigin
        } catch {
            throw AIRConnectionIssue.configurationWriteFailed
        }

        do {
            do {
                try OwnerOnlyFile.write(data, to: file)
            } catch {
                throw AIRConnectionIssue.configurationWriteFailed
            }
            try saveCredential()
        } catch {
            // Avoid rolling back a local configuration edited by another process.
            do {
                if try OwnerOnlyFile.read(file, limit: 16_384) == data {
                    if let prior {
                        try OwnerOnlyFile.write(prior, to: file)
                    } else {
                        try OwnerOnlyFile.remove(file)
                    }
                }
            } catch {
                throw AIRConnectionIssue.configurationWriteFailed
            }
            throw error
        }
    }

    private struct ConfigurationFile: Decodable {
        let airOrigin: String
    }
}
