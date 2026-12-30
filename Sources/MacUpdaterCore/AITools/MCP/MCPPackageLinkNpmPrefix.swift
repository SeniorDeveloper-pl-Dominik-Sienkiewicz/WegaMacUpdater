import Foundation

/// Asks the npm that Wega updates with where its global packages lie. Another npm on this Mac can
/// hold a package of the same name, and updating that one would not change the server's copy.
public struct MCPPackageLinkNpmPrefix: Sendable {
    private let runner: any ProcessRunning
    private let locate: @Sendable () async -> URL?

    public init(runner: any ProcessRunning, locate: @escaping @Sendable () async -> URL?) {
        self.runner = runner
        self.locate = locate
    }

    /// `nil` when there is no npm or it gives no usable answer.
    public func read() async -> URL? {
        guard let npm = await locate() else { return nil }
        let folder = npm.deletingLastPathComponent().path
        let request = ProcessRequest(
            executableURL: npm,
            arguments: ["prefix", "-g", "--no-update-notifier"],
            environment: ["PATH": "\(folder):\(HomebrewEnvironment.processPath)"],
            timeouts: .quick
        )
        guard let result = try? await runner.run(request), result.exitCode == 0 else { return nil }
        let path = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CleanupPathText.isAbsolute(path), !path.contains(where: \.isNewline) else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }
}
