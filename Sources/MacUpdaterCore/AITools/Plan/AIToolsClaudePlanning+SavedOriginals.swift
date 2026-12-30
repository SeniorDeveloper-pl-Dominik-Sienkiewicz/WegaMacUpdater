import Foundation

extension AIToolsClaudePlanning {
    /// Saves what the installed revisions of the plugins of `catalog` hold, while its clone still has
    /// them. Only Git's own objects are read, never the installed files, which may already be edited.
    /// Whatever cannot be read within `limit` stays unknown, and no failure reaches the caller.
    public func saveOriginals(beforeRefreshOf catalog: String, within limit: Duration = .seconds(10)) async {
        guard let savedOriginals, let git = git(),
              let installed = try? reader.pluginList(commandFound: false) else { return }
        let deadline = ContinuousClock.now + limit
        let keys = Dictionary(grouping: installed.entries, by: \.id).values.compactMap { $0.agreed.flatMap(originalsKey) }
        let saved = savedOriginals.records()
        let kept = saved.filter { keys.contains($0.key) }
        let missing = Set(keys).subtracting(kept.map(\.key)).filter { $0.plugin.catalog == catalog }

        var added: [AIToolsSavedOriginals.Record] = []
        for key in missing.sorted(by: { $0.plugin.name < $1.plugin.name }) where ContinuousClock.now < deadline {
            guard !Task.isCancelled else { return }
            if let record = try? await record(for: key, git: git, until: deadline) { added.append(record) }
        }
        guard !Task.isCancelled else { return }
        WegaLog.info(.scanner, "Claude Code originals before a refresh: \(added.count) of \(missing.count) read")
        guard !added.isEmpty || kept.count != saved.count else { return }
        do {
            try savedOriginals.save(added + kept)
        } catch {
            // The text of an error can hold a path.
            let error = error as NSError
            WegaLog.warning(.scanner, "Claude Code originals could not be saved: \(error.domain), code \(error.code)")
        }
    }

    /// `nil` for an install whose revision or catalog source is not plainly known.
    func originalsKey(of install: ClaudeInstalledPlugins.Entry) -> AIToolsSavedOriginals.Key? {
        guard case .plugin(let plugin) = install.id,
              AIToolsCatalogName.isAccepted(plugin.name), AIToolsCatalogName.isAccepted(plugin.catalog),
              let revision = install.facts.revision,
              let source = sourceFingerprint(ofCatalog: plugin.catalog) else { return nil }
        return .init(plugin: plugin, revision: revision, source: source)
    }

    private func record(
        for key: AIToolsSavedOriginals.Key, git: URL, until deadline: ContinuousClock.Instant
    ) async throws -> AIToolsSavedOriginals.Record {
        guard let place = catalogPlace(of: key.plugin), let path = place.path,
              ClaudeCatalogCopy.isGitClone(place.folder, files: reader.files) else { throw NoBasis() }
        func timeLeft() throws -> TimeInterval {
            let left = (deadline - .now) / .seconds(1)
            guard left > 0 else { throw NoBasis() }
            return min(left, Self.timeLimit)
        }
        let folder = try Self.repositoryFolder(path)
        let originals = try await originals(in: key.revision, at: folder, git: git, in: place.folder, within: timeLeft())
        guard !originals.isEmpty else { throw NoBasis() }
        let converted = try await convertedPaths(
            originals.keys.sorted(), at: folder, git: git, in: place.folder, within: timeLeft()
        )
        return try .init(key: key, files: Dictionary(uniqueKeysWithValues: originals.map { path, file in
            (path, .init(mode: file.mode.rawValue, hash: file.hash, isConverted: converted.contains(path)))
        }))
    }
}
