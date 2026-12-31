import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

@MainActor
struct ConnectionModelTests {
    private let origin = URL(string: "https://approved-air.example.test")!

    @Test func launchDistinguishesMissingInvalidLegacyMismatchedAndDenied() async throws {
        let store = ConnectionStore(state: .missing)
        let transport = ConnectionTransport()
        #expect(await makeModel(store, transport, configured: nil).assessLaunch() == .unavailable(.missingConfiguration))
        #expect(await makeModel(store, transport, configured: "invalid").assessLaunch() ==
            .unavailable(.invalidConfiguration(.invalidOverride)))
        #expect(await makeModel(store, transport).assessLaunch() == .unavailable(.missingCredential))
        store.setState(.legacy)
        let legacy = makeModel(store, transport)
        let candidate = try #require(await legacy.candidate())
        #expect(await legacy.assessLaunch() == .legacyCredential(candidate))
        store.setState(.mismatchedOrigin)
        #expect(await makeModel(store, transport).assessLaunch() == .unavailable(.originMismatch))
        store.failReads(.keychainAccessDenied)
        #expect(await makeModel(store, transport).assessLaunch() == .unavailable(.keychainAccessDenied))
        #expect(await transport.requestCount == 0)
    }

    @Test(arguments: [AIRConnectionIssue.unauthorized, .forbidden, .networkUnavailable, .serviceUnavailable])
    func testConnectionDistinguishesAuthorizationAndOutage(failure: AIRConnectionIssue) async throws {
        let store = ConnectionStore(state: .bound("synthetic-old"))
        let transport = ConnectionTransport(failure: failure)
        let model = makeModel(store, transport)
        let candidate = try #require(await model.candidate())
        #expect(await model.assessLaunch() == .ready(candidate))
        #expect(await model.test() == .failed(failure))
        #expect(await transport.requestCount == 1)
        if failure == .unauthorized || failure == .forbidden {
            #expect(model.status == .unavailable(failure))
        } else {
            #expect(model.status == .ready(candidate))
        }
        #expect(store.boundKey == "synthetic-old")
    }

    @Test func concurrentRemovalIsRejectedWhileReplacementVerifies() async throws {
        let store = ConnectionStore(state: .bound("synthetic-old"))
        let gate = ConnectionGate()
        let transport = ConnectionTransport(gate: gate, failure: .unauthorized)
        let model = makeModel(store, transport)
        _ = await model.assessLaunch()
        async let replacement = model.connect("synthetic-new", confirmedOrigin: origin)
        await gate.waitForRequest()
        #expect(model.operation == .connecting)
        #expect(await model.remove() == .failed(.busy))
        #expect(store.boundKey == "synthetic-old")
        await gate.release()
        #expect(await replacement == .failed(.unauthorized))
        #expect(store.boundKey == "synthetic-old")
    }

    @Test func cancellingCandidatePreservesExistingConnection() async throws {
        let store = ConnectionStore(state: .bound("synthetic-old"))
        let gate = ConnectionGate()
        let transport = ConnectionTransport(gate: gate)
        let model = makeModel(store, transport)
        let candidate = try #require(await model.candidate())
        _ = await model.assessLaunch()
        async let replacement = model.connect("synthetic-new", confirmedOrigin: origin)
        await gate.waitForRequest()
        model.cancel()
        await gate.release()
        #expect(await replacement == .cancelled)
        #expect(model.status == .ready(candidate))
        #expect(store.boundKey == "synthetic-old")
    }

    @Test func savedKeyWithDeniedRereadIsRetainedAndRequiresAccess() async throws {
        let store = ConnectionStore(state: .bound("synthetic-old"))
        store.denyReadAfterSave()
        let transport = ConnectionTransport()
        let model = makeModel(store, transport)
        _ = await model.assessLaunch()
        #expect(await model.connect("synthetic-new", confirmedOrigin: origin) == .savedAccessNeeded(.keychainAccessDenied))
        #expect(model.status == .savedAccessNeeded(.keychainAccessDenied))
        #expect(model.result?.message == "Saved, Keychain access needed.")
        #expect(store.boundKey == "synthetic-new")
        #expect(await transport.requestCount == 1)
        #expect(await model.assessLaunch() == .savedAccessNeeded(.keychainAccessDenied))
        #expect(await model.test() == .savedAccessNeeded(.keychainAccessDenied))
        #expect(await transport.requestCount == 1)
        store.failReads(nil)
        let candidate = try #require(await model.candidate())
        #expect(await model.test() == .verified)
        #expect(model.status == .ready(candidate))
        #expect(store.boundKey == "synthetic-new")
    }

    @Test func failedSavePreservesBoundKeyAndReadyStatus() async throws {
        let store = ConnectionStore(state: .bound("synthetic-old"))
        store.failSave(.keychainAccessDenied)
        let model = makeModel(store, ConnectionTransport())
        let candidate = try #require(await model.candidate())
        _ = await model.assessLaunch()

        #expect(await model.connect("synthetic-new", confirmedOrigin: origin) == .failed(.keychainAccessDenied))
        #expect(store.boundKey == "synthetic-old")
        #expect(model.status == .ready(candidate))
    }

    @Test func successfulCommitReleasesMutationBeforeTheFirstUsageRequestFinishes() async throws {
        let store = ConnectionStore(state: .missing)
        let gate = ConnectionGate()
        let transport = ConnectionTransport(gate: gate, gateOnRequest: 2)
        let model = makeModel(store, transport)

        async let result = model.connect("synthetic-new", confirmedOrigin: origin)
        await gate.waitForRequest()
        #expect(model.operation == nil)
        #expect(store.boundKey == "synthetic-new")
        let removed = await model.remove()
        await gate.release()
        #expect(removed == .removed)
        #expect(await result == .saved)
        #expect(store.boundKey == nil)
    }

    private func makeModel(
        _ store: ConnectionStore, _ transport: ConnectionTransport,
        configured: String? = "https://approved-air.example.test"
    ) -> ConnectionModel {
        let connection = AIRConnection(store: store, transport: transport) {
            if let configured {
                try AIROriginResolver.resolve(environment: ["ENMAAS_AIR_ORIGIN": configured])
            } else {
                .placeholder
            }
        }
        return ConnectionModel(engine: UsageEngine(connection: connection))
    }
}

