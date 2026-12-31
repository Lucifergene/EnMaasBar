import Foundation

private struct Rows<Row: Decodable>: Decodable {
    let data: [Row]
}

struct DiagnosticTransport: HTTPTransport {
    let underlying = URLSessionTransport()

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let path = request.url?.path ?? "unknown"
        do {
            let response = try await underlying.send(request)
            print("path=\(path) http=\(response.statusCode)")
            if (200..<300).contains(response.statusCode) {
                switch path {
                case "/api/v1/me": diagnose(AIRIdentity.self, response.body)
                case "/api/v1/ai/enmaas/my-activity": diagnose(PersonalUsageResponse.self, response.body)
                case "/api/v1/ai/enmaas/models": diagnose(Rows<ModelUsageRow>.self, response.body)
                case "/api/v1/ai/enmaas/providers": diagnose(Rows<ProviderUsageRow>.self, response.body)
                case "/api/v1/ai/enmaas/daily": diagnose(Rows<DailyUsageRow>.self, response.body)
                default: break
                }
            }
            return response
        } catch {
            print("path=\(path) transport=\(type(of: error)) code=\((error as NSError).code)")
            throw error
        }
    }

    private func diagnose<T: Decodable>(_ type: T.Type, _ data: Data) {
        func report(_ kind: String, _ path: [any CodingKey]) {
            print("decode=\(kind) coding_path=\(path.map { $0.intValue == nil ? $0.stringValue : "[]" }.joined(separator: "."))")
        }
        do {
            _ = try JSONDecoder().decode(type, from: data)
            print("decode=ok")
        } catch DecodingError.keyNotFound(let key, let context) {
            report("missing_key", context.codingPath + [key])
        } catch DecodingError.typeMismatch(_, let context) {
            report("type_mismatch", context.codingPath)
        } catch DecodingError.valueNotFound(_, let context) {
            report("null_value", context.codingPath)
        } catch DecodingError.dataCorrupted(let context) {
            report("invalid_data", context.codingPath)
        } catch {
            print("decode=other_failure")
        }
    }
}

@main struct LiveReportingSmoke {
    static func loadReportingKey() -> String {
        let rawPath = ProcessInfo.processInfo.environment["ENMAAS_REPORTING_KEY_FILE"]
            ?? NSHomeDirectory() + "/.config/enmaas-menubar/reporting-key"
        let path = (rawPath as NSString).expandingTildeInPath

        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            print("reporting key file missing at \(path)")
            exit(2)
        }

        guard let key = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty
        else {
            print("reporting key file missing at \(path)")
            exit(2)
        }
        return key
    }

    static func main() async {
        let key = loadReportingKey()
        let client: AIRClient
        do {
            client = AIRClient(
                transport: DiagnosticTransport(),
                originConfiguration: try AIROriginResolver.resolve()
            )
        } catch {
            print("origin configuration error: \(error)")
            exit(1)
        }
        var failed = false
        for (label, range) in [("default", UsageSelection.maxWindow), ("recent", UsageSelection.last7Days)] {
            do {
                _ = try await client.snapshot(key: key, selection: range, now: Date())
                print("range=\(label) result=ok")
            } catch let error as AIRClientError {
                print("range=\(label) result=\(error)")
                failed = true
            } catch {
                print("range=\(label) result=\(type(of: error))")
                failed = true
            }
        }
        exit(failed ? 1 : 0)
    }
}
