import Foundation
import MacUpdaterCore

/// Lists the skills of this Mac and tells of each whether it was changed. Nothing is written.
struct AIToolsSkillsSource: AIToolsSourceProviding {
    /// Each check reads a whole folder and may start git.
    private static let checksAtOnce = 4

    let home: URL
    /// Only folders the user chose: no project is ever searched for.
    var projectFolders: @Sendable () -> [URL] = { [] }
    var git: @Sendable () -> URL? = { AIToolsSkillsSource.commandLineGit() }
    var runner: any ProcessRunning = ProcessRunner()
    /// Whether the last update of each of these skills can be taken back; a skill without one is left out.
    /// It may also name skills that an update left without their folder, which no list can show.
    var undos: @Sendable ([AIToolsItem]) async -> [AIToolsItem: AIToolsSkillUndo] = { _ in [:] }

    var source: AIToolsSource { .skills }

    /// Without the Command Line Tools `/usr/bin/git` opens an install dialog, so it is not named.
    static func commandLineGit() -> URL? {
        CommandLineToolsChecker.status() == .installed ? URL(filePath: "/usr/bin/git") : nil
    }

    func read() async -> AIToolsSourceReading {
        var findings = AIToolsSkillsFindings()
        do {
            try await list(into: &findings)
            findings.states = await states(of: findings.skills)
            findings.undos = await undos(AIToolsSkillsText.items(of: findings))
        } catch {
            findings.isInterrupted = true
        }
        if Task.isCancelled { findings.isInterrupted = true }
        let result = findings
        return AIToolsSourceReading { AIToolsSkillsText.page(for: result) }
    }

    // MARK: - listing

    private func list(into findings: inout AIToolsSkillsFindings) async throws {
        let inventory = SkillInventory(home: home)
        let global = try await inventory.global()
        addLinks(
            below: home,
            folders: SkillInventory.skillFolders + [(".codex/skills", .codex)],
            project: nil, into: &findings
        )
        add(global, project: nil, into: &findings)
        try await addCodex(into: &findings)

        let locations = ProtectedLocationGuard(home: home, mounts: LiveMountTable())
        for folder in projectFolders() {
            // A link on the way may have changed since the folder was chosen.
            let place: URL
            do {
                place = try locations.readablePlace(of: folder)
            } catch {
                findings.problems.append(.init(place: .root, reason: Self.reason(for: error), project: folder))
                continue
            }
            let listing = try await inventory.project(at: place)
            addLinks(below: place, folders: SkillInventory.skillFolders, project: folder, into: &findings)
            add(listing, project: folder, into: &findings)
        }
    }

    private static func reason(for refusal: ProtectedLocationGuard.Refusal) -> SkillInventory.Reason {
        switch refusal {
        case .protectedLocation: .protectedLocation
        case .noPermission: .noPermission
        case .unreadable: .unreadable
        }
    }

    private func add(_ listing: SkillInventory.Listing, project: URL?, into findings: inout AIToolsSkillsFindings) {
        findings.skills += listing.skills.map { .init(skill: $0, project: project) }
        findings.managed += listing.managed.map { .init(skill: $0, project: project) }
        for problem in listing.problems {
            // A link that gives no skill has its own entry, with a more exact reason.
            if case .entry(let name, let agent) = problem.place,
               findings.links.contains(where: { $0.name == name && $0.agent == agent && $0.project == project }) {
                continue
            }
            findings.problems.append(.init(place: problem.place, reason: problem.reason, project: project))
        }
    }

    private func addCodex(into findings: inout AIToolsSkillsFindings) async throws {
        var plugins: [AIToolsCodexPlugin] = []
        switch try await CodexPluginReader(home: home).read() {
        case .result(let result): plugins = result.plugins
        case .notFound: break
        case .failed: findings.areCodexPluginsUnreadable = true
        }
        let codex = await CodexSkillReader(home: home).read(plugins: plugins)
        findings.skills += (codex.standalone + codex.plugin).map { .init(skill: $0) }
        findings.managed += codex.clientManaged.map { .init(skill: $0) }
        // The reader counts the links that already have entries of their own.
        let links = findings.links.filter { $0.agent == .codex }.count
        findings.unreadableCodexCount = max(0, codex.unreadableCount - links)
    }

    private func addLinks(
        below root: URL, folders: [(String, AIToolsAgent?)], project: URL?,
        into findings: inout AIToolsSkillsFindings
    ) {
        let location = SkillGroupsCanonicalLocation(bounds: [root.path])
        for (relative, agent) in folders {
            do throws(SkillGroupsCanonicalLocation.Refusal) {
                let links = try SkillGroups.unresolvedLinks(
                    in: root.appending(path: relative).path, agent: agent, location: location
                )
                findings.links += links.map {
                    .init(name: $0.name, agent: $0.agent, reason: $0.reason, project: project)
                }
            } catch {
                // The inventory reports its own folders; the folder of Codex is read by nobody else.
                if agent == .codex {
                    findings.problems.append(.init(place: .folder(agent: agent), reason: .unreadable, project: project))
                }
            }
        }
    }

    // MARK: - local state

    private func states(of skills: [AIToolsSkillsFindings.Found]) async -> [String: AIToolsSkillLocalState] {
        let installs = SkillGroups(of: skills.map(\.skill)).installs
        let checked = installs.map { install -> AIToolsSkill in
            let place = AIToolsSkillsText.place(of: install, found: skills.filter { $0.skill.folder == install.folder })
            return AIToolsSkill(
                name: place.name, agent: place.agent, origin: AIToolsSkillsText.origin(of: install.places),
                folder: install.folder, isLink: place.isLink
            )
        }
        let needsGit = checked.contains { if case .gitCopy = $0.origin { true } else { false } }
        let changes = AIToolsSkillLocalChanges(runner: runner, git: needsGit ? git() : nil)
        let work: [@Sendable () async -> (String, AIToolsSkillLocalState?)] = checked.map { skill in
            {
                guard !Task.isCancelled else { return (skill.folder, nil) }
                let state = await changes.state(of: skill)
                // A check cut short reads as a failed one, which it is not.
                return (skill.folder, Task.isCancelled ? nil : state)
            }
        }
        let results = await runBounded(limit: Self.checksAtOnce, work)
        return results.reduce(into: [:]) { states, result in states[result.0] = result.1 }
    }
}
