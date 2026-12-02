import Foundation
import WegaHelperKit

/// Policy helpers for the compiled `sudo` PATH-shim (`WegaSudoShim`), kept in `WegaSudoPolicy`
/// so the shim never has to link `MacUpdaterCore`.
public enum SudoShimPolicy {
    /// The shim's arguments to `/usr/bin/sudo`: `-A` while it may ask through the askpass, `-n`
    /// otherwise, so `sudo` asks for nothing and fails instead.
    public static func arguments(forwarding arguments: [String], promptsAllowed: Bool) -> [String] {
        [promptsAllowed ? "-A" : "-n"] + arguments
    }

    /// Builds the trusted overrides used by the compiled sudo shim. It deliberately ignores
    /// the shim's inherited environment and resolves the root-owned system helper again, and
    /// names it only while `promptsAllowed`. `AuthorizationEnvironment.sanitized` takes
    /// `SUDO_ASKPASS` from overrides alone, so an inherited one never reaches `sudo`.
    public static func trustedOverrides(promptsAllowed: Bool) -> [String: String] {
        var overrides = ["PATH": SystemPaths.homebrewProcessPath]
        if promptsAllowed, let components = try? AuthorizationComponentResolver().resolveAndVerify() {
            overrides["SUDO_ASKPASS"] = components.askpassExecutable.path
        }
        return overrides
    }
}
