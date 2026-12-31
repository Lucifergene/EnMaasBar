import Foundation

public enum AIROriginResolverError: Error, Equatable, Sendable {
    case invalidOverride
    case invalidConfiguration
    case unsafeConfigurationPermissions
}

public struct AIROriginConfiguration: Equatable, Sendable {
    public static let placeholderOrigin = URL(string: "https://air-reporting.example.internal")!
    public static let placeholder = Self(origin: placeholderOrigin)

    public let origin: URL
    public let isPlaceholder: Bool

    init(origin: URL) {
        self.origin = origin
        self.isPlaceholder = origin == Self.placeholderOrigin
    }
}

public enum AIROriginResolver {
    public static let environmentVariable = "ENMAAS_AIR_ORIGIN"
    public static let configurationPath = ".config/enmaas-menubar/config.json"

    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL? = nil
    ) throws -> AIROriginConfiguration {
        if let rawOrigin = environment[environmentVariable]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawOrigin.isEmpty {
            return try makeConfiguration(rawOrigin, error: .invalidOverride)
        }

        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        let configurationURL = home.appending(path: configurationPath)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: configurationURL.path) else {
            return .placeholder
        }

        let attributes = try fileManager.attributesOfItem(atPath: configurationURL.path)
        guard (attributes[.posixPermissions] as? Int ?? 0) & 0o077 == 0,
              attributes[.type] as? FileAttributeType == .typeRegular
        else {
            throw AIROriginResolverError.unsafeConfigurationPermissions
        }

        let data = try Data(contentsOf: configurationURL)
        let decoded = try JSONDecoder().decode(ConfigurationFile.self, from: data)
        return try makeConfiguration(decoded.airOrigin, error: .invalidConfiguration)
    }

    private static func makeConfiguration(
        _ rawOrigin: String,
        error: AIROriginResolverError
    ) throws -> AIROriginConfiguration {
        guard let origin = URL(string: rawOrigin),
              origin.scheme == "https",
              origin.host?.isEmpty == false
        else {
            throw error
        }
        return AIROriginConfiguration(origin: origin)
    }

    private struct ConfigurationFile: Decodable {
        let airOrigin: String
    }
}
