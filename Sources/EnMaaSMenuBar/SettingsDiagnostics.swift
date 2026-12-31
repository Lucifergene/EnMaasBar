import EnMaaSCore
import Foundation

enum AppRunMode: String {
    case production
    case development
    case preview

    var title: String {
        switch self {
        case .production: "Production"
        case .development: "Development key file"
        case .preview: "Synthetic preview"
        }
    }
}

struct SettingsBuildInfo {
    let version: String?
    let fullVersion: String?
    let revision: String?
    let repository: URL?

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        let versionPattern = #"^[0-9]+(?:\.[0-9]+){1,2}(?:-[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)?(?:\+[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)?$"#
        version = Self.validated(info["CFBundleShortVersionString"], pattern: versionPattern)
        fullVersion = Self.validated(info["EnMaaSBuildVersion"], pattern: versionPattern)
        revision = Self.validated(info["EnMaaSSourceRevision"], pattern: #"^(?:[A-Fa-f0-9]{40}|[A-Fa-f0-9]{64})$"#)

        if let name = Self.validated(info["EnMaaSReleaseRepository"], pattern: #"^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$"#),
           let project = name.split(separator: "/").last, project != ".", project != ".." {
            repository = URL(string: "https://github.com")?.appending(path: name)
        } else {
            repository = nil
        }
    }

    var channel: String? {
        guard let fullVersion else { return nil }
        if fullVersion.contains("-dev.") { return "Development" }
        return fullVersion.split(separator: "+")[0].contains("-") ? "Prerelease" : "Stable"
    }

    func sourceLink(_ filename: String) -> URL? {
        guard let revision else { return nil }
        return repository?.appending(path: "blob/\(revision)/\(filename)")
    }

    private static func validated(_ field: Any?, pattern: String) -> String? {
        guard let value = field as? String, value.count <= 128,
              let match = value.range(of: pattern, options: .regularExpression),
              match == value.startIndex..<value.endIndex else { return nil }
        return value
    }
}

struct SettingsDiagnostics {
    let build: SettingsBuildInfo
    let os: OperatingSystemVersion
    let connection: AIRConnectionStatus
    let origin: AIROriginConfiguration?
    let lastCheck: Date?
    let lastRefresh: Date?
    var mode: AppRunMode = .production

    var text: String {
        let formatter = ISO8601DateFormatter()
        let source = origin?.source.rawValue ?? rejectedSource?.rawValue ?? "unavailable"
        return [
            "EnMaasBar version: \(build.version ?? "unavailable")",
            "Full build version: \(build.fullVersion ?? "unavailable")",
            "Source revision: \(build.revision ?? "unavailable")",
            "macOS: \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "Run mode: \(mode.rawValue)",
            "Connection state: \(connectionCode)",
            "Origin source: \(source)",
            "Last connection check: \(lastCheck.map(formatter.string(from:)) ?? "unavailable")",
            "Last successful usage refresh: \(lastRefresh.map(formatter.string(from:)) ?? "unavailable")",
        ].joined(separator: "\n")
    }

    private var rejectedSource: AIROriginConfiguration.Source? {
        switch connection.issue {
        case .invalidConfiguration(.invalidOverride): .environment
        case .invalidConfiguration: .configurationFile
        default: nil
        }
    }

    private var connectionCode: String {
        switch connection {
        case .unassessed: "unassessed"
        case .ready: "ready"
        case .legacyCredential: "legacy_credential"
        case .savedAccessNeeded: "saved_access_needed"
        case .unavailable(.missingConfiguration): "missing_origin"
        case .unavailable(.invalidConfiguration): "invalid_origin"
        case .unavailable(.originMismatch): "origin_mismatch"
        case .unavailable(.missingCredential): "missing_credential"
        case .unavailable(.unauthorized): "unauthorized"
        case .unavailable(.forbidden): "forbidden"
        case .unavailable(.keychainAccessDenied): "keychain_access_denied"
        case .unavailable(.keychainUnavailable): "keychain_unavailable"
        case .unavailable: "unavailable"
        }
    }
}