private final class ConnectionStore: OriginCredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var state: StoredAIRCredential
    private var readError: CredentialStoreError?
    private var saveError: CredentialStoreError?
    private var denyAfterSave = false

    init(state: StoredAIRCredential) { self.state = state }

    var boundKey: String? {
        lock.withLock {
            if case .bound(let value) = state { return value }
            return nil
        }
    }

    func setState(_ value: StoredAIRCredential) { lock.withLock { state = value } }
    func failReads(_ error: CredentialStoreError?) { lock.withLock { readError = error } }
    func failSave(_ error: CredentialStoreError) { lock.withLock { saveError = error } }
    func denyReadAfterSave() { lock.withLock { denyAfterSave = true } }

    func credentialState(for origin: URL) throws -> StoredAIRCredential {
        try lock.withLock {
            if let readError { throw readError }
            return state
        }
    }

    func save(_ key: String, for origin: URL) throws {
        try lock.withLock {
            if let saveError { throw saveError }
            state = .bound(key)
            if denyAfterSave { readError = .keychainAccessDenied }
        }
    }

    func remove(for origin: URL) { setState(.missing) }
    func load() -> String? { "synthetic-legacy" }
    func save(_ key: String) { setState(.legacy) }
    func remove() {}
}

private actor ConnectionTransport: HTTPTransport {
    let gate: ConnectionGate?
    let failure: AIRConnectionIssue?
    let gateOnRequest: Int
    private(set) var requestCount = 0

    init(gate: ConnectionGate? = nil, failure: AIRConnectionIssue? = nil, gateOnRequest: Int = 1) {
        self.gate = gate
        self.failure = failure
        self.gateOnRequest = gateOnRequest
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requestCount += 1
        if requestCount == gateOnRequest { await gate?.receive() }
        switch failure {
        case .unauthorized: return HTTPResponse(statusCode: 401, headers: [:], body: Data())
        case .forbidden: return HTTPResponse(statusCode: 403, headers: [:], body: Data())
        case .networkUnavailable: throw HTTPTransportError.networkUnavailable
        case .serviceUnavailable: throw AIRClientError.unexpectedStatusCode(503)
        default:
            return HTTPResponse(
                statusCode: 200, headers: ["Content-Type": "application/json"],
                body: Data(#"{"username":"synthetic","applied_role":"ic"}"#.utf8)
            )
        }
    }
}

private actor ConnectionGate {
    private var started = false
    private var released = false
    private var observer: CheckedContinuation<Void, Never>?
    private var sender: CheckedContinuation<Void, Never>?

    func waitForRequest() async {
        if !started { await withCheckedContinuation { observer = $0 } }
    }

    func receive() async {
        started = true
        observer?.resume()
        observer = nil
        if !released { await withCheckedContinuation { sender = $0 } }
    }

    func release() {
        released = true
        sender?.resume()
        sender = nil
    }
}
