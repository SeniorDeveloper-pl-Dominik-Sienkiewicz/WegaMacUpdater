import Foundation

/// A local installation whose exact-path App Store identity agrees with `mas list`.
public struct MasInstallationEvidence: Equatable, Sendable {
    public let installation: InstallationCheck
    public let appStoreID: String

    public init(installation: InstallationCheck, appStoreID: String) {
        self.installation = installation
        self.appStoreID = appStoreID
    }

    func matches(_ check: InstallationCheck) -> Bool {
        InstallationIdentity(path: installation.path) == InstallationIdentity(path: check.path)
            && installation.bundleIdentifier == check.bundleIdentifier
            && installation.version == check.version
            && installation.buildVersion == check.buildVersion
    }

    static func sourceCheck(
        for check: InstallationCheck,
        evidence: [Self],
        outdated: [MasOutdatedApp]
    ) -> InstallationSourceCheck {
        let unknown = InstallationSourceCheck(source: "App Store", outcome: .notChecked)
        let candidates = evidence.filter { $0.matches(check) }
        guard candidates.count == 1, let identified = candidates.first,
              evidence.filter({ $0.appStoreID == identified.appStoreID }).count == 1 else { return unknown }
        let pending = outdated.filter { $0.appStoreID == identified.appStoreID }
        guard !pending.isEmpty else { return InstallationSourceCheck(source: "App Store", outcome: .current) }
        guard pending.count == 1, let update = pending.first,
              let installedVersion = check.version, !installedVersion.isEmpty,
              update.installedVersion == installedVersion else { return unknown }
        return InstallationSourceCheck(source: "App Store", outcome: .outdated, availableVersion: update.currentVersion,
                                       policyKey: UpdatePlanner.key(name: identified.appStoreID, kind: .appStore))
    }
}

package enum AppStoreHandoff: String, Sendable {
    case safariExtension, blockedBySystem

    static func safariKeys(in items: [OutdatedItem], checks: [InstallationCheck]) -> Set<String> {
        let keys = Set(items.map(\.key))
        // A store listing can say "for Safari" even when Spotlight could not identify the local copy.
        var matches = Set(items.filter { $0.name.lowercased().hasSuffix(" for safari") }.map(\.key))
        for check in checks where check.isManagedByMas {
            guard let source = check.sources.first(where: { $0.source == "App Store" && $0.outcome == .outdated }),
                  let key = source.policyKey, keys.contains(key), !matches.contains(key),
                  containsSafariExtension(at: check.path) else { continue }
            matches.insert(key)
        }
        return matches
    }

    private static func containsSafariExtension(at app: URL) -> Bool {
        guard app.isFileURL, app.pathExtension == "app" else { return false }
        let plugins = app.appendingPathComponent("Contents/PlugIns")
        guard let bundles = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) else {
            return false
        }
        let root = app.resolvingSymlinksInPath().path + "/"
        return bundles.contains { bundle in
            guard bundle.pathExtension == "appex" else { return false }
            let plist = bundle.appendingPathComponent("Contents/Info.plist").resolvingSymlinksInPath()
            guard plist.path.hasPrefix(root),
                  let values = try? plist.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, let size = values.fileSize, size <= 1_048_576,
                  let data = try? Data(contentsOf: plist),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let metadata = info["NSExtension"] as? [String: Any],
                  let point = metadata["NSExtensionPointIdentifier"] as? String else { return false }
            return ["com.apple.Safari.extension", "com.apple.Safari.web-extension", "com.apple.Safari.content-blocker"].contains(point)
        }
    }
}
