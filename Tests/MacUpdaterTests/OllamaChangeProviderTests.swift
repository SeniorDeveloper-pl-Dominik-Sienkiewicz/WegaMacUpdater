import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Downloading an Ollama model again")
struct OllamaChangeProviderTests {
    private static let name = "all-minilm:22m"
    private static let old = String(repeating: "a", count: 64)
    private static let other = String(repeating: "b", count: 64)
    private static let manifest = #"{"schemaVersion":2,"config":{"digest":"sha256:c","size":7},"layers":[{"digest":"sha256:l1","size":90},{"digest":"sha256:l2","size":3}]}"#
    private static let new = SHA256.hash(data: Data(manifest.utf8)).map { String(format: "%02x", $0) }.joined()
    private static let configuration = DownloadGate.Configuration(
        largeDownloadThresholdBytes: 1, lowBatteryThreshold: 0.2, unpackedSizeMultiplier: 2, safetyMarginBytes: 50)

    private static func row(_ name: String, _ digest: String, extra: String = "") -> String {
        #"{"name":"\#(name)","size":100,"digest":"\#(digest)"\#(extra)}"#
    }

    private static func tags(_ rows: String...) -> StubOllamaHTTP {
        StubOllamaHTTP(body: #"{"models":[\#(rows.joined(separator: ","))]}"#)
    }

    private static func usualTags(_ digest: String = old, other: String = other) -> StubOllamaHTTP {
        tags(row(name, digest), row("qwen3:8b", other))
    }

    private static func set(to host: String) -> OllamaSettings {
        OllamaSettings(
            address: OllamaSettings.address(host: host).map(OllamaAddress.thisMac) ?? .elsewhere, modelsFolders: [])
    }

    private func provider(
        tags: StubOllamaHTTP = usualTags(), registry: StubOllamaHTTP = StubOllamaHTTP(body: manifest),
        stream: StubOllamaStream = StubOllamaStream(), clock: OllamaPullClock = .awake(), freeBytes: Int64? = 1_000,
        network: NetworkCondition = .unrestricted,
        settings: @escaping @Sendable () async -> OllamaSettings = { set(to: "") }
    ) -> OllamaChangeProvider {
        OllamaChangeProvider(
            settings: settings, transport: tags, registry: OllamaRegistry(transport: registry),
            pull: OllamaPull(transport: stream, clock: clock),
            conditions: { _, _ in
                OllamaChangeConditions(
                    availableBytes: freeBytes, network: network, power: .plugged, configuration: Self.configuration)
            }
        )
    }

    private func finding(_ provider: OllamaChangeProvider, name: String = name) async throws -> AIToolsChangeFinding {
        try await provider.finding(for: .update(.model(name: name)))
    }

    private func plan(_ provider: OllamaChangeProvider, name: String = name) async throws -> AIToolsChangePlan {
        guard case .ready(let plan) = try await finding(provider, name: name) else { throw CocoaError(.featureUnsupported) }
        return plan
    }

    // MARK: - The address

    @Test func theDownloadIsAskedOfTheServerItIsGiven() async throws {
        let stream = StubOllamaStream([#"{"status":"success"}"#])
        let server = try #require(URL(string: "http://127.0.0.1:4567"))

        let end = await OllamaPull(transport: stream).run(model: Self.name, at: server, expected: []) { _ in }

        #expect(end == .done)
        #expect(stream.requests.map(\.url?.absoluteString) == ["http://127.0.0.1:4567/api/pull"])
    }

    @Test(arguments: ["http://192.168.1.5:11434", "https://127.0.0.1:11434"])
    func noDownloadIsAskedOfAnotherComputer(address: String) async throws {
        let stream = StubOllamaStream([#"{"status":"success"}"#])
        let server = try #require(URL(string: address))

        let end = await OllamaPull(transport: stream).run(model: Self.name, at: server, expected: []) { _ in }

        #expect(end == .couldNotStart)
        #expect(stream.requests.isEmpty)
    }

    @Test func oneChangeStaysAtOneServer() async throws {
        let tags = Self.usualTags()
        let stream = StubOllamaStream([#"{"status":"success"}"#])
        let provider = provider(tags: tags, stream: stream, settings: { Self.set(to: ":4567") })

        let plan = try await plan(provider)
        let end = await provider.perform(plan, operation: UUID()) { _ in }
        let after = try await provider.state(after: plan)

        #expect(end == .done)
        #expect(after == AIToolsChangeState(revision: Self.old))
        #expect(tags.requests.map(\.url?.port) == [4567, 4567])
        #expect(stream.requests.map(\.url?.port) == [4567])
        #expect(!plan.evidence.contains { $0.contains("4567") || $0.contains("127.0.0.1") })
    }

    @Test(arguments: [":7654", "example.invalid", nil])
    func aServerThatChangedAfterTheApprovalGetsNoDownloadAndProvesNothing(host: String?) async throws {
        let current = Mutex(Self.set(to: ":4567"))
        let tags = Self.usualTags()
        let stream = StubOllamaStream([#"{"status":"success"}"#])
        let provider = provider(tags: tags, stream: stream, settings: { current.withLock { $0 } })
        let approved = try await plan(provider)

        current.withLock { $0 = host.map(Self.set) ?? OllamaSettings(address: .unreadable, modelsFolders: []) }
        let end = await provider.perform(approved, operation: UUID()) { _ in }
        let after = try await provider.state(after: approved)

        #expect(end == .couldNotStart)
        #expect(after == nil)
        #expect(stream.requests.isEmpty)
        #expect(tags.requests.map(\.url?.port) == [4567])
        #expect(try await finding(provider) != .ready(approved))
    }

    /// The setting moves on while the change starts; the check and the download use one read of it.
    @Test func theServerThatWasCheckedIsTheOneThatIsAsked() async throws {
        let reads = Mutex(0)
        let stream = StubOllamaStream([#"{"status":"success"}"#])
        let provider = provider(stream: stream, settings: {
            let read = reads.withLock { $0 += 1; return $0 }
            return Self.set(to: read <= 2 ? ":4567" : ":7654")
        })

        let end = await provider.perform(try await plan(provider), operation: UUID()) { _ in }

        #expect(end == .done)
        #expect(stream.requests.map(\.url?.port) == [4567])
    }

    @Test(arguments: [OllamaAddress.unreadable, .elsewhere])
    func withoutAnAddressOfThisMacNothingIsAsked(address: OllamaAddress) async throws {
        let tags = Self.usualTags()
        let provider = provider(tags: tags, settings: { OllamaSettings(address: address, modelsFolders: []) })

        #expect(try await finding(provider) == .blocked(.unreadable))
        #expect(try await provider.state(of: .model(name: Self.name)) == nil)
        #expect(tags.requests.isEmpty)
    }

    @Test func theSpaceIsJudgedByTheModelsAndFoldersOfTheSameRead() async throws {
        let folder = URL(filePath: "/Volumes/Big/models")
        let judged = Mutex<([String], [URL])>(([], []))
        let provider = OllamaChangeProvider(
            settings: { OllamaSettings(address: Self.set(to: "").address, modelsFolders: [folder]) },
            transport: Self.usualTags(), registry: OllamaRegistry(transport: StubOllamaHTTP(body: Self.manifest)),
            conditions: { models, folders in
                judged.withLock { $0 = (models.map(\.name), folders) }
                return OllamaChangeConditions(
                    availableBytes: 1_000, network: .unrestricted, power: .plugged, configuration: Self.configuration)
            })

        _ = try await plan(provider)

        #expect(judged.withLock { $0.0 } == [Self.name, "qwen3:8b"])
        #expect(judged.withLock { $0.1 } == [folder])
    }

    // MARK: - The read before a change

    @Test func aDifferentDigestInTheRegistryIsTheCandidate() async throws {
        let registry = StubOllamaHTTP(body: Self.manifest)

        let plan = try await plan(provider(registry: registry))

        #expect(plan.item == .model(name: Self.name))
        #expect(plan.method == .ollama)
        #expect(plan.installed == AIToolsChangeState(revision: Self.old))
        #expect(plan.candidate == AIToolsChangeState(revision: Self.new))
        #expect(plan.consents.isEmpty)
        #expect(plan.recovery == nil)
        #expect(plan.evidence.contains { $0.contains(Self.other) })
        let request = try #require(registry.requests.first)
        #expect(registry.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://registry.ollama.ai/v2/library/all-minilm/manifests/22m")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.docker.distribution.manifest.v2+json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test(arguments: ["", "sha256:"])
    func theSameDigestIsNothingToUpdate(prefix: String) async throws {
        #expect(try await finding(provider(tags: Self.usualTags(prefix + Self.new), freeBytes: 0)) == .nothingToUpdate)
    }

    @Test func freeSpaceAndTheOrderOfTheListDoNotChangeThePlan() async throws {
        let reversed = Self.tags(Self.row("qwen3:8b", Self.other), Self.row("b:1", Self.old), Self.row(Self.name, Self.old))
        let listed = Self.tags(Self.row(Self.name, Self.old), Self.row("b:1", Self.old), Self.row("qwen3:8b", Self.other))

        #expect(try await plan(provider(tags: listed)) == plan(provider(tags: reversed, freeBytes: 2_000)))
    }

    /// 90 + 3 + 7 bytes of layers and a margin of 50.
    @Test func exactlyEnoughSpaceAdmitsAndOneByteLessDoesNot() async throws {
        _ = try await plan(provider(freeBytes: 150))

        #expect(try await finding(provider(freeBytes: 149))
            == .blocked(.postponed([.insufficientDisk(required: 150, available: 149)])))
        #expect(try await finding(provider(freeBytes: nil)) == .blocked(.postponed([.diskSpaceUnknown])))
        #expect(try await finding(provider(network: NetworkCondition(isExpensive: true, isConstrained: false)))
            == .blocked(.postponed([.meteredNetwork])))
    }

    @Test(arguments: [
        StubOllamaHTTP(status: 500), StubOllamaHTTP(status: 401), StubOllamaHTTP(status: 302),
        StubOllamaHTTP(body: "<html>"), StubOllamaHTTP(body: #"{"config":{"digest":"c"},"layers":[]}"#),
        StubOllamaHTTP(error: URLError(.notConnectedToInternet)),
    ])
    func withoutAUsableAnswerTheCandidateIsUnknownAndNeedsConsent(registry: StubOllamaHTTP) async throws {
        let plan = try await plan(provider(registry: registry, freeBytes: nil))

        #expect(plan.candidate == nil)
        #expect(plan.consents == [.unknownTransferSize])
        #expect(registry.requests.count == 1)
    }

    @Test func aLayerWithoutASizeLeavesOnlyTheTransferUnknown() async throws {
        let body = #"{"config":{"digest":"c","size":7},"layers":[{"digest":"l"}]}"#

        let plan = try await plan(provider(registry: StubOllamaHTTP(body: body)))

        #expect(plan.candidate != nil)
        #expect(plan.consents == [.unknownTransferSize])
    }

    @Test(arguments: [
        "hf.co/team/model:Q4", "registry.invalid:5000/team/model:1", "team.invalid/model:1", "a/b/c:1", "model",
        "../model:1", "team/..:1", "model:1/../../x", "model:1?x=1", "model:1#x", "mo del:1", "http://team/model:1", "-m:1",
        "model:żółw", "model:%2e",
    ])
    func theRegistryIsNeverAskedAboutANameThatIsNotPlainlyItsOwn(name: String) async throws {
        let registry = StubOllamaHTTP(body: Self.manifest)

        let plan = try await plan(provider(tags: Self.tags(Self.row(name, Self.old)), registry: registry), name: name)

        #expect(registry.requests.isEmpty)
        #expect(plan.candidate == nil)
        #expect(plan.consents == [.unknownTransferSize])
    }

    @Test func aModelOfANamespaceIsAskedForThere() {
        #expect(OllamaRegistry.manifestURL(of: "team/model:7b-q4_K.M")?.absoluteString
            == "https://registry.ollama.ai/v2/team/model/manifests/7b-q4_K.M")
    }

    @Test func aModelThatCannotBeDownloadedAgainIsBlockedWithoutAskingTheRegistry() async throws {
        let registry = StubOllamaHTTP(body: Self.manifest)
        let cases: [(StubOllamaHTTP, AIToolsChangeBlock)] = [
            (StubOllamaHTTP(error: URLError(.cannotConnectToHost)), .serverNotRunning),
            (StubOllamaHTTP(status: 500), .unreadable),
            (Self.tags(), .itemMissing),
            (Self.tags(#"{"size":1}"#), .unreadable),
            (Self.tags(Self.row(Self.name, "short")), .unreadable),
            (Self.tags(Self.row(Self.name, Self.old, extra: #","remote_model":"m""#)), .cloudModel),
            (Self.tags(Self.row(Self.name, Self.old, extra: #","details":{"parent_model":"base:1"}"#)), .ownVariant),
        ]
        for (tags, block) in cases {
            #expect(try await finding(provider(tags: tags, registry: registry)) == .blocked(block))
        }
        #expect(registry.requests.isEmpty)
    }

    @Test func aTagTheRegistryNoLongerHasIsGone() async throws {
        #expect(try await finding(provider(registry: StubOllamaHTTP(status: 404))) == .blocked(.sourceGone))
    }

    @Test(arguments: [AIToolsChangeTarget.undo(UUID()), .update(.uvTool(name: "ruff"))])
    func onlyAModelIsChanged(target: AIToolsChangeTarget) async throws {
        #expect(try await provider().finding(for: target) == .blocked(.notSupported))
    }

    @Test func aStoppedReadGivesNoFinding() async {
        let stopped = provider(registry: StubOllamaHTTP(error: URLError(.cancelled)))

        await #expect(throws: CancellationError.self) { try await finding(stopped) }
    }

    // MARK: - The change

    private func perform(
        _ stream: StubOllamaStream, clock: OllamaPullClock = .awake(),
        progress: @escaping @Sendable (AIToolsTransferProgress) -> Void = { _ in }
    ) async throws -> AIToolsChangeCommandEnd {
        let provider = provider(stream: stream, clock: clock)
        return await provider.perform(try await plan(provider), operation: UUID(), progress: progress)
    }

    @Test func asksTheLocalServerOnceForTheSameTag() async throws {
        let stream = StubOllamaStream(OllamaPullLines.firstDownload)

        #expect(try await perform(stream) == .done)

        let request = try #require(stream.requests.first)
        #expect(stream.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/pull")
        let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: AnyHashable]
        #expect(body == ["model": Self.name, "stream": true])
    }

    @Test func progressIsMeasuredAgainstTheApprovedManifest() async throws {
        let seen = Mutex<[AIToolsTransferProgress]>([])
        let stream = StubOllamaStream([
            #"{"status":"pulling l1","digest":"sha256:l1","total":90,"completed":45}"#, #"{"status":"success"}"#,
        ])

        _ = try await perform(stream) { change in seen.withLock { $0.append(change) } }

        #expect(seen.withLock { $0 } == [.init(completedBytes: 45, totalBytes: 100)])
    }

    @Test(arguments: [
        (StubOllamaStream(["{\"status\":\"pulling manifest\"}"]), AIToolsChangeCommandEnd.connectionLost),
        (StubOllamaStream(error: URLError(.networkConnectionLost)), .connectionLost),
        (StubOllamaStream(error: URLError(.cannotConnectToHost)), .couldNotStart),
        (StubOllamaStream(error: OllamaPullConnection.Failure.lineTooLong), .unexpectedAnswer),
        (StubOllamaStream([OllamaPullLines.signedError]), .failed),
        (StubOllamaStream(["<html>"]), .unexpectedAnswer),
        (StubOllamaStream(status: 400), .failed),
        (StubOllamaStream(status: 500), .failed),
        (StubOllamaStream(status: 302), .unexpectedAnswer),
    ])
    func everyOtherEndIsNamedAndNothingIsSentAgain(stream: StubOllamaStream, end: AIToolsChangeCommandEnd) async throws {
        #expect(try await perform(stream) == end)
        #expect(stream.requests.count == 1)
    }

    @Test(arguments: [
        ([], 120),
        ([(1, #"{"status":"pulling a","digest":"a","total":9,"completed":4}"#),
          (100, #"{"status":"pulling a","digest":"a","total":9,"completed":4}"#),
          (200, #"{"status":"pulling a","digest":"a","total":9,"completed":4}"#),
          (290, #"{"status":"pulling a","digest":"a","total":9,"completed":4}"#)], 301),
        ([(1, #"{"status":"pulling a","digest":"a","total":40000000000,"completed":40000000000}"#),
          (2, #"{"status":"verifying sha256 digest"}"#)], 802),
    ] as [([(Int, String)], Int)])
    func aServerThatStandsStillIsGivenUp(lines: [(Int, String)], seconds: Int) async throws {
        let clock = StubOllamaClock()
        let stream = StubOllamaStream(hangsAfterLines: true, clock: clock, timedLines: lines)
        // The layers of the manifest would only add to the last one.
        let provider = provider(registry: StubOllamaHTTP(status: 500), stream: stream, clock: clock.clock)

        let end = await provider.perform(try await plan(provider), operation: UUID()) { _ in }

        #expect(end == .tooLong)
        #expect(clock.now == .seconds(seconds))
        #expect(stream.requests.count == 1)
    }

    @Test func cancellingStopsTheDownload() async throws {
        let clock = StubOllamaClock()
        let stream = StubOllamaStream(hangsAfterLines: true, clock: clock, opensClock: false)
        let provider = provider(stream: stream, clock: clock.clock)
        let plan = try await plan(provider)

        let change = Task { await provider.perform(plan, operation: UUID()) { _ in } }
        await stream.waitUntilHanging()
        change.cancel()

        #expect(await change.value == .stopped)
        #expect(stream.requests.count == 1)
    }

    @Test func aPlanOfAnotherKindSendsNothing() async {
        let stream = StubOllamaStream()
        let plan = AIToolsChangePlan(
            target: .update(.uvTool(name: "ruff")), item: .uvTool(name: "ruff"), method: .uv,
            installed: AIToolsChangeState(version: "1"), candidate: nil)

        #expect(await provider(stream: stream).perform(plan, operation: UUID()) { _ in } == .couldNotStart)
        #expect(stream.requests.isEmpty)
    }

    // MARK: - The read after the change

    @Test(arguments: [(old, AIToolsOperationOutcome.unchanged), (new, .updated), (String(repeating: "d", count: 64), .otherTarget)])
    func afterABreakOnlyTheDigestDecides(digest: String, outcome: AIToolsOperationOutcome) async throws {
        let stream = StubOllamaStream([OllamaPullLines.firstDownload[0]], error: URLError(.networkConnectionLost))
        let before = provider(stream: stream)
        let plan = try await plan(before)
        #expect(await before.perform(plan, operation: UUID()) { _ in } == .connectionLost)

        let state = try await provider(tags: Self.usualTags(digest)).state(after: plan)

        #expect(AIToolsOperationOutcome.proven(by: state, previous: plan.installed, candidate: plan.candidate) == outcome)
        #expect(stream.requests.count == 1)
    }

    @Test func nothingIsClaimedWithoutAnAnswerOrWhenAnotherModelChanged() async throws {
        let plan = try await plan(provider())
        let unproven = [
            StubOllamaHTTP(error: URLError(.cannotConnectToHost)),
            StubOllamaHTTP(status: 500),
            Self.usualTags(Self.new, other: Self.old),
            Self.tags(Self.row(Self.name, Self.new)),
            Self.tags(Self.row("qwen3:8b", Self.other)),
        ]
        for tags in unproven {
            #expect(try await provider(tags: tags).state(after: plan) == nil)
            #expect(tags.requests.count == 1)
        }
    }

    @Test func aModelAddedMeanwhileDoesNotHideTheResult() async throws {
        let plan = try await plan(provider())
        let tags = Self.tags(Self.row("new:1", Self.old), Self.row("qwen3:8b", Self.other), Self.row(Self.name, Self.new))

        #expect(try await provider(tags: tags).state(after: plan) == AIToolsChangeState(revision: Self.new))
    }

    @Test func anInterruptedChangeIsReadByItsTagAlone() async throws {
        #expect(try await provider().state(of: .model(name: Self.name)) == AIToolsChangeState(revision: Self.old))
        #expect(try await provider().state(of: .model(name: "gone:1")) == nil)
        #expect(try await provider().state(of: .uvTool(name: Self.name)) == nil)
    }
}

// MARK: - Doubles

final class StubOllamaHTTP: HTTPTransport, CustomTestStringConvertible {
    private let status: Int
    private let body: String
    private let error: (any Error)?
    private let sent = Mutex<[URLRequest]>([])

    var requests: [URLRequest] { sent.withLock { $0 } }
    var testDescription: String { error.map { "\($0)" } ?? "\(status) \(body.prefix(30))" }

    init(status: Int = 200, body: String = "", error: (any Error)? = nil) {
        self.status = status
        self.body = body
        self.error = error
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        sent.withLock { $0.append(request) }
        if let error { throw error }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badURL) }
        return (Data(body.utf8), response)
    }
}

/// Gives its lines at their time and then ends, fails or hangs until it is cancelled.
final class StubOllamaStream: OllamaPullTransport {
    private let lines: [(second: Int?, text: String)]
    private let status: Int
    private let error: (any Error)?
    private let hangs: Bool
    private let clock: StubOllamaClock?
    private let opensClock: Bool
    private let sent = Mutex<[URLRequest]>([])
    private let hanging = AsyncStream.makeStream(of: Void.self)

    var requests: [URLRequest] { sent.withLock { $0 } }

    init(_ lines: [String] = [], status: Int = 200, error: (any Error)? = nil) {
        self.lines = lines.map { (nil, $0) }
        self.status = status
        self.error = error
        (hangs, clock, opensClock) = (false, nil, false)
    }

    init(hangsAfterLines: Bool, clock: StubOllamaClock, opensClock: Bool = true, timedLines: [(Int, String)] = []) {
        lines = timedLines.map { ($0.0, $0.1) }
        (status, error) = (200, nil)
        (hangs, self.clock, self.opensClock) = (hangsAfterLines, clock, opensClock)
    }

    func waitUntilHanging() async {
        for await _ in hanging.stream {}
    }

    func stream(_ request: URLRequest, onLine: (Data) -> Bool) async throws -> Int {
        sent.withLock { $0.append(request) }
        for line in lines {
            line.second.map { clock?.advance(to: .seconds($0)) }
            guard onLine(Data(line.text.utf8)) else { return status }
        }
        if let error { throw error }
        guard hangs else { return status }
        if opensClock { clock?.open() }
        hanging.continuation.finish()
        // Ends only by cancelling.
        try await Task.sleep(for: .seconds(3_600))
        return status
    }
}

/// Its time moves only with the lines, and by itself once the server has gone silent.
final class StubOllamaClock: Sendable {
    private let time = Mutex(Duration.zero)
    private let gate = AsyncStream.makeStream(of: Void.self)

    var now: Duration { time.withLock { $0 } }

    var clock: OllamaPullClock {
        OllamaPullClock(now: { self.now }, sleep: { duration in
            let end = self.now + duration
            for await _ in self.gate.stream {}
            try Task.checkCancellation()
            self.advance(to: end)
        })
    }

    func advance(to moment: Duration) {
        time.withLock { $0 = max($0, moment) }
    }

    func open() {
        gate.continuation.finish()
    }
}
