import Foundation

/// The skills of this Mac sorted into installs. A folder reached from several places is one
/// install; folders that only share a name, or what they hold, stay apart.
///
/// Like `AIToolsSkill` it holds paths, so it is kept in memory only.
public struct SkillGroups: Equatable, Sendable {
    public struct Install: Equatable, Sendable {
        /// The canonical location, which alone identifies the install.
        public let folder: String
        public let places: [AIToolsSkill]

        /// The agents whose own folder or plugin lists the install. Which agents also read the
        /// shared folder is not told by a place.
        public var agents: [AIToolsAgent] {
            Set(places.compactMap(\.agent)).sorted { $0.rawValue < $1.rawValue }
        }

        public var isInSharedFolder: Bool {
            places.contains { $0.agent == nil }
        }
    }

    /// One name that leads to more than one install.
    public struct Duplicate: Equatable, Sendable {
        public let name: String
        public let folders: [String]
    }

    /// A link in a skills folder that gives no skill, so there is nothing to act on.
    public struct UnresolvedLink: Equatable, Sendable {
        public let name: String
        public let agent: AIToolsAgent?
        public let reason: SkillGroupsCanonicalLocation.Refusal
    }

    public let installs: [Install]
    public let duplicates: [Duplicate]

    public init(of skills: [AIToolsSkill]) {
        installs = Dictionary(grouping: skills, by: \.folder)
            .map { folder, places in
                Install(folder: folder, places: places.sorted { Self.order($0) < Self.order($1) })
            }
            .sorted { $0.folder < $1.folder }
        duplicates = Dictionary(grouping: skills, by: \.name)
            .map { name, places in Duplicate(name: name, folders: Set(places.map(\.folder)).sorted()) }
            .filter { $0.folders.count > 1 }
            .sorted { $0.name < $1.name }
    }

    /// The links directly in `folder` that cannot be followed within the bounds of `location`,
    /// sorted by name. A folder that is not there has none.
    public static func unresolvedLinks(
        in folder: String, agent: AIToolsAgent?, location: SkillGroupsCanonicalLocation
    ) throws(SkillGroupsCanonicalLocation.Refusal) -> [UnresolvedLink] {
        let url = URL(filePath: folder, directoryHint: .notDirectory)
        let entries: [CleanupEntry]
        do {
            guard try location.fileSystem.entry(at: url) != nil else { return [] }
            let resolved = try location.resolve(folder)
            entries = try location.fileSystem.contents(of: URL(filePath: resolved, directoryHint: .isDirectory))
        } catch let refusal as SkillGroupsCanonicalLocation.Refusal {
            throw refusal
        } catch {
            throw .unreadable
        }
        return entries.filter { $0.kind == .symlink }.compactMap { entry in
            do throws(SkillGroupsCanonicalLocation.Refusal) {
                _ = try location.resolve(entry.url.path)
                return nil
            } catch {
                return UnresolvedLink(name: entry.url.lastPathComponent, agent: agent, reason: error)
            }
        }
    }

    private static func order(_ place: AIToolsSkill) -> (String, String) {
        (place.agent?.rawValue ?? "", place.name)
    }
}
