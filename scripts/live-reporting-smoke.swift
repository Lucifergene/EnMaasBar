import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main struct LiveReportingSmoke {
    static func main() async {
        let rawPath = ProcessInfo.processInfo.environment["ENMAAS_REPORTING_KEY_FILE"]
            ?? NSHomeDirectory() + "/.config/enmaas-menubar/reporting-key"
        let path = (rawPath as NSString).expandingTildeInPath
        let connection = AIRConnection(store: FileCredentialStore(fileURL: URL(fileURLWithPath: path)))
        let session: (client: AIRClient, key: String)
        do {
            guard let bound = try connection.session() else {
                print("result=credential_missing")
                exit(2)
            }
            session = bound
        } catch {
            print("result=\(AIRConnection.diagnosticCode(for: error))")
            exit(2)
        }

        var failed = false
        for (label, range) in [("default", UsageSelection.maxWindow), ("recent", UsageSelection.last7Days)] {
            do {
                _ = try await session.client.snapshot(key: session.key, selection: range, now: Date())
                print("range=\(label) result=ok")
            } catch {
                print("range=\(label) result=\(AIRConnection.diagnosticCode(for: error))")
                failed = true
            }
        }
        exit(failed ? 1 : 0)
    }
}
