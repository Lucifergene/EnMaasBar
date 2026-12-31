import EnMaaSCore
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@main
enum EnMaaSCLI {
    static func main() async {
        let execution = await CLI.run(
            arguments: CommandLine.arguments,
            readStandardInput: CLI.readLoginInput
        )

        FileHandle.standardOutput.write(Data(execution.stdout.utf8))
        FileHandle.standardError.write(Data(execution.stderr.utf8))
        if execution.exitCode != 0 {
            exit(Int32(execution.exitCode))
        }
    }
}

struct CLIExecution: Equatable, Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int
}

private protocol PlatformActivityReporting {
    func platformActivity(
        key: String,
        platform: UsagePlatform
    ) async throws -> PlatformActivitySnapshot
}

extension AIRClient: PlatformActivityReporting {}

private enum StatusPlatform: Equatable, Sendable {
    case enmaas
    case usagePlatform(UsagePlatform)

    init?(rawValue: String) {
        if rawValue == "enmaas" {
            self = .enmaas
        } else if let platform = UsagePlatform(rawValue: rawValue) {
            self = .usagePlatform(platform)
        } else {
            return nil
        }
    }
}

enum CLI {
    static func run(
        arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        standardInput: Data = Data(),
        readStandardInput: (@Sendable () throws -> Data)? = nil,
        credentialStore: (any CredentialStoring)? = nil,
        reportingClient: (any AIRReporting)? = nil,
        transport: (any HTTPTransport)? = nil,
        now: @escaping @Sendable () async -> Date = { Date() }
    ) async -> CLIExecution {
        let command: String
        let options: ArraySlice<String>
        if arguments.first == "status" || arguments.first == "login" {
            command = arguments.first ?? ""
            options = arguments.dropFirst()
        } else if arguments.count > 1 {
            command = arguments[1]
            options = arguments.dropFirst(2)
        } else {
            command = ""
            options = arguments[...]
        }

        do {
            switch command {
            case "login":
                let login = try parseLoginOptions(options)
                let store = try originStore(credentialStore, environment: environment)
                let connection = makeConnection(store: store, environment: environment, transport: transport)
                let confirmation = try connection.confirmOrigin(login.origin)
                if login.migrateLegacy {
                    _ = try await connection.migrateLegacy(at: confirmation)
                } else {
                    let data = try readStandardInput?() ?? standardInput
                    let key = try ReportingCredential.parse(data)
                    let verified = try await connection.verify(key: key, at: confirmation)
                    try connection.save(verified)
                }
                return CLIExecution(stdout: "Credential saved.\n", stderr: "", exitCode: 0)
            case "status":
                let parsedOptions = try parseStatusOptions(Array(options))
                let key: String
                let client: any AIRReporting
                if let credentialStore, let reportingClient {
                    // Internal test injection. Executable callers always use preflight.
                    guard let value = try credentialStore.load() else { return missingCredential }
                    key = value
                    client = reportingClient
                } else {
                    let store = try originStore(credentialStore, environment: environment)
                    guard let session = try makeConnection(store: store, environment: environment, transport: transport).session() else {
                        return missingCredential
                    }
                    key = session.key
                    client = session.client
                }
                return try await status(options: parsedOptions, key: key, client: client, now: now)
            default:
                throw CLIError.usage
            }
        } catch let error as CredentialStoreError {
            let reason: String
            switch error {
            case .unsafePermissions: reason = "unsafe permissions"
            case .invalidValue: reason = "credential is invalid"
            case .fileAccessFailed: reason = "credential file unavailable"
            case .keychainAccessDenied: reason = "Keychain access denied"
            case .keychainUnavailable, .unexpectedStatus: reason = "Keychain unavailable"
            }
            return CLIExecution(stdout: "", stderr: "Credential error: \(reason)\n", exitCode: 2)
        } catch AIRConnectionError.legacyConfirmationRequired {
            return CLIExecution(
                stdout: "", stderr: "Credential error: confirm the AIR origin to migrate the legacy key\n",
                exitCode: 2
            )
        } catch AIRConnectionError.mismatchedOrigin {
            return CLIExecution(stdout: "", stderr: "Credential error: AIR origin mismatch\n", exitCode: 2)
        } catch CLIError.usage {
            return CLIExecution(stdout: "", stderr: "Error: \(CLIError.usage.message)\n", exitCode: 1)
        } catch {
            return CLIExecution(
                stdout: "", stderr: "Fetch/decode error: \(safeErrorMessage(error))\n",
                exitCode: 1
            )
        }
    }

    private static let missingCredential = CLIExecution(
        stdout: "", stderr: "Credential error: credentials missing\n", exitCode: 2
    )

