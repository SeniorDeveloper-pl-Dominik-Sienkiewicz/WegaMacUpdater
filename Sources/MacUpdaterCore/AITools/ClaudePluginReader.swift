import Foundation

/// Reads the user's plugins from the files of Claude Code's profile and joins them with what their
/// catalogs offer. Nothing is written and no process is started.
public struct ClaudePluginReader: AIToolsReading {
    /// A catalog of the list, with its copy on this Mac as far as it could be opened.
    private struct Catalog {
        enum Copy {
            case opened(ClaudeCatalogCopy)
            case damaged
            case outsideProfile
        }

        let entry: ClaudeKnownCatalogs.Entry
        let copy: Copy
        var isGitClone = false
    }

    private let files: ClaudeProfileFiles
    private let log: @Sendable (String) -> Void

    public init(home: URL) {
        self.init(home: home) { WegaLog.info(.scanner, $0) }
    }

    init(home: URL, log: @escaping @Sendable (String) -> Void) {
        files = ClaudeProfileFiles(home: home)
        self.log = log
    }

    /// Nonisolated and `async`, so it runs away from the main thread and sees the caller's cancellation.
    public func check(commandFound: Bool, at time: Date) async throws -> AIToolsCheckOutcome {
        let outcome = try read(commandFound: commandFound, at: time)
        try Task.checkCancellation()
        log(AIToolsCheckLog.line(for: outcome))
        return outcome
    }

    /// The catalogs as their list names them now; none when it is missing or cannot be read.
    public func knownCatalogs() async -> [AIToolsKnownCatalog] {
        catalogList()?.known ?? []
    }

    // MARK: - the check

    private func read(commandFound: Bool, at time: Date) throws -> AIToolsCheckOutcome {
        let installs: ClaudeInstalledPlugins
        do throws(AIToolsCheckFailure) {
            guard let found = try pluginList(commandFound: commandFound) else { return .notFound }
            installs = found
        } catch {
            return .failed(error)
        }
        let settings = settingsFile()
        let list = catalogList()
        var catalogs: [Catalog] = []
        for entry in list?.entries ?? [] {
            try Task.checkCancellation()
            catalogs.append(catalog(of: entry))
        }
        let byName = list.map { _ in Dictionary(uniqueKeysWithValues: catalogs.map { ($0.entry.name, $0) }) }

        let entries = Dictionary(grouping: installs.entries, by: \.id)
        var listed: Set<AIToolsPluginID> = []
        var plugins: [AIToolsPlugin] = []
        for id in installs.entries.map(\.id) where listed.insert(id).inserted {
            try Task.checkCancellation()
            plugins.append(plugin(id, entries: entries[id] ?? [], catalogs: byName, settings: settings))
        }

        return .result(AIToolsCheckResult(
            checkedAt: time,
            plugins: plugins,
            catalogs: catalogs.map { shown($0, settings: settings) },
            isCatalogListReadable: list != nil,
            otherScopeCount: installs.otherScopes.count,
            otherScopesAreProjectsOnly: installs.otherScopesAreProjectsOnly
        ))
    }

