import Foundation

/// What a run promised to change, which decides whether an unchanged bundle afterwards is
/// evidence that nothing was installed — see ``UpdateOperationRecoveryPlan/installedNothing``.
public enum CaskArrivalEvidence: Equatable, Sendable {
    /// `brew upgrade`. The cask offers a version the disk does not have, by definition of the
    /// item being outdated, so the version is expected to move.
    case versionChange
    /// A manual cask update or takeover through `install --force` or `reinstall`.
    ///
    /// `expectedVersion` is what the cask offers. `nil` — or the version already on disk —
    /// means a takeover rather than an update: the bundle is not expected to change, so an
    /// unchanged one proves nothing either way.
    case forcedReinstall(expectedVersion: String?)
}

/// The pure half of crash recovery: given where an item's journal stopped, what should
/// the app layer do about it? Pure so every branch is unit-testable without a filesystem
/// full of fake apps — the runner (`UpdateOperationRecovery`, app layer) only executes.
public enum UpdateOperationRecoveryPlan {
    public enum Action: Equatable, Sendable {
        /// `planned` / `snapshotted`: the journal never reached `installing`, so brew was
        /// never started — the disk is untouched and the snapshot is redundant.
        case abortWithoutMutation
        /// `verified`: the canary had already passed; only the commit record is missing.
        case commitVerified
        /// `installing`: brew may have replaced the bundle. The app layer must probe the
        /// disk (see ``InstallingProbe``) before settling.
        case probeInstalledApp
        /// Terminal phase: nothing to settle.
        case settle
    }

    public static func action(for phase: UpdateOperationPhase) -> Action {
        switch phase {
        case .planned, .snapshotted: return .abortWithoutMutation
        case .installing: return .probeInstalledApp
        case .verified: return .commitVerified
        case .committed, .rolledBack, .aborted: return .settle
        }
    }

    /// What the on-disk probe found for an item stuck in `installing`.
    public enum InstallingProbe: Equatable, Sendable {
        /// The recorded app path is gone — the replacement died mid-swap.
        case appMissing
        /// The app on disk still reports the pre-upgrade version: brew never finished.
        /// Nothing was mutated, so the snapshot is redundant.
        case untouched
        /// A different version is on disk: the upgrade went through but the operation
        /// died before validation. It needs the same canary chain any upgrade gets.
        case mutated
    }

    public static func installingProbe(
        appExists: Bool,
        installedVersion: String?,
        preUpgradeVersion: String?
    ) -> InstallingProbe {
        guard appExists else { return .appMissing }
        if let installed = installedVersion, let before = preUpgradeVersion,
           versionsEqual(installed, before) {
            return .untouched
        }
        return .mutated
    }

    /// Whether the package manager actually replaced the bundle, judged on the one source a
    /// stale Homebrew Caskroom cannot fool: the version in the app's own `Info.plist`,
    /// against the snapshot taken before the run.
    ///
    /// The same reading as ``installingProbe(appExists:installedVersion:preUpgradeVersion:)``
    /// `.untouched`, asked on the success path rather than during crash recovery. Brew exits 0
    /// without doing anything when its record already names the new version, and asking brew
    /// again — which is what the confirming rescan does — just repeats the same wrong answer.
    ///
    /// An unreadable version on either side returns `true`: absence of evidence must not
    /// promote every unparsable bundle into a failed upgrade.
    public static func bundleWasReplaced(installedVersion: String?, snapshotVersion: String?) -> Bool {
        guard let installed = installedVersion, let before = snapshotVersion else { return true }
        return !versionsEqual(installed, before)
    }

    /// Whether a run that brew reported as successful in fact wrote nothing to disk.
    ///
    /// ``bundleWasReplaced`` asks the question; this decides when the question may be asked at
    /// all, which is not the same for every command. `brew upgrade` only ever runs against a
    /// cask offering a version the disk does not have, so an unchanged bundle is a no-op with
    /// nothing further to check. `brew install --cask --force` is asked for two different
    /// reasons, and only one of them expects the version to move:
    ///
    /// - a **takeover** ("Przenieś do Homebrew") adopts an app that is already the version the
    ///   cask ships, so an unchanged bundle is the successful outcome;
    /// - an **update** ("Aktualizuj przez Brew") runs against a cask offering something newer,
    ///   so an unchanged bundle is the same no-op an upgrade would have caught.
    ///
    /// Keying the stand-down on the command rather than on the expected version is what let
    /// the Discord loop through: `/opt/homebrew/Caskroom/discord/0.0.413` recorded against an
    /// `/Applications/Discord.app` still reporting `0.0.412`, announced as applied three times.
    public static func installedNothing(
        evidence: CaskArrivalEvidence,
        installedVersion: String?,
        snapshotVersion: String?
    ) -> Bool {
        if case .forcedReinstall(let expectedVersion) = evidence {
            guard let expectedVersion,
                  let snapshotVersion,
                  !sameArrivalVersion(expectedVersion, snapshotVersion)
            else { return false }
            guard let installedVersion else { return false }
            return sameArrivalVersion(installedVersion, snapshotVersion)
        }
        return !bundleWasReplaced(
            installedVersion: installedVersion,
            snapshotVersion: snapshotVersion
        )
    }

    private static func sameArrivalVersion(_ lhs: String, _ rhs: String) -> Bool {
        switch compareVersions(lhs, rhs, scheme: .buildNumbered) {
        case .orderedSame: return true
        case .orderedAscending, .orderedDescending: return false
        case .unknown: return versionsEqual(lhs, rhs)
        }
    }

    /// `CFBundleShortVersionString` read straight from the plist, deliberately not through
    /// `Bundle(url:)`: that keeps a per-URL cache which can still answer with the version from
    /// before the replacement, which is the exact instant this is asked.
    public static func bundleShortVersion(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dictionary = object as? [String: Any] else { return nil }
        return dictionary["CFBundleShortVersionString"] as? String
    }
}