    private static func parseLoginOptions(_ options: ArraySlice<String>) throws -> (origin: URL, migrateLegacy: Bool) {
        let values = Array(options)
        guard values.count == 2 || values.count == 3,
              values[0] == "--confirm-origin",
              let origin = URL(string: values[1]),
              values.count == 2 || values[2] == "--migrate-legacy"
        else { throw CLIError.usage }
        return (origin, values.count == 3)
    }

    static func readLoginInput() throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 512)
        while data.count <= ReportingCredential.maximumBytes {
            let size = min(buffer.count, ReportingCredential.maximumBytes + 1 - data.count)
            let count = buffer.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress, size) }
            if count == 0 { return data }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw CredentialStoreError.fileAccessFailed }
            let bytes = buffer.prefix(count)
            if let newline = bytes.firstIndex(of: 10) {
                data.append(contentsOf: bytes[..<newline])
                guard bytes[bytes.index(after: newline)...].allSatisfy({ [9, 10, 13, 32].contains($0) }) else {
                    throw CredentialStoreError.invalidValue
                }
                return data
            }
            data.append(contentsOf: bytes)
        }
        throw CredentialStoreError.invalidValue
    }

    private static func status(
        options: StatusOptions,
        key: String,
        client: any AIRReporting,
        now: @escaping @Sendable () async -> Date
    ) async throws -> CLIExecution {
        let currentTime = await now()
        if case .usagePlatform(let usagePlatform) = options.platform {
            guard let platformClient = client as? PlatformActivityReporting else {
                throw CLIError.unsupportedPlatform
            }
            let snapshot = try await platformClient.platformActivity(key: key, platform: usagePlatform)
            return try render(platformSnapshot: snapshot, json: options.json, refreshedAt: currentTime)
        }

        return try await enmaasStatus(parsedOptions: options, key: key, client: client, currentTime: currentTime)
    }

    private static func enmaasStatus(
        parsedOptions: StatusOptions,
        key: String,
        client: any AIRReporting,
        currentTime: Date
    ) async throws -> CLIExecution {
        let selection = try makeSelection(
            start: parsedOptions.start,
            end: parsedOptions.end,
            now: currentTime
        )
        let snapshot: UsageSnapshot
        do {
            snapshot = try await client.snapshot(key: key, selection: selection, now: currentTime)
        } catch {
            let reason = error is CancellationError ? "refresh did not finish" : UsageEngine.message(for: error)
            return CLIExecution(
                stdout: "",
                stderr: "Fetch/decode error: \(reason)\n",
                exitCode: 1
            )
        }
        return try render(snapshot: snapshot, json: parsedOptions.json)
    }

    static func makeCredentialStore(environment: [String: String]) -> any OriginCredentialStoring {
        if let path = environment["ENMAAS_REPORTING_KEY_FILE"], !path.isEmpty {
            return FileCredentialStore(fileURL: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        }
        return DefaultCredentialStore.make(environment: environment)
    }

    private static func originStore(
        _ injected: (any CredentialStoring)?, environment: [String: String]
    ) throws -> any OriginCredentialStoring {
        guard let injected else { return makeCredentialStore(environment: environment) }
        guard let store = injected as? any OriginCredentialStoring else { throw CredentialStoreError.invalidValue }
        return store
    }

    static func makeConnection(
        store: any OriginCredentialStoring,
        environment: [String: String],
        homeDirectory: URL? = nil,
        transport: (any HTTPTransport)? = nil
    ) -> AIRConnection {
        AIRConnection(store: store, transport: transport ?? URLSessionTransport()) {
            try AIROriginResolver.resolve(environment: environment, homeDirectory: homeDirectory)
        }
    }

    private struct StatusOptions {
        var json = false
        var start: Date?
        var end: Date?
        var platform: StatusPlatform?
    }

    private static func parseStatusOptions(_ arguments: [String]) throws -> StatusOptions {
        var options = StatusOptions()
        var index = 0

        func value(for name: String) throws -> String {
            index += 1
            guard index < arguments.count else {
                throw CLIError.usage
            }
            return arguments[index]
        }

        while index < arguments.count {
            switch arguments[index] {
            case "--json":
                options.json = true
            case "--start":
                options.start = try parseDay(try value(for: "--start"))
            case "--end":
                options.end = try parseDay(try value(for: "--end"))
            case "--platform":
                guard let platform = StatusPlatform(rawValue: try value(for: "--platform")) else {
                    throw CLIError.unsupportedPlatform
                }
                options.platform = platform
            default:
                throw CLIError.usage
            }
            index += 1
        }

        return options
    }

    private static func makeSelection(
        start: Date?,
        end: Date?,
        now: Date
    ) throws -> UsageSelection {
        switch (start, end) {
        case (nil, nil):
            return .today
        case (let start?, nil):
            return .custom(try UsageWindow(start: start, end: start, now: now))
        case (nil, let end?):
            return .custom(try UsageWindow(start: end, end: end, now: now))
        case (let start?, let end?):
            return .custom(try UsageWindow(start: start, end: end, now: now))
        }
    }

    private static func parseDay(_ value: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value),
              formatter.string(from: date) == value
        else {
            throw CLIError.usage
        }
        return date
    }

    private static func render(snapshot: UsageSnapshot, json: Bool) throws -> CLIExecution {
        let periodStart = formatDay(snapshot.window.start)
        let periodEnd = formatDay(snapshot.window.end)
        let dataThrough = snapshot.source.completeThrough
        let state = stateLabel(snapshot.source.status)
        let costBasis = snapshot.source.costBasis ?? "unavailable"
        let refreshedAt = formatTimestamp(snapshot.refreshedAt)

        if json {
            let payload = StatusJSON(
                version: 1,
                state: state,
                period: PeriodJSON(start: periodStart, end: periodEnd),
                dataThrough: dataThrough,
                costBasis: costBasis,
                spendUSD: snapshot.report.canDisplayEstimatedUSD
                    ? string(snapshot.metrics.estimatedSpendUSD)
                    : nil,
                requests: snapshot.metrics.requests,
                totalTokens: snapshot.metrics.totalTokens,
                refreshedAt: refreshedAt
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(payload)
            return CLIExecution(
                stdout: String(decoding: data, as: UTF8.self) + "\n",
                stderr: "",
                exitCode: 0
            )
        }

        var lines: [String] = [
            "Period: \(periodStart) to \(periodEnd)",
            "Data through: \(dataThrough ?? "unavailable")",
            "State: \(state)",
            "Cost basis: \(costBasis) (not billed cost)",
        ]
        let qualification = "period \(periodStart) to \(periodEnd); data through \(dataThrough ?? "unavailable")"
        if snapshot.report.canDisplayEstimatedUSD {
            lines.append("Estimated spend: \(displayString(snapshot.metrics.estimatedSpendUSD)) USD (\(qualification))")
        } else {
            lines.append("Estimated spend: unavailable (\(qualification))")
        }
        lines.append("Requests: \(snapshot.metrics.requests) (\(qualification))")
        lines.append("Total tokens: \(snapshot.metrics.totalTokens) (\(qualification))")
        lines.append("Refreshed at: \(refreshedAt)")

        return CLIExecution(
            stdout: lines.joined(separator: "\n") + "\n",
            stderr: "",
            exitCode: 0
        )
    }

    private static func render(
        platformSnapshot snapshot: PlatformActivitySnapshot,
        json: Bool,
        refreshedAt: Date
    ) throws -> CLIExecution {
        let periodText = periodText(snapshot.period)
        let dataThrough = platformDataThrough(snapshot)
        let state = stateLabel(snapshot.state)
        let costBasis = snapshot.costBasis.rawValue

        if json {
            let payload = PlatformStatusJSON(
                version: 1,
                platform: snapshot.platform.rawValue,
                state: state,
                period: snapshot.period.map {
                    PeriodJSON(start: formatDay($0.start), end: formatDay($0.end))
                },
                dataThrough: dataThrough,
                costBasis: costBasis,
                spendUSD: snapshot.spendUSD.map(string),
                requests: snapshot.requests,
                totalTokens: snapshot.totalTokens,
                refreshedAt: formatTimestamp(refreshedAt)
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(payload)
            return CLIExecution(
                stdout: String(decoding: data, as: UTF8.self) + "\n",
                stderr: "",
                exitCode: 0
            )
        }

        let qualification = "period \(periodText); data through \(dataThrough ?? "unavailable")"
        var lines: [String] = [
            "Platform: \(snapshot.platform.rawValue)",
            "Period: \(periodText)",
            "Data through: \(dataThrough ?? "unavailable")",
            "State: \(state)",
            "Cost basis: \(costBasis) (not billed cost)",
        ]
        if let spend = snapshot.spendUSD {
            lines.append("Spend: \(displayString(spend)) USD (\(qualification))")
        } else {
            lines.append("Spend: unavailable (\(qualification))")
        }
        if let requests = snapshot.requests {
            lines.append("Requests: \(requests) (\(qualification))")
        } else {
            lines.append("Requests: unavailable (\(qualification))")
        }
        if let totalTokens = snapshot.totalTokens {
            lines.append("Total tokens: \(totalTokens) (\(qualification))")
        } else {
            lines.append("Total tokens: unavailable (\(qualification))")
        }
        lines.append("Refreshed at: \(formatTimestamp(refreshedAt))")

        return CLIExecution(
            stdout: lines.joined(separator: "\n") + "\n",
            stderr: "",
            exitCode: 0
        )
    }

    private static func stateLabel(_ status: UsageSourceStatus) -> String {
        switch status {
        case .ready: "ready"
        case .partial: "partial"
        case .unavailable: "unavailable"
        case .running: "running"
        case .error: "error"
        case .unknown(let value): value
        }
    }

    private static func stateLabel(_ state: PlatformDataState) -> String {
        switch state {
        case .ready: "ready"
        case .partial: "partial"
        case .empty: "empty"
        case .failed: "failed"
        case .disabled: "disabled"
        }
    }

    private static func periodText(_ period: PlatformPeriod?) -> String {
        guard let period else {
            return "unavailable"
        }
        return "\(formatDay(period.start)) to \(formatDay(period.end))"
    }

    private static func platformDataThrough(_ snapshot: PlatformActivitySnapshot) -> String? {
        snapshot.coverage?.completeThrough
    }

    private static func string(_ value: Decimal) -> String {
        "\(value)"
    }

    private static func displayString(_ value: Decimal) -> String {
        formatUSDDisplayValue(value)
    }

    private static func formatDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func formatTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func safeErrorMessage(_ error: Error) -> String {
        if let cliError = error as? CLIError {
            return cliError.message
        }
        if error is UsageWindowError { return "Invalid date range" }
        return UsageEngine.message(for: error)
    }

    private enum CLIError: Error {
        case usage
        case unsupportedPlatform

        var message: String {
            switch self {
            case .usage:
                "usage: enmaas status [--json] [--start <yyyy-MM-dd>] [--end <yyyy-MM-dd>] [--platform <name>]\n" +
                    "       enmaas login --confirm-origin <https-origin> [--migrate-legacy]"
            case .unsupportedPlatform:
                "unsupported platform"
            }
        }
    }

    private struct StatusJSON: Encodable {
        let version: Int
        let state: String
        let period: PeriodJSON
        let dataThrough: String?
        let costBasis: String?
        let spendUSD: String?
        let requests: Int64
        let totalTokens: Int64
        let refreshedAt: String

        private enum CodingKeys: String, CodingKey {
            case version
            case state
            case period
            case dataThrough
            case costBasis
            case spendUSD
            case requests
            case totalTokens
            case refreshedAt
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(version, forKey: .version)
            try container.encode(state, forKey: .state)
            try container.encode(period, forKey: .period)
            if let dataThrough {
                try container.encode(dataThrough, forKey: .dataThrough)
            } else {
                try container.encodeNil(forKey: .dataThrough)
            }
            if let costBasis {
                try container.encode(costBasis, forKey: .costBasis)
            } else {
                try container.encodeNil(forKey: .costBasis)
            }
            if let spendUSD {
                try container.encode(spendUSD, forKey: .spendUSD)
            } else {
                try container.encodeNil(forKey: .spendUSD)
            }
            try container.encode(requests, forKey: .requests)
            try container.encode(totalTokens, forKey: .totalTokens)
            try container.encode(refreshedAt, forKey: .refreshedAt)
        }
    }

    private struct PeriodJSON: Encodable {
        let start: String
        let end: String
    }

    private struct PlatformStatusJSON: Encodable {
        let version: Int
        let platform: String
        let state: String
        let period: PeriodJSON?
        let dataThrough: String?
        let costBasis: String
        let spendUSD: String?
        let requests: Int64?
        let totalTokens: Int64?
        let refreshedAt: String

        private enum CodingKeys: String, CodingKey {
            case version
            case platform
            case state
            case period
            case dataThrough
            case costBasis
            case spendUSD
            case requests
            case totalTokens
            case refreshedAt
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(version, forKey: .version)
            try container.encode(platform, forKey: .platform)
            try container.encode(state, forKey: .state)
            if let period {
                try container.encode(period, forKey: .period)
            } else {
                try container.encodeNil(forKey: .period)
            }
            if let dataThrough {
                try container.encode(dataThrough, forKey: .dataThrough)
            } else {
                try container.encodeNil(forKey: .dataThrough)
            }
            try container.encode(costBasis, forKey: .costBasis)
            if let spendUSD {
                try container.encode(spendUSD, forKey: .spendUSD)
            } else {
                try container.encodeNil(forKey: .spendUSD)
            }
            if let requests {
                try container.encode(requests, forKey: .requests)
            } else {
                try container.encodeNil(forKey: .requests)
            }
            if let totalTokens {
                try container.encode(totalTokens, forKey: .totalTokens)
            } else {
                try container.encodeNil(forKey: .totalTokens)
            }
            try container.encode(refreshedAt, forKey: .refreshedAt)
        }
    }
}
