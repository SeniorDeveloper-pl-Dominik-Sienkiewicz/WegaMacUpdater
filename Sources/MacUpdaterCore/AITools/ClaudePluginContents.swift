import Foundation

/// How many skills, agents and hook events an installed copy holds, told from Claude Code's folder
/// layout.
enum ClaudePluginContents {
    /// `nil` for `installPath` when no single install folder is known. A count that the layout cannot
    /// answer is unknown, never 0.
    static func count(at installPath: String?, files: ClaudeProfileFiles) -> AIToolsContents {
        guard let installPath,
              let install = try? files.folder(at: installPath),
              (try? files.names(in: install)) != nil,
              let manifest = files.manifest(ofPluginAt: ".", in: install) else { return .unknown }
        func namesOwnPlace(_ part: String) -> Bool {
            let place = manifest[part]
            return place is String || place is [Any] || place is [String: Any]
        }
        return AIToolsContents(
            skills: namesOwnPlace("skills") ? nil : count(in: "skills", of: install, files: files) { "\($0)/SKILL.md" },
            agents: namesOwnPlace("agents") ? nil : count(in: "agents", of: install, files: files) {
                $0.hasSuffix(".md") ? $0 : nil
            },
            hooks: namesOwnPlace("hooks") ? nil : hookEvents(of: install, files: files)
        )
    }

    /// The names in `directory` for which `file` gives a file that is there. A missing folder holds
    /// none; a name that leads out of the install or may not be read leaves the count unknown.
    private static func count(
        in directory: String,
        of install: ClaudeProfileFiles.Folder,
        files: ClaudeProfileFiles,
        file: (String) -> String?
    ) -> Int? {
        do throws(ClaudeProfileFiles.Refusal) {
            var count = 0
            for name in try files.names(in: files.folder(directory, in: install)) where !name.hasPrefix(".") {
                guard let path = file(name) else { continue }
                do throws(ClaudeProfileFiles.Refusal) {
                    _ = try files.read("\(directory)/\(path)", in: install)
                    count += 1
                } catch {
                    guard error == .missing || error == .notRegular else { throw error }
                }
            }
            return count
        } catch {
            return error == .missing ? 0 : nil
        }
    }

    private static func hookEvents(of install: ClaudeProfileFiles.Folder, files: ClaudeProfileFiles) -> Int? {
        do throws(ClaudeProfileFiles.Refusal) {
            let declared = try files.object(at: "hooks/hooks.json", in: install)
            return (declared?["hooks"] as? [String: Any])?.count
        } catch {
            return error == .missing ? 0 : nil
        }
    }
}

extension ClaudeProfileFiles {
    /// The JSON object a file holds; `nil` when it holds something else.
    func object(at relative: String, in folder: Folder) throws(Refusal) -> [String: Any]? {
        let data = try read(relative, in: folder)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// The manifest of the plugin at `path`: empty when it has none, which is allowed, and `nil` when
    /// the one it has is damaged or cannot be read.
    func manifest(ofPluginAt path: String, in folder: Folder) -> [String: Any]? {
        do throws(Refusal) {
            return try object(at: "\(path)/.claude-plugin/plugin.json", in: folder)
        } catch {
            return error == .missing ? [:] : nil
        }
    }
}
