import Foundation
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

        let response = try await transport.send(request)
        let requests = RedirectProtocol.log.snapshot()
        let otherOriginRequests = requests.filter { $0.url?.host == "other.example" }

        #expect(response.statusCode == 302)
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