    /// `nil` when there is no list and no command either. A list that is there and cannot be read
    /// throws its cause, so that it is never taken for one without plugins.
    private func pluginList(commandFound: Bool) throws(AIToolsCheckFailure) -> ClaudeInstalledPlugins? {
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            data = try files.read(.pluginList)
        } catch {
            switch error {
            case .missing: return commandFound ? ClaudeInstalledPlugins(entries: [], otherScopes: []) : nil
            case .noPermission: throw .noPermission
            case .outside, .notRegular, .tooLarge, .unreadable: throw .damagedData
            }
        }
        return try ClaudeInstalledPlugins.decode(data)
    }

    /// `nil` when the list is there and damaged or cannot be opened. A missing one names no catalog.
    private func catalogList() -> ClaudeKnownCatalogs? {
        do throws(ClaudeProfileFiles.Refusal) {
            return ClaudeKnownCatalogs.decode(try files.read(.catalogList))
        } catch {
            return error == .missing ? ClaudeKnownCatalogs(entries: []) : nil
        }
    }

    private func settingsFile() -> ClaudeSettingsFile {
        do throws(ClaudeProfileFiles.Refusal) {
            return ClaudeSettingsFile.decode(try files.read(.settings))
        } catch {
            return error == .missing ? .missing : .damaged
        }
    }

    private func catalog(of entry: ClaudeKnownCatalogs.Entry) -> Catalog {
        // Without a full path the record is damaged; that says nothing about where the copy lies.
        guard let path = entry.folderPath, CleanupPathText.isAbsolute(path) else {
            return Catalog(entry: entry, copy: .damaged)
        }
        do throws(ClaudeProfileFiles.Refusal) {
            let folder = try files.folder(at: path)
            return Catalog(
                entry: entry,
                copy: ClaudeCatalogCopy.open(folder, files: files).map(Catalog.Copy.opened) ?? .damaged,
                isGitClone: ClaudeCatalogCopy.isGitClone(folder, files: files)
            )
        } catch {
            return Catalog(entry: entry, copy: error == .outside ? .outsideProfile : .damaged)
        }
    }

    // MARK: - rows

    /// One row for all installs of one identity. `catalogs` is `nil` when their list is damaged.
    private func plugin(
        _ id: AIToolsPluginID,
        entries: [ClaudeInstalledPlugins.Entry],
        catalogs: [String: Catalog]?,
        settings: ClaudeSettingsFile
    ) -> AIToolsPlugin {
        let identity: AIToolsPluginIdentity? = if case .plugin(let identity) = id { identity } else { nil }
        let catalog = identity.flatMap { catalogs?[$0.catalog] }
        let compared = AIToolsComparator.compare(
            entries.map(\.facts),
            with: identity.map { offer(for: $0, in: catalogs) } ?? .unavailable(.incompleteEntry),
            catalogDate: catalog?.entry.copiedAt
        )
        // Installs in different folders may hold different things, so none of them is counted.
        let folders = Set(entries.map(\.installPath))
        return AIToolsPlugin(
            id: id,
            installedVersion: compared.installedVersion,
            installedRevision: compared.installedRevision,
            isEnabled: identity.flatMap(settings.isEnabled),
            comparison: compared.comparison,
            evidence: compared.evidence,
            contents: ClaudePluginContents.count(at: folders.count == 1 ? entries.first?.installPath : nil, files: files)
        )
    }

    private func offer(for identity: AIToolsPluginIdentity, in catalogs: [String: Catalog]?) -> AIToolsCatalogOffer {
        guard let catalogs else { return .unavailable(.catalogListDamaged) }
        switch catalogs[identity.catalog]?.copy {
        case .opened(let copy): return copy.offer(for: identity.name)
        case .damaged: return .unavailable(.catalogDamaged)
        case .outsideProfile: return .unavailable(.catalogOutsideProfile)
        case nil: return .unavailable(.catalogUnknown)
        }
    }

    /// The catalog as the result keeps it, without the path of its copy. One that is not opened is
    /// not known to be damaged.
    private func shown(_ catalog: Catalog, settings: ClaudeSettingsFile) -> AIToolsCatalog {
        let isReadable = if case .damaged = catalog.copy { false } else { true }
        return AIToolsCatalog(
            name: catalog.entry.name,
            source: catalog.entry.source,
            kind: catalog.entry.kind,
            copiedAt: catalog.entry.copiedAt,
            autoUpdate: settings.autoUpdate(catalog: catalog.entry.name, recorded: catalog.entry.autoUpdate),
            isReadable: isReadable,
            refreshBlock: catalog.entry.refreshBlock,
            isCopyGitClone: catalog.isGitClone
        )
    }
}
