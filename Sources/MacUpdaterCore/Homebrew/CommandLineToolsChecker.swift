import Foundation
import WegaHelperKit

public enum CommandLineToolsStatus: Equatable, Sendable {
    case installed
    case missing
}

/// Checks for Apple's Xcode Command Line Tools (`xcode-select -p`) and launches the
/// native GUI installer (`xcode-select --install`) when missing.
public enum CommandLineToolsChecker {
    public enum LaunchError: Error, LocalizedError, Equatable {
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .failed(let detail):
                return detail.isEmpty
                    ? "Nie udało się uruchomić instalatora narzędzi wiersza poleceń Apple."
                    : detail
            }
        }
    }

    public static func status(exitCodeProvider: () -> Int32? = defaultProbe) -> CommandLineToolsStatus {
        exitCodeProvider() == 0 ? .installed : .missing
    }

    public static func defaultProbe() -> Int32? {
        let result = try? BoundedProcess.run(
            SystemPaths.xcodeSelect,
            arguments: ["-p"],
            timeouts: .quick
        )
        return result?.exitCode
    }

    public static func launchInstaller() throws {
        let result = try BoundedProcess.run(
            SystemPaths.xcodeSelect,
            arguments: ["--install"],
            timeouts: .quick
        )
        let stderr = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.exitCode == 0 || stderr.localizedCaseInsensitiveContains("already installed") {
            return
        }
        throw LaunchError.failed(stderr)
    }
}
