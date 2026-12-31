import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import Testing

private final class CLIProcessTestMarker: NSObject {}

struct CLIProcessTests {
    @Test(arguments: [
        ["status"], [], ["--help"], ["login", "--invalid"],
        ["login", "--confirm-origin", "https://different.example.test"],
    ])
    func commandsOtherThanValidLoginExitWithStdinOpen(_ arguments: [String]) async throws {
        let (process, input, _) = try startCLI(arguments: arguments)
        defer { stopCLI(process, input: input) }
        try await expectExit(process)
    }

    @Test func validLoginRejectsOversizedCredentialWithoutWaitingForEOF() async throws {
        let origin = "https://approved.example.test"
        let (process, input, errors) = try startCLI(
            arguments: ["login", "--confirm-origin", origin], origin: origin
        )
        defer { stopCLI(process, input: input) }

        try input.fileHandleForWriting.write(contentsOf: Data(repeating: 120, count: 4097))
        try await expectExit(process)
        guard !process.isRunning else { return }
        #expect(process.terminationStatus == 2)
        let stderr = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(stderr == "Credential error: credential is invalid\n")
    }

    private func startCLI(
        arguments: [String], origin: String = "https://air-reporting.example.internal"
    ) throws -> (Process, Pipe, Pipe) {
        #if os(macOS)
        var directory = Bundle(for: CLIProcessTestMarker.self).bundleURL.deletingLastPathComponent()
        #else
        var directory = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        #endif
        while !FileManager.default.isExecutableFile(atPath: directory.appendingPathComponent("enmaas").path),
              directory.path != "/" {
            directory.deleteLastPathComponent()
        }
        let cli = directory.appendingPathComponent("enmaas")
        try #require(FileManager.default.isExecutableFile(atPath: cli.path))

        let process = Process()
        let input = Pipe()
        let errors = Pipe()
        process.executableURL = cli
        process.arguments = arguments
        process.environment = [
            "ENMAAS_AIR_ORIGIN": origin,
            "ENMAAS_REPORTING_KEY_FILE": "/nonexistent/enmaas-test-key",
        ]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        return (process, input, errors)
    }

    private func expectExit(_ process: Process) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while process.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!process.isRunning)
    }

    private func stopCLI(_ process: Process, input: Pipe) {
        if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
        input.fileHandleForWriting.closeFile()
        process.waitUntilExit()
    }
}
