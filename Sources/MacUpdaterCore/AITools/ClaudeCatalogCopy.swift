import Foundation

/// The copy of a catalog Claude Code keeps on this Mac, and what it offers for each plugin it lists.
struct ClaudeCatalogCopy: Sendable {
    private enum Source: Sendable {
        /// Kept inside the catalog, at this path from its folder.
        case inside(String)
        /// Kept in a repository of its own, with the revision the entry states.
        case ownRepository(revision: String?)
        case unreadable

        init(_ value: Any?) {
            if let path = value as? String {
                self = .inside(path)
            } else if let repository = value as? [String: Any] {
                self = .ownRepository(revision: ClaudeCatalogCopy.revision(repository["sha"] as? String))
            } else {
                self = .unreadable
            }
        }
    }

    private struct Entry: Sendable {
        let source: Source
        let version: String?
    }

    private let entries: [String: Entry]
    /// A catalog may name a common root for its plugins. What its relative paths then start from was
    /// not measured.
    private let namesCommonRoot: Bool
    private let revision: String?
    private let folder: ClaudeProfileFiles.Folder
    private let files: ClaudeProfileFiles

    /// Whether a `.git` folder is seen in `folder`, whatever state the catalog file is in.
    static func isGitClone(_ folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> Bool {
        (try? files.folder(".git", in: folder)) != nil
    }

    /// `nil` when the catalog file is missing or damaged.
    static func open(_ folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> Self? {
        guard let catalog = try? files.object(at: ".claude-plugin/marketplace.json", in: folder),
              let listed = catalog["plugins"] as? [Any] else { return nil }
        var entries: [String: Entry] = [:]
        for case let entry as [String: Any] in listed {
            guard let name = entry["name"] as? String, entries[name] == nil else { continue }
            entries[name] = Entry(source: Source(entry["source"]), version: entry["version"] as? String)
        }
        let metadata = catalog["metadata"] as? [String: Any]
        return Self(
            entries: entries,
            namesCommonRoot: metadata?["pluginRoot"] is String,
            revision: revision(ofCatalogIn: folder, files: files),
            folder: folder,
            files: files
        )
    }

    /// The first source that answers wins: the plugin's manifest, the catalog entry, a revision.
    /// A source that cannot be read ends the search; a weaker one never stands in for it.
    func offer(for plugin: String) -> AIToolsCatalogOffer {
        guard let entry = entries[plugin] else { return .unavailable(.pluginNotInCatalog) }
        let fromEntry = Self.stated(entry.version, asVersion: .catalogEntryVersion, asRevision: .catalogEntryRevision)
        switch entry.source {
        case .inside(let path):
            guard !namesCommonRoot, let manifest = manifest(ofPluginAt: path) else {
                return .unavailable(.pluginUnreadableInCatalog)
            }
            let fromManifest = Self.stated(manifest["version"] as? String, asVersion: .pluginManifest, asRevision: .pluginManifest)
            return fromManifest ?? fromEntry
                ?? revision.map { .offers(.revision($0), from: .catalogRevision) } ?? .nothing
        case .ownRepository(let sha):
            return fromEntry ?? sha.map { .offers(.revision($0), from: .catalogEntryRevision) } ?? .nothing
        case .unreadable:
            return .unavailable(.pluginUnreadableInCatalog)
        }
    }

    /// `nil` when the plugin's folder is not there or leaves the catalog, or its manifest is damaged.
    private func manifest(ofPluginAt path: String) -> [String: Any]? {
        guard (try? files.folder(path, in: folder)) != nil else { return nil }
        return files.manifest(ofPluginAt: path, in: folder)
    }

    private static func stated(
        _ text: String?,
        asVersion versionSource: AIToolsEvidenceSource,
        asRevision revisionSource: AIToolsEvidenceSource
    ) -> AIToolsCatalogOffer? {
        guard let fact = AIToolsFact.reading(text) else { return nil }
        switch fact {
        case .version: return .offers(fact, from: versionSource)
        case .revision: return .offers(fact, from: revisionSource)
        }
    }

    /// The revision of the whole catalog: the ref `.git/HEAD` names, loose or packed, or the stamp of
    /// a copy made without Git. Only the named ref was measured, so any other HEAD gives none.
    private static func revision(ofCatalogIn folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> String? {
        let git: ClaudeProfileFiles.Folder
        do throws(ClaudeProfileFiles.Refusal) {
            git = try files.folder(".git", in: folder)
        } catch {
            return error == .missing ? revision(text(".gcs-sha", in: folder, files: files)) : nil
        }
        guard let head = text("HEAD", in: git, files: files), head.hasPrefix("ref: refs/") else { return nil }
        let ref = String(head.dropFirst("ref: ".count))
        do throws(ClaudeProfileFiles.Refusal) {
            return revision(trimmed(try files.read(ref, in: git)))
        } catch {
            guard error == .missing, let packed = text("packed-refs", in: git, files: files) else { return nil }
            let line = packed.split(whereSeparator: \.isNewline)
                .map { $0.split(separator: " ") }
                .first { $0.count == 2 && $0[1] == ref }
            return revision(line.map { String($0[0]) })
        }
    }

    private static func text(_ name: String, in folder: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> String? {
        (try? files.read(name, in: folder)).map(trimmed)
    }

    private static func trimmed(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func revision(_ text: String?) -> String? {
        text.flatMap { AIToolsRevision.hasForm($0) ? $0 : nil }
    }
}
