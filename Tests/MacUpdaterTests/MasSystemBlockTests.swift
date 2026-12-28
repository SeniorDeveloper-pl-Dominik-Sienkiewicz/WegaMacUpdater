import Foundation
import Synchronization
import Testing

@testable import MacUpdaterCore

/// macOS 27.4 lets only programs signed by Apple reach the App Store's download service, and `mas`
/// up to 7.0.0 then waits for an answer forever (mas-cli/mas#1375). Each such update used to hold
/// the run for the whole 900-second idle limit.
@Suite("mas — updates macOS does not let it install")
struct MasSystemBlockTests {
    @Test(arguments: [
        ("27.4.0", "7.0.0\n", true),
        ("27.4.0", "6.0.1\n", true),
        ("27.5.0", "7.0.0\n", true),
        ("28.0.0", "7.0.0\n", true),
        ("27.3.9", "7.0.0\n", false),
        ("26.6.0", "7.0.0\n", false),
        ("27.4.0", "7.0.1\n", false),
        ("27.4.0", "8.0.0\n", false),
    ])
    func onlyAnAffectedMasOnAnAffectedSystemIsBlocked(system: String, mas: String, blocked: Bool) async {
        let runner = VersionRunner(ProcessResult(exitCode: 0, stdout: mas, stderr: ""))

        #expect(await Self.service(system: system, runner: runner).upgradesAreBlockedBySystem() == blocked)
    }

    /// An unreadable version is no proof of a block: the update is tried, as before.
    @Test(arguments: [
        ProcessResult(exitCode: 0, stdout: "", stderr: ""),
        ProcessResult(exitCode: 0, stdout: "unknown\n", stderr: ""),
        ProcessResult(exitCode: 1, stdout: "7.0.0\n", stderr: "Error"),
    ])
    func anUnreadableMasVersionBlocksNothing(answer: ProcessResult) async {
        let runner = VersionRunner(answer)

        #expect(await Self.service(system: "27.4.0", runner: runner).upgradesAreBlockedBySystem() == false)
        #expect(runner.arguments == [["version"]])
    }

    @Test func aMissingMasBlocksNothing() async {
        let service = MasService(locator: BinaryLocator(masCandidates: []), runner: VersionRunner(nil),
                                 systemVersion: Self.version("27.4.0"))

        #expect(await service.upgradesAreBlockedBySystem() == false)
    }

    private static func service(system: String, runner: VersionRunner) -> MasService {
        MasService(locator: BinaryLocator(masCandidates: [URL(fileURLWithPath: "/usr/bin/true")]), runner: runner,
                   systemVersion: version(system))
    }

    private static func version(_ text: String) -> OperatingSystemVersion {
        let parts = versionComponents(text)
        return OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])
    }
}

private final class VersionRunner: ProcessRunning {
    private struct Unexpected: Error {}

    private let answer: ProcessResult?
    private let recorded = Mutex<[[String]]>([])

    init(_ answer: ProcessResult?) { self.answer = answer }

    var arguments: [[String]] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request.arguments) }
        guard let answer, request.arguments == ["version"] else { throw Unexpected() }
        return answer
    }

    func events(for request: ProcessRequest) -> AsyncThrowingStream<ProcessOutputEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: Unexpected()) }
    }
}
