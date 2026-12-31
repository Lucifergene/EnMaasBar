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
            standardInput: FileHandle.standardInput.readDataToEndOfFile()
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
        credentialStore: (any CredentialStoring)? = nil,
        reportingClient: (any AIRReporting)? = nil,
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

        let store = credentialStore ?? makeCredentialStore(environment: environment)
        do {
            switch command {
            case "login":
                return try login(options: options, standardInput: standardInput, store: store)
            case "status":
                let client = try reportingClient ?? makeAIRClient(environment: environment)
                return try await status(
                    options: Array(options),
                    store: store,
                    client: client,
                    now: now
                )
            default:
                return CLIExecution(
                    stdout: "",
                    stderr: "Error: usage: enmaas status [--json] [--start <yyyy-MM-dd>] [--end <yyyy-MM-dd>] [--platform <name>]\n",
                    exitCode: 1
                )
            }
        } catch let error as CredentialStoreError {
            let reason: String
            switch error {
            case .unsafePermissions:
                reason = "unsafe permissions"
            case .invalidValue, .unexpectedStatus:
                reason = "credentials unavailable"
            }
            return CLIExecution(
                stdout: "",
                stderr: "Credential error: \(reason)\n",
                exitCode: 2
            )
        } catch {
            return CLIExecution(
                stdout: "",
                stderr: "Fetch/decode error: \(safeErrorMessage(error))\n",
                exitCode: 1
            )
        }
    }

    private static func login(
        options: ArraySlice<String>,
        standardInput: Data,
        store: any CredentialStoring
    ) throws -> CLIExecution {
        guard options.isEmpty else {
            throw CLIError.usage
        }
        guard let rawValue = String(data: standardInput, encoding: .utf8) else {
            throw CLIError.invalidCredential
        }
        let key = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw CLIError.invalidCredential
        }

        try store.save(key)
        return CLIExecution(
            stdout: "Credential saved.\n",
            stderr: "",
            exitCode: 0
        )
    }

    private static func status(
        options: [String],
        store: any CredentialStoring,
        client: any AIRReporting,
        now: @escaping @Sendable () async -> Date
    ) async throws -> CLIExecution {
        let parsedOptions = try parseStatusOptions(options)
        guard let key = try store.load() else {
            return CLIExecution(
                stdout: "",
                stderr: "Credential error: credentials missing\n",
                exitCode: 2
            )
        }

        let currentTime = await now()
        if case .usagePlatform(let usagePlatform) = parsedOptions.platform {
            guard let platformClient = client as? PlatformActivityReporting else {
                throw CLIError.unsupportedPlatform
            }
            let snapshot = try await platformClient.platformActivity(
                key: key,
                platform: usagePlatform
            )
            return try render(
                platformSnapshot: snapshot,
                json: parsedOptions.json,
                refreshedAt: currentTime
            )
        }

        return try await enmaasStatus(
            parsedOptions: parsedOptions,
            key: key,
            client: client,
            currentTime: currentTime
        )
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

    static func makeCredentialStore(
        environment: [String: String]
    ) -> any CredentialStoring {
        if let path = environment["ENMAAS_REPORTING_KEY_FILE"], !path.isEmpty {
            return FileCredentialStore(fileURL: URL(fileURLWithPath: path))
        }
        return DefaultCredentialStore.make()
    }

    static func makeAIRClient(
        environment: [String: String],
        homeDirectory: URL? = nil
    ) throws -> AIRClient {
        AIRClient(
            transport: URLSessionTransport(),
            originConfiguration: try AIROriginResolver.resolve(
                environment: environment,
                homeDirectory: homeDirectory
            )
        )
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
        if let completeThrough = snapshot.coverage?.completeThrough {
            return completeThrough
        }
        if let period = snapshot.period {
            return formatDay(period.end)
        }
        if let lastSuccessfulSyncAt = snapshot.coverage?.lastSuccessfulSyncAt {
            return formatDay(lastSuccessfulSyncAt)
        }
        return nil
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
        if let airError = error as? AIRClientError {
            switch airError {
            case .originNotConfigured: return UsageEngine.airOriginNotConfiguredMessage
            case .unauthorized: return "Sign-in required"
            case .forbidden: return "Access denied"
            case .unexpectedStatusCode: return "Service unavailable"
            case .unexpectedResponse: return "Unexpected response"
            case .sourceUnavailable: return "Source unavailable"
            case .integerOverflow: return "Usage data overflow"
            case .mixedSourceMetadata: return "Source changed during refresh"
            }
        }
        if let originError = error as? AIROriginResolverError {
            switch originError {
            case .invalidOverride, .invalidConfiguration:
                return "AIR origin configuration is invalid"
            case .unsafeConfigurationPermissions:
                return "AIR origin config file must be owner-only"
            }
        }
        if error is UsageWindowError {
            return "Invalid date range"
        }
        return "Unexpected response"
    }

    private enum CLIError: Error {
        case usage
        case invalidCredential
        case unsupportedPlatform

        var message: String {
            switch self {
            case .usage:
                "usage: enmaas status [--json] [--start <yyyy-MM-dd>] [--end <yyyy-MM-dd>] [--platform <name>]"
            case .invalidCredential:
                "credential could not be read"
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
