import Foundation

/// Plans the update of one Claude Code plugin from the files of the profile and the catalog copies on
/// this Mac. Every answer comes from a fresh read; no network is used, and only `saveOriginals` writes,
/// into Wega's own file. What the files do not prove stays unknown.
public struct AIToolsClaudePlanning: AIToolsUpdatePlanning {
    let reader: ClaudePluginReader
    let runner: any ProcessRunning
    let git: @Sendable () -> URL?
    let savedOriginals: AIToolsSavedOriginals?

    /// `git` is asked only for a plugin of a cloned catalog; without one it cannot be told whether that
    /// plugin was edited. Without `savedOriginals` that cannot be told either once a refresh has taken
    /// the installed revision away.
    public init(
        home: URL,
        runner: any ProcessRunning = ProcessRunner(),
        git: @escaping @Sendable () -> URL?,
        savedOriginals: AIToolsSavedOriginals? = nil
    ) {
        reader = ClaudePluginReader(home: home)
        self.runner = runner
        self.git = git
        self.savedOriginals = savedOriginals
    }

    /// Throws also when the plugin's own catalog is damaged: that is no proof of there being no update.
    public func plan(for plugin: AIToolsPluginIdentity) async throws -> AIToolsOperationPlan? {
        guard let (row, catalogs) = try await row(of: plugin) else { return nil }
        switch row.comparison {
        case .noData(.catalogListDamaged), .noData(.catalogDamaged), .noData(.pluginUnreadableInCatalog):
            throw AIToolsCheckFailure.damagedData
        default:
            break
        }
        guard AIToolsPlanner.operation(for: row, catalogs: catalogs, changes: .unverified) != nil else { return nil }
        let changes = contentChanges(of: plugin)
        try Task.checkCancellation()
        return AIToolsPlanner.operation(for: row, catalogs: catalogs, changes: changes)
    }

    public func installed(_ plugin: AIToolsPluginIdentity) async throws -> AIToolsInstalledFacts? {
        guard let (row, _) = try await row(of: plugin), row.comparison != .noData(.entriesDifferInVersion) else { return nil }
        let facts = AIToolsInstalledFacts(version: row.installedVersion, gitCommitSha: row.installedRevision)
        return facts.version == nil && facts.revision == nil ? nil : facts
    }

    public func facts(for plugin: AIToolsPluginIdentity) async -> AIToolsAdmissionFacts {
        let installs = installs(of: plugin)
        let place = catalogPlace(of: plugin)
        let facts = AIToolsAdmissionFacts(
            hasSourceConflict: hasSourceConflict(plugin, installs: installs),
            hasLocalChanges: await hasLocalChanges(installs, place: place),
            vendorDemands: place?.vendorDemands(files: reader.files)
        )
        WegaLog.info(.scanner, Self.logLine(for: facts))
        return facts
    }

    // MARK: - Private

    /// Only what could be told, never a name or a path.
    private static func logLine(for facts: AIToolsAdmissionFacts) -> String {
        func word(_ fact: Bool?) -> String { fact.map { $0 ? "yes" : "no" } ?? "unknown" }
        return "Claude Code plugin facts: source conflict \(word(facts.hasSourceConflict)), "
            + "local changes \(word(facts.hasLocalChanges)), "
            + "vendor demands \(word(facts.vendorDemands.map { !$0.isEmpty }))"
    }

    /// `nil` when the plugin is not installed for the user.
    private func row(of plugin: AIToolsPluginIdentity) async throws -> (AIToolsPlugin, [AIToolsCatalog])? {
        switch try await reader.check(commandFound: false, at: Date()) {
        case .result(let result):
            result.plugins.first { $0.id == .plugin(plugin) }.map { ($0, result.catalogs) }
        case .notFound:
            nil
        case .failed(let failure):
            throw failure
        }
    }

    /// Empty when the list cannot be read or does not name the plugin.
    private func installs(of plugin: AIToolsPluginIdentity) -> [ClaudeInstalledPlugins.Entry] {
        let list = try? reader.pluginList(commandFound: false)
        return list?.entries.filter { $0.id == .plugin(plugin) } ?? []
    }

    private func contentChanges(of plugin: AIToolsPluginIdentity) -> AIToolsContentChanges {
        guard let place = catalogPlace(of: plugin),
              let target = place.pluginFolder(files: reader.files),
              let installed = installs(of: plugin).agreed.flatMap(folder(of:)) else { return .unverified }
        let found = ContentComparison.changes(from: installed, to: target, files: reader.files)
        // What the entry itself brings lies in neither folder.
        return place.entryHoldsContent ? AIToolsContentChanges(changes: found.changes, isComplete: false) : found
    }

    func folder(of install: ClaudeInstalledPlugins.Entry) -> ClaudeProfileFiles.Folder? {
        install.installPath.flatMap { try? reader.files.folder(at: $0) }
    }
}

extension [ClaudeInstalledPlugins.Entry] {
    /// The install that all entries of one plugin describe; `nil` when they differ or there is none.
    var agreed: ClaudeInstalledPlugins.Entry? {
        allSatisfy { $0 == first } ? first : nil
    }
}
