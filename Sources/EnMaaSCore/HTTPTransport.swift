import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        var normalizedHeaders: [String: String] = [:]
        for (key, value) in headers {
            normalizedHeaders[key.lowercased()] = value
        }
        self.headers = normalizedHeaders
        self.body = body
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

public enum HTTPTransportError: Error, Equatable, Sendable {
    case redirectRejected
    case invalidResponse
    case tlsFailure
    case transientNetwork
    case networkUnavailable
}

public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        session = URLSession(
            configuration: configuration,
            delegate: RedirectRejector(),
            delegateQueue: nil
        )
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            try Task.checkCancellation()
            #if canImport(FoundationNetworking)
            // FoundationNetworking in Swift 6.2 reports some libcurl TLS failures as .unknown.
            if error.code == .unknown, let reason = error.errorUserInfo[NSLocalizedDescriptionKey] as? String {
                let detail = reason.lowercased()
                if detail.hasPrefix("ssl certificate problem:") ||
                    detail.hasPrefix("ssl peer certificate") || detail.hasPrefix("ssl connect error") ||
                    detail.hasPrefix("tls handshake") {
                    throw HTTPTransportError.tlsFailure
                }
            }
            #endif
            switch error.code {
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
                 .clientCertificateRejected, .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
                throw HTTPTransportError.tlsFailure
            case .timedOut, .networkConnectionLost, .cannotConnectToHost:
                throw HTTPTransportError.transientNetwork
            default:
                throw HTTPTransportError.networkUnavailable
            }
        }

        guard let httpURLResponse = response as? HTTPURLResponse else {
            throw HTTPTransportError.invalidResponse
        }

        if (300..<400).contains(httpURLResponse.statusCode) {
            throw HTTPTransportError.redirectRejected
        }
        var headers: [String: String] = [:]
        for (key, value) in httpURLResponse.allHeaderFields {
            headers[String(describing: key)] = String(describing: value)
        }

        return HTTPResponse(
            statusCode: httpURLResponse.statusCode,
            headers: headers,
            body: data
        )
    }
}

private final class RedirectRejector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
