import Foundation

/// A temporary home folder with a Claude Code profile in `.claude`, built from the samples in
/// `MacUpdaterTests/Fixtures`. Every path it takes is relative to `home`.
public struct ClaudeProfileFixture: Sendable {
    public enum Failure: Error {
        case noCanonicalPath(String)
    }

    public let home: URL

    /// An empty home folder.
    public init(_ label: String) throws {
        let created = FileManager.default.temporaryDirectory
            .appendingPathComponent("wega-claude-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: false)
        // The temporary folder sits behind a link; a path written into a sample must be the real one.
        guard let resolved = realpath(created.path, nil) else { throw Failure.noCanonicalPath(created.path) }
        defer { free(resolved) }
        home = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }

    /// One GitHub catalog and one folder catalog; `formatter` is older than its catalog, has an old
    /// cache copy, 22 skills, 3 agents and 2 hook events; `reviewer` (turned off) matches its
    /// catalog by revision; `notes` states no version; `deploy` belongs to a project.
    public static func standard(_ label: String) throws -> ClaudeProfileFixture {
        let fixture = try ClaudeProfileFixture(label)
        let catalog = ".claude/plugins/marketplaces/sample-tools"
        let formatter = ".claude/plugins/cache/sample-tools/formatter"
        try fixture.writeSample("claude-installed-plugins.json", to: ".claude/plugins/installed_plugins.json")
        try fixture.writeSample("claude-known-marketplaces.json", to: ".claude/plugins/known_marketplaces.json")
        try fixture.writeSample("claude-marketplace-sha-entry.json", to: "\(catalog)/.claude-plugin/marketplace.json")
        try fixture.write(
            #"{ "enabledPlugins": { "formatter@sample-tools": true, "reviewer@sample-tools": false, "notes@sample-tools": true } }"#,
            to: ".claude/settings.json"
        )
        try fixture.write(#"{ "name": "formatter", "version": "1.10.0" }"#, to: "\(catalog)/plugins/formatter/.claude-plugin/plugin.json")
        try fixture.write(#"{ "name": "notes" }"#, to: "\(catalog)/plugins/notes/.claude-plugin/plugin.json")
        for version in ["1.8.0", "1.9.0"] {
            try fixture.write(
                "{ \"name\": \"formatter\", \"version\": \"\(version)\" }",
                to: "\(formatter)/\(version)/.claude-plugin/plugin.json"
            )
        }
        for number in 1...22 {
            try fixture.write("---\nname: skill-\(number)\n---\n", to: "\(formatter)/1.9.0/skills/skill-\(number)/SKILL.md")
        }
        for number in 1...3 {
            try fixture.write("---\nname: agent-\(number)\n---\n", to: "\(formatter)/1.9.0/agents/agent-\(number).md")
        }
        try fixture.write(#"{ "hooks": { "PreToolUse": [], "Stop": [] } }"#, to: "\(formatter)/1.9.0/hooks/hooks.json")
        for plugin in ["reviewer/2.3.1", "notes/unknown"] {
            try fixture.write("{}", to: ".claude/plugins/cache/sample-tools/\(plugin)/.claude-plugin/plugin.json")
        }
        return fixture
    }

    public func write(_ text: String, to path: String) throws {
        let file = try prepared(path)
        try Data(text.utf8).write(to: file)
    }

    /// Writes a sample, with `__PROFILE__` replaced by the profile folder of this home.
    public func writeSample(_ name: String, to path: String) throws {
        let sample = try PackageSourceLocator.read("Tests/MacUpdaterTests/Fixtures/\(name)")
        try write(sample.replacingOccurrences(of: "__PROFILE__", with: home.appendingPathComponent(".claude").path), to: path)
    }

    /// Puts a symbolic link to `target` at `path`.
    public func link(_ path: String, to target: URL) throws {
        let file = try prepared(path)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
    }

    public func setPermissions(_ permissions: Int, at path: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url(path).path)
    }

    public func remove(_ path: String) throws {
        try FileManager.default.removeItem(at: url(path))
    }

    /// The modification date and the content of everything below `home`, by relative path.
    /// Links are recorded by their destination and not followed.
    public func fingerprint() -> [String: String] {
        var entries: [String: String] = [:]
        Self.walk(home, as: ".") { item, path, attributes in
            let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
            let content: String? = switch attributes[.type] as? FileAttributeType {
            case .typeSymbolicLink?: try? FileManager.default.destinationOfSymbolicLink(atPath: item.path)
            case .typeDirectory?: "folder"
            default: (try? Data(contentsOf: item))?.base64EncodedString()
            }
            entries[path] = "\(modified) \(content ?? "unreadable")"
        }
        return entries
    }

    /// Removes the home folder, also after a test took permissions away.
    public func tearDown() {
        Self.walk(home, as: ".") { item, _, attributes in
            guard attributes[.type] as? FileAttributeType == .typeDirectory else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: item.path)
        }
        try? FileManager.default.removeItem(at: home)
    }

    private func url(_ path: String) -> URL {
        home.appendingPathComponent(path)
    }

    private func prepared(_ path: String) throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return file
    }

    /// Visits `item` before its children, so that `visit` can open a folder first.
    private static func walk(_ item: URL, as path: String, _ visit: (URL, String, [FileAttributeKey: Any]) -> Void) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: item.path) else { return }
        visit(item, path, attributes)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { return }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: item.path)) ?? [] {
            walk(item.appendingPathComponent(name), as: path == "." ? name : "\(path)/\(name)", visit)
        }
    }
}
