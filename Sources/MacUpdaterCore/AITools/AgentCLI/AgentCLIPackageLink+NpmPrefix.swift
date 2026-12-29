import Foundation

extension AgentCLIPackageLink {
    /// The prefix of the npm Wega's own check runs, asked from that npm: its settings can move the
    /// prefix away from the folder npm lies in. `nil` when npm gave no plain answer.
    public static func checkedNpmPrefix(
        locate: @Sendable () async -> URL? = { await NpmLocator().locate() },
        runner: any ProcessRunning = ProcessRunner(),
        resolve: @Sendable (String) -> String? = { path in
            try? LiveCleanupFileSystem().realpath(URL(filePath: path, directoryHint: .isDirectory)).path
        }
    ) async -> String? {
        guard let npm = await locate() else { return nil }
        // The same environment as `NpmGlobalService`, or the answer could be of another npm setup.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(npm.deletingLastPathComponent().path):\(HomebrewEnvironment.processPath)"
        var request = ProcessRequest(
            executableURL: npm, arguments: ["prefix", "-g"], environment: environment, timeouts: .quick
        )
        request.outputLogging = .suppressed
        do {
            let result = try await runner.run(request)
            let answer = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.exitCode == 0, CleanupPathText.isAbsolute(answer), !answer.contains("\n")
            else { return nil }
            return resolve(answer)
        } catch {
            WegaLog.warning(.scanner, "npm prefix -g: \(error.localizedDescription)")
            return nil
        }
    }
}
