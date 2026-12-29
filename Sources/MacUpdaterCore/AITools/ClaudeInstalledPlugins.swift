import Foundation

/// The kind of problem only: a failed check never carries what a file holds.
extension AIToolsCheckFailure: Error {}

/// A value of a file another program writes. What is not of the expected type is `nil`, so it fails alone.
struct ClaudeTolerant<Value: Decodable>: Decodable {
    let value: Value?

    init(_ value: Value?) {
        self.value = value
    }

    init(from decoder: any Decoder) {
        value = try? Value(from: decoder)
    }
}

/// The installs of `installed_plugins.json`.
public struct ClaudeInstalledPlugins: Equatable, Sendable {
    /// One install of the user's scope, or one whose identity cannot be told.
    public struct Entry: Equatable, Sendable {
        public let id: AIToolsPluginID
        public let facts: AIToolsInstalledFacts
        public let installPath: String?
    }

    public let entries: [Entry]
    /// One element for each install of another scope than the user's.
    public let otherScopes: [AIToolsScope]

    public var otherScopesAreProjectsOnly: Bool {
        otherScopes.allSatisfy { $0 == .project || $0 == .local }
    }

    private struct Frame: Decodable {
        let version: Int
        let plugins: [String: ClaudeTolerant<[ClaudeTolerant<Install>]>]
    }

    /// The project path of an install has no property here, so it is never read.
    private struct Install: Decodable {
        let scope: ClaudeTolerant<String>?
        let version: ClaudeTolerant<String>?
        let gitCommitSha: ClaudeTolerant<String>?
        let installPath: ClaudeTolerant<String>?
    }

    /// Fails only for a damaged frame. Entries come in the order of their keys, so that the place
    /// that tells two incomplete entries apart stays the same between checks.
    public static func decode(_ data: Data) throws(AIToolsCheckFailure) -> Self {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data), frame.version == 2 else {
            throw .damagedData
        }
        var entries: [Entry] = []
        var otherScopes: [AIToolsScope] = []
        var position = 0
        for (key, installs) in frame.plugins.sorted(by: { $0.key < $1.key }) {
            // A value that is no list is still one entry under this key.
            for install in installs.value ?? [ClaudeTolerant(nil)] {
                let fields = install.value
                let scope = fields?.scope?.value.flatMap { $0.isEmpty ? nil : AIToolsScope(name: $0) }
                let identity = scope.flatMap { AIToolsPluginIdentity(key: key, scope: $0) }
                if let identity, identity.scope != .user {
                    otherScopes.append(identity.scope)
                } else {
                    entries.append(Entry(
                        id: identity.map(AIToolsPluginID.plugin) ?? .incomplete(text: textWithoutPath(key), position: position),
                        facts: AIToolsInstalledFacts(
                            version: fields?.version?.value,
                            gitCommitSha: fields?.gitCommitSha?.value
                        ),
                        installPath: fields?.installPath?.value
                    ))
                }
                position += 1
            }
        }
        return Self(entries: entries, otherScopes: otherScopes)
    }

    /// A key that is a path keeps its last component only, and a path after an `@` is cut off.
    private static func textWithoutPath(_ key: String) -> String {
        if AIToolsPathText.isPath(key) {
            return CleanupPathText.components(of: key).last ?? ""
        }
        let cut = key.indices.first { key[$0] == "@" && AIToolsPathText.isPath(String(key[key.index(after: $0)...])) }
        return cut.map { String(key[...$0]) } ?? key
    }
}
