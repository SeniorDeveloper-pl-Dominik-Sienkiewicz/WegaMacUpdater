import Darwin
import Foundation
import WegaHelperKit
import WegaSudoPolicy

// Owner decision 2026-11-21: `sudo` reads its settings before it asks, so while they cannot be
// trusted the shim lets it ask for nothing. A process of its own, it reads them itself.
let promptsAllowed = SudoPasswordPromptGate.liveReason() == nil

let sudo = Process()
sudo.executableURL = SystemPaths.sudo
sudo.arguments = SudoShimPolicy.arguments(
    forwarding: Array(CommandLine.arguments.dropFirst()), promptsAllowed: promptsAllowed
)
sudo.environment = AuthorizationEnvironment.sanitized(
    inherited: ProcessInfo.processInfo.environment,
    overrides: SudoShimPolicy.trustedOverrides(promptsAllowed: promptsAllowed)
)

do {
    try sudo.run()
    sudo.waitUntilExit()
    exit(sudo.terminationStatus)
} catch {
    let english = !(Locale.preferredLanguages.first ?? "en").hasPrefix("pl")
    let message = english
        ? "Failed to launch /usr/bin/sudo.\n"
        : "Nie udało się uruchomić /usr/bin/sudo.\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(EXIT_FAILURE)
}
