import Foundation

/// The copy of one Codex marketplace on this Mac, and what it offers for each plugin it lists.
struct CodexPluginCatalog {
    private enum Copy {
        case opened(ClaudeProfileFiles.Folder, entries: [String: [String: Any]])
        case unavailable(AIToolsNoDataReason)
    }

    private static let manifests = [
        ".agents/plugins/marketplace.json", ".agents/plugins/api_marketplace.json",
        ".claude-plugin/marketplace.json", ".cursor-plugin/marketplace.json",
    ]

    static let pluginManifests = [
        ".codex-plugin/plugin.json", ".claude-plugin/plugin.json", ".cursor-plugin/plugin.json", "plugin.json",
    ]

    private let copy: Copy

    var offeredNames: [String] {
        guard case .opened(_, let entries) = copy else { return [] }
        return entries.filter { _, entry in
            (entry["policy"] as? [String: Any])?["installation"] as? String != "NOT_AVAILABLE"
        }.keys.sorted()
    }

    /// A configured marketplace is the folder its record leads to. One that is not configured is
    /// Codex's own copy or the one in the home folder, and only when it has this very name.
    static func open(
        _ name: String,
        configured: CodexConfigValue?,
        codex: ClaudeProfileFiles.Folder,
        home: URL,
        files: ClaudeProfileFiles
    ) -> CodexPluginCatalog {
        guard let record = configured?.fields else {
            let places = [try? files.folder(".tmp/plugins", in: codex), try? files.folder(at: home.path)]
            for folder in places.compactMap({ $0 }) {
                let listed = manifests.compactMap { (try? files.object(at: $0, in: folder)) ?? nil }
                guard let listed = listed.first(where: { $0["name"] as? String == name }) else { continue }
                return CodexPluginCatalog(copy: .opened(folder, entries: entries(of: listed)))
            }
            return CodexPluginCatalog(copy: .unavailable(.catalogUnknown))
        }
        do throws(ClaudeProfileFiles.Refusal) {
            let folder: ClaudeProfileFiles.Folder
            switch record["source_type"]?.text {
            case "git" where AIToolsCatalogName.isAccepted(name):
                folder = try files.folder(".tmp/marketplaces/\(name)", in: codex)
            case "local":
                guard let path = record["source"]?.text else { return CodexPluginCatalog(copy: .unavailable(.catalogDamaged)) }
                folder = try files.folder(at: path)
            default:
                return CodexPluginCatalog(copy: .unavailable(.catalogUnknown))
            }
            guard let listed = manifest(in: folder, files: files), listed["plugins"] is [Any] else {
                return CodexPluginCatalog(copy: .unavailable(.catalogDamaged))
            }
            return CodexPluginCatalog(copy: .opened(folder, entries: entries(of: listed)))
        } catch {
            return CodexPluginCatalog(copy: .unavailable(error == .outside ? .catalogOutsideProfile : .catalogDamaged))
        }
    }

    /// The manifest of the plugin's folder in the copy answers before the entry does.
    func offer(for plugin: String, files: ClaudeProfileFiles) -> AIToolsCatalogOffer {
        switch copy {
        case .unavailable(let reason):
            return .unavailable(reason)
        case .opened(let folder, let entries):
            guard let entry = entries[plugin] else { return .unavailable(.pluginNotInCatalog) }
            let source = entry["source"] as? [String: Any]
            let inside = entry["source"] as? String
                ?? (source?["source"] as? String == "local" ? source?["path"] as? String : nil)
            let fromEntry = Self.stated(entry["version"], asVersion: .catalogEntryVersion)
            if let inside {
                guard let root = try? files.folder(inside, in: folder),
                      case let manifest = Self.manifest(ofPluginIn: root, files: files),
                      manifest.isReadable else { return .unavailable(.pluginUnreadableInCatalog) }
                return Self.stated(manifest.fields["version"], asVersion: .pluginManifest) ?? fromEntry ?? .nothing
            }
            guard let source else { return .unavailable(.pluginUnreadableInCatalog) }
            let revision = (source["sha"] as? String).flatMap { AIToolsRevision.hasForm($0) ? $0 : nil }
            return Self.stated(source["version"], asVersion: .catalogEntryVersion)
                ?? fromEntry
                ?? revision.map { .offers(.revision($0), from: .catalogEntryRevision) }
                ?? .nothing
        }
    }

    /// The first manifest there is. Without one the fields are empty, which is allowed.
    static func manifest(
        ofPluginIn root: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles
    ) -> (fields: [String: Any], isReadable: Bool) {
        for path in pluginManifests {
            do throws(ClaudeProfileFiles.Refusal) {
                let fields = try files.object(at: path, in: root)
                return (fields ?? [:], fields != nil)
            } catch {
                guard error == .missing else { return ([:], false) }
            }
        }
        return ([:], true)
    }

    private static func manifest(in folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> [String: Any]? {
        for path in manifests {
            do throws(ClaudeProfileFiles.Refusal) {
                return try files.object(at: path, in: folder)
            } catch {
                guard error == .missing else { return nil }
            }
        }
        return nil
    }

    private static func entries(of manifest: [String: Any]) -> [String: [String: Any]] {
        var entries: [String: [String: Any]] = [:]
        for case let entry as [String: Any] in manifest["plugins"] as? [Any] ?? [] {
            guard let name = entry["name"] as? String, entries[name] == nil else { continue }
            entries[name] = entry
        }
        return entries
    }

    private static func stated(_ value: Any?, asVersion source: AIToolsEvidenceSource) -> AIToolsCatalogOffer? {
        guard let fact = AIToolsFact.reading(value as? String) else { return nil }
        if case .revision = fact, source == .catalogEntryVersion { return .offers(fact, from: .catalogEntryRevision) }
        return .offers(fact, from: source)
    }
}
