import Foundation
import Synchronization
import Testing
@testable import MacUpdaterCore

@Suite("Where Ollama is set to answer and keep its models")
struct OllamaSettingsTests {
    private let home = URL(filePath: "/Users/sample", directoryHint: .isDirectory)

    @Test(arguments: [
        ("", "http://127.0.0.1:11434"),
        ("127.0.0.1", "http://127.0.0.1:11434"),
        ("127.0.0.1:11500", "http://127.0.0.1:11500"),
        (":11500", "http://127.0.0.1:11500"),
        ("LocalHost:11500", "http://127.0.0.1:11500"),
        ("0.0.0.0", "http://127.0.0.1:11434"),
        ("0.0.0.0:11500", "http://127.0.0.1:11500"),
        ("http://127.0.0.1", "http://127.0.0.1:80"),
        ("http://127.0.0.1:11500/", "http://127.0.0.1:11500"),
        ("127.0.0.1:70000", "http://127.0.0.1:11434"),
        ("127.0.0.1:port", "http://127.0.0.1:11434"),
        ("::1", "http://[::1]:11434"),
        ("[::1]", "http://[::1]:11434"),
        ("[::1]:11500", "http://[::1]:11500"),
        ("[::]:11500", "http://[::1]:11500"),
    ])
    func anAddressOfThisMacIsReadTheWayOllamaReadsIt(setting: String, address: String) {
        #expect(OllamaSettings.address(host: setting)?.absoluteString == address)
    }

    @Test(arguments: [
        "192.168.1.10", "192.168.1.10:11434", "example.invalid", "127.0.0.1.example.invalid:11434", "ollama.com",
        "user@127.0.0.1:11434", "127.0.0.1@example.invalid", "https://127.0.0.1:11434", "ftp://127.0.0.1",
        "http://127.0.0.1:11434/proxy", "[fe80::1]:11434", "[::ffff:192.168.1.10]:11434", "[2001:db8::1]",
    ])
    func anyOtherAddressIsRefused(setting: String) {
        #expect(OllamaSettings.address(host: setting) == nil)
    }

    @Test func launchdIsAskedWithoutLeavingATrace() async {
        let runner = StubLaunchd(["OLLAMA_HOST": " \"127.0.0.1:11500\"\n", "OLLAMA_MODELS": "/Volumes/Big/models\n"])

        let settings = await OllamaSettings.read(home: home, environment: [:], runner: runner)

        #expect(settings.address == server(11500))
        #expect(Set(settings.modelsFolders.map(\.path)) == ["/Volumes/Big/models", "/Users/sample/.ollama/models"])
        for request in runner.requests {
            #expect(request.executableURL.path == "/bin/launchctl")
            #expect(request.arguments.first == "getenv")
            #expect(request.outputLogging == .suppressed)
            #expect(request.standardInput == .nullDevice)
            #expect(!request.inheritParentEnvironment && request.environment.isEmpty)
        }
    }

    @Test func whatLaunchdHasNowWinsOverWhatWegaInherited() async {
        let inherited = ["OLLAMA_HOST": "127.0.0.1:2", "OLLAMA_MODELS": "/Volumes/A"]
        let current = StubLaunchd(["OLLAMA_HOST": "127.0.0.1:1", "OLLAMA_MODELS": "/Volumes/B"])

        let both = await OllamaSettings.read(home: home, environment: inherited, runner: current)
        let inheritedOnly = await OllamaSettings.read(home: home, environment: inherited, runner: StubLaunchd([:]))

        #expect(both.address == server(1))
        #expect(Set(both.modelsFolders.map(\.path)) == ["/Volumes/B", "/Users/sample/.ollama/models"])
        #expect(inheritedOnly.address == server(2))
        #expect(Set(inheritedOnly.modelsFolders.map(\.path)) == ["/Volumes/A", "/Users/sample/.ollama/models"])
    }

    @Test func aSettingThatCouldNotBeReadIsNotTakenForAMissingOne() async {
        let inherited = ["OLLAMA_HOST": "127.0.0.1:2", "OLLAMA_MODELS": "/Volumes/A"]

        for runner in [StubLaunchd([:], exitCode: 1), StubLaunchd([:], error: CocoaError(.featureUnsupported))] {
            let settings = await OllamaSettings.read(home: home, environment: inherited, runner: runner)

            #expect(settings == OllamaSettings(address: .unreadable, modelsFolders: []))
        }
    }

    @Test func anAddressElsewhereInLaunchdIsNotReplacedByTheUsualOne() async {
        let settings = await OllamaSettings.read(
            home: home, environment: [:], runner: StubLaunchd(["OLLAMA_HOST": "example.invalid:11434"]))

        #expect(settings.address == .elsewhere)
    }

    @Test func withoutSettingsTheDocumentedPlacesRemain() async {
        let settings = await OllamaSettings.read(
            home: home, environment: ["OLLAMA_MODELS": "relative/models"], runner: StubLaunchd([:]))

        #expect(settings.address == server(11434))
        #expect(settings.modelsFolders.map(\.path) == ["/Users/sample/.ollama/models"])
    }

    private func server(_ port: Int) -> OllamaAddress? {
        URL(string: "http://127.0.0.1:\(port)").map(OllamaAddress.thisMac)
    }
}

private final class StubLaunchd: ProcessRunning {
    private let values: [String: String]
    private let exitCode: Int32
    private let error: (any Error)?
    private let sent = Mutex<[ProcessRequest]>([])

    var requests: [ProcessRequest] { sent.withLock { $0 } }

    init(_ values: [String: String], exitCode: Int32 = 0, error: (any Error)? = nil) {
        self.values = values
        self.exitCode = exitCode
        self.error = error
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        sent.withLock { $0.append(request) }
        if let error { throw error }
        return ProcessResult(exitCode: exitCode, stdout: values[request.arguments.last ?? ""] ?? "", stderr: "")
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}
