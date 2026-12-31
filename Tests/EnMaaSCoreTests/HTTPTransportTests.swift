import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import EnMaaSCore

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRequests: [URLRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        recordedRequests.append(request)
    }

    func snapshot() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        recordedRequests.removeAll()
    }
}

private final class RedirectProtocol: URLProtocol {
    static let log = RequestLog()

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.log.record(request)

        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        guard url.host == "synthetic-air.example.internal" else {
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        let redirectURL = URL(string: "https://other.example/collect")!
        let redirectResponse = HTTPURLResponse(
            url: url,
            statusCode: 302,
            httpVersion: nil,
            headerFields: ["Location": redirectURL.absoluteString]
        )!
        client?.urlProtocol(self, didReceive: redirectResponse, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct HTTPTransportTests {
    @Test func crossOriginRedirectIsRejectedWithoutForwardingAuthorization() async throws {
        RedirectProtocol.log.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectProtocol.self]
        let transport = URLSessionTransport(configuration: configuration)

        var request = URLRequest(url: URL(string: "https://synthetic-air.example.internal/api/v1/me")!)
        request.setValue("Bearer synthetic-key", forHTTPHeaderField: "Authorization")

        await #expect(throws: HTTPTransportError.redirectRejected) { try await transport.send(request) }
        let requests = RedirectProtocol.log.snapshot()
        let otherOriginRequests = requests.filter { $0.url?.host == "other.example" }

        #expect(requests.count == 1)
        #expect(otherOriginRequests.isEmpty)
        #expect(
            otherOriginRequests.allSatisfy {
                $0.value(forHTTPHeaderField: "Authorization") == nil
            }
        )
    }

    @Test func httpResponseHeadersAreCaseInsensitive() {
        let response = HTTPResponse(
            statusCode: 200,
            headers: ["Content-Type": "application/json", "RETRY-AFTER": "2"],
            body: Data()
        )

        #expect(response.statusCode == 200)
        #expect(response.headers["content-type"] == "application/json")
        #expect(response.headers["retry-after"] == "2")
    }
}

struct RealURLSessionTransportTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ENMAAS_REAL_TRANSPORT_TESTS"] == "1"))
    func realURLSessionRejectsRedirectAndUntrustedTLS() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("enmaas-urlsession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fixture = try #require(Bundle.module.url(forResource: "urlsession_loopback", withExtension: "py"))
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", fixture.path, directory.path]
        try server.run()
        defer {
            if server.isRunning { _ = kill(server.processIdentifier, SIGKILL) }
            server.waitUntilExit()
        }

        let ready = directory.appendingPathComponent("ready")
        let deadline = ContinuousClock.now + .seconds(10)
        while !FileManager.default.fileExists(atPath: ready.path), server.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let ports = try String(contentsOf: ready, encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        try #require(ports.count == 2)

        let transport = URLSessionTransport()
        var redirect = URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(ports[0])/start")))
        redirect.setValue("Bearer synthetic-key", forHTTPHeaderField: "Authorization")
        redirect.timeoutInterval = 5
        await #expect(throws: HTTPTransportError.redirectRejected) { try await transport.send(redirect) }

        var tls = URLRequest(url: try #require(URL(string: "https://127.0.0.1:\(ports[1])/start")))
        tls.setValue("Bearer synthetic-key", forHTTPHeaderField: "Authorization")
        tls.timeoutInterval = 5
        await #expect(throws: HTTPTransportError.tlsFailure) { try await transport.send(tls) }

        let requests = try String(contentsOf: directory.appendingPathComponent("requests"), encoding: .utf8)
        #expect(requests == "intended bearer=1\n")
    }
}
