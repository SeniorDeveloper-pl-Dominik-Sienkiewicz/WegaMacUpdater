import Foundation

extension AIToolsClaudePlanning {
    /// Where the catalog copy on this Mac lies and the one entry it has for a plugin.
    struct CatalogPlace {
        private static let knownSources: Set<String> = ["archive", "command", "git-subdir", "github", "npm", "url"]
        /// Entry keys that bring no content of their own.
        private static let plainKeys = ContentComparison.Declarations.descriptive.union(["source", "strict"])

        let folder: ClaudeProfileFiles.Folder
        fileprivate let entry: [String: Any]
        /// From the catalog's folder; `nil` when the plugin is kept elsewhere.
        let path: String?

        var entryHoldsContent: Bool { !Set(entry.keys).isSubset(of: Self.plainKeys) }

        func pluginFolder(files: ClaudeProfileFiles) -> ClaudeProfileFiles.Folder? {
            path.flatMap { try? files.folder($0, in: folder) }
        }

        /// What the entry asks for, together with the manifest when the catalog keeps the plugin
        /// itself. `nil` for a kind of source or a setting whose meaning is not known.
        func vendorDemands(files: ClaudeProfileFiles) -> Set<AIToolsVendorDemand>? {
            var demands: Set<AIToolsVendorDemand> = []
            var declared = [entry]
            if let path {
                guard pluginFolder(files: files) != nil,
                      let manifest = files.manifest(ofPluginAt: path, in: folder) else { return nil }
                declared.append(manifest)
            } else {
                guard let kind = (entry["source"] as? [String: Any])?["source"] as? String,
                      Self.knownSources.contains(kind) else { return nil }
                if kind == "command" { demands.insert(.command) }
            }
            for settings in declared.compactMap({ $0["userConfig"] }) {
                guard let settings = settings as? [String: [String: Any]] else { return nil }
                if settings.values.contains(where: { $0["sensitive"] as? Bool == true }) { demands.insert(.credentials) }
            }
            return demands
        }
    }

    /// `nil` when the copy cannot be read, or lists the plugin not at all or more than once.
    func catalogPlace(of plugin: AIToolsPluginIdentity) -> CatalogPlace? {
        guard let data = try? reader.files.read(.catalogList),
              let known = ClaudeKnownCatalogs.decode(data)?.entries.first(where: { $0.name == plugin.catalog }),
              let folder = known.folderPath.flatMap({ try? reader.files.folder(at: $0) }),
              let catalog = try? reader.files.object(at: ".claude-plugin/marketplace.json", in: folder),
              let listed = catalog["plugins"] as? [Any] else { return nil }
        let entries = listed.compactMap { $0 as? [String: Any] }.filter { $0["name"] as? String == plugin.name }
        guard entries.count == 1, let entry = entries.first else { return nil }
        let namesCommonRoot = (catalog["metadata"] as? [String: Any])?["pluginRoot"] is String
        return CatalogPlace(folder: folder, entry: entry, path: namesCommonRoot ? nil : entry["source"] as? String)
    }

    // MARK: - Source conflict

    func hasSourceConflict(_ plugin: AIToolsPluginIdentity, installs: [ClaudeInstalledPlugins.Entry]) -> Bool? {
        guard !installs.isEmpty else { return nil }
        return installs.agreed == nil ? true : settingsDisagree(about: plugin.catalog)
    }

    /// Whether the user's settings name another source for the catalog than the list of catalogs does.
    private func settingsDisagree(about catalog: String) -> Bool? {
        guard let data = try? reader.files.read(.catalogList),
              let listed = CatalogSource(of: catalog, in: Self.object(data)) else { return nil }
        let settings: [String: Any]
        do throws(ClaudeProfileFiles.Refusal) {
            guard let object = Self.object(try reader.files.read(.settings)) else { return nil }
            settings = object
        } catch {
            return error == .missing ? false : nil
        }
        guard let declared = settings["extraKnownMarketplaces"] else { return false }
        guard let declared = declared as? [String: Any] else { return nil }
        guard declared[catalog] != nil else { return false }
        return CatalogSource(of: catalog, in: declared).flatMap(listed.differs(from:))
    }

    /// Tells the source of a catalog from any other without holding its address. `nil` when the source
    /// has a part whose meaning is not known or that could be a secret.
    func sourceFingerprint(ofCatalog catalog: String) -> String? {
        guard let data = try? reader.files.read(.catalogList) else { return nil }
        return CatalogSource(of: catalog, in: Self.object(data))?.fingerprint
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// One source as a file states it. The fields can hold an address with a password and are only compared.
    private struct CatalogSource {
        private static let comparedKeys: Set<String> = ["source", "repo", "url", "ref", "path"]

        private let fields: NSDictionary
        private let kind: AIToolsCatalogKind
        private let address: String?

        init?(of catalog: String, in catalogs: [String: Any]?) {
            guard let fields = (catalogs?[catalog] as? [String: Any])?["source"] as? NSDictionary,
                  let data = try? JSONSerialization.data(withJSONObject: [catalog: ["source": fields]]),
                  let entry = ClaudeKnownCatalogs.decode(data)?.entries.first else { return nil }
            self.fields = fields
            kind = entry.kind
            address = entry.source
        }

        /// `nil` when the two are written differently and may still mean the same place.
        func differs(from other: CatalogSource) -> Bool? {
            if fields == other.fields { return false }
            guard kind != .other, other.kind != .other else { return nil }
            guard kind == other.kind else { return true }
            if differs(from: other, in: "ref") || differs(from: other, in: "path") { return true }
            if kind == .git {
                guard let address = gitHubAddress ?? address, let theirs = other.gitHubAddress ?? other.address else { return nil }
                if address != theirs { return true }
                // The address leaves out the port and the scheme, which can tell two other servers apart.
                if gitHubAddress == nil, differs(from: other, in: "url") { return nil }
            }
            let rest = Set((fields.allKeys + other.fields.allKeys).compactMap { $0 as? String }).subtracting(Self.comparedKeys)
            return rest.contains { differs(from: other, in: $0) } ? nil : false
        }

        var fingerprint: String? {
            let texts = fields as? [String: String]
            guard kind == .git, address != nil, let texts, Set(texts.keys).isSubset(of: Self.comparedKeys) else { return nil }
            var parts = texts
            if let url = texts["url"] {
                guard !url.contains("?"), !url.contains("#") else { return nil }
                // `address` is known, so an `@` can only end the user name and the password.
                let scheme = url.range(of: "://").map { url[..<$0.upperBound] } ?? ""
                let server = url.lastIndex(of: "@").map { url[url.index(after: $0)...] } ?? url.dropFirst(scheme.count)
                parts["url"] = String(scheme + server)
            }
            guard let text = try? JSONSerialization.data(withJSONObject: parts, options: .sortedKeys) else { return nil }
            return AIToolsSavedOriginals.hash(of: text)
        }

        /// GitHub does not tell upper and lower case apart.
        private var gitHubAddress: String? {
            address.map { $0.lowercased() }.flatMap { $0.hasPrefix("github.com/") ? $0 : nil }
        }

        private func differs(from other: CatalogSource, in key: String) -> Bool {
            fields[key] as? NSObject != other.fields[key] as? NSObject
        }
    }
}
