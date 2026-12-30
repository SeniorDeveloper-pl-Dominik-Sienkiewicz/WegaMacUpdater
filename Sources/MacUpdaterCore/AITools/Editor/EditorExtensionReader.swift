import Foundation

/// Reads the extensions of VS Code and Cursor from the files the editors keep. No editor and no
/// command of one is started, and nothing is written.
public struct EditorExtensionReader: Sendable {
    /// Where one editor keeps what is read here, inside the home folder.
    private struct Editor {
        let agent: AIToolsAgent
        let extensions: String
        let user: String
        /// The `cursor` command of this Mac belongs to an app of another name, and how Cursor
        /// treats its files was not confirmed.
        let isConfirmed: Bool
    }

    private static let editors = [
        Editor(
            agent: .vsCode,
            extensions: ".vscode/extensions",
            user: "Library/Application Support/Code/User",
            isConfirmed: true
        ),
        Editor(
            agent: .cursor,
            extensions: ".cursor/extensions",
            user: "Library/Application Support/Cursor/User",
            isConfirmed: false
        ),
    ]

    private let home: URL

    public init(home: URL) {
        self.home = home
    }

    /// One report for each editor, so that the failure of one leaves the other's result.
    public func read() async -> [EditorExtensionReport] {
        Self.editors.map { EditorExtensionReport(editor: $0.agent, outcome: outcome(of: $0)) }
    }

    // MARK: - one editor

    private func outcome(of editor: Editor) -> EditorExtensionOutcome {
        let root = home.appending(path: editor.extensions, directoryHint: .isDirectory)
        let files = ClaudeProfileFiles(root: root)
        do {
            let folder = try files.folder(at: root.path)
            let present = Set(try files.names(in: folder))
            let removed = try removedFolders(files, in: folder)
            let user = userFolder(of: editor)
            let storage = user.storage()

            var list = Entries(editor: editor.agent, present: present, removed: removed)
            let block: EditorExtensionChangeBlock? = editor.isConfirmed ? nil : .productUnconfirmed
            if present.contains("extensions.json") {
                try list.add(files.read("extensions.json", in: folder), profile: nil, block: block)
            }
            // Two records of one folder would give its extensions the same keys.
            var recorded: Set<String> = []
            let profiles = (storage?.profiles ?? []).filter { recorded.insert($0.location).inserted }.map { profile in
                EditorExtensionProfile(
                    id: profile.location,
                    name: profile.name?.value,
                    list: read(profile, of: user, among: storage?.profiles ?? [], editor: editor, into: &list)
                )
            }
            return .read(EditorExtensionList(
                extensions: list.extensions,
                profiles: profiles,
                areProfilesReadable: storage != nil,
                unreadableEntryCount: list.unreadableCount,
                hasRemoteWindows: storage?.hasRemoteWindows ?? false
            ))
        } catch let refusal as ClaudeProfileFiles.Refusal {
            return refusal == .missing ? .notFound : .failed(Self.failure(refusal))
        } catch {
            return .failed(.damagedData)
        }
    }

    /// The folders the editor marked for removal. A list that cannot be read is no empty list.
    private func removedFolders(
        _ files: ClaudeProfileFiles,
        in folder: ClaudeProfileFiles.Folder
    ) throws -> Set<String> {
        let data: Data
        do throws(ClaudeProfileFiles.Refusal) {
            data = try files.read(".obsolete", in: folder)
        } catch {
            guard error == .missing else { throw error }
            return []
        }
        let marks = try JSONDecoder().decode([String: Bool].self, from: data)
        return Set(marks.filter(\.value).map { $0.key.lowercased() })
    }
}

private extension EditorExtensionReader {
    /// What the editor's `storage.json` says about profiles and windows.
    private struct Storage: Decodable {
        struct Profile: Decodable {
            struct Flags: Decodable {
                let extensions: Bool?
            }

            let location: String
            let name: ClaudeTolerant<String>?
            let useDefaultFlags: Flags?

            var sharesDefault: Bool { useDefaultFlags?.extensions == true }
        }

        /// Only the scheme of a window's address is looked at; the rest names folders and hosts.
        struct Associations: Decodable {
            let workspaces: [String: ClaudeTolerant<String>]?
        }

        let userDataProfiles: [Profile]?
        let profileAssociations: ClaudeTolerant<Associations>?

        var profiles: [Profile] { userDataProfiles ?? [] }

        var hasRemoteWindows: Bool {
            profileAssociations?.value?.workspaces?.keys.contains { $0.hasPrefix("vscode-remote:") } ?? false
        }
    }

    /// The editor's `User` folder and what it holds about profiles.
    private struct UserFolder {
        let files: ClaudeProfileFiles
        let path: String

        /// `nil` when the profiles cannot be told; an editor that never saved any has none.
        func storage() -> Storage? {
            do {
                let data = try files.read("globalStorage/storage.json", in: files.folder(at: path))
                return try JSONDecoder().decode(Storage.self, from: data)
            } catch ClaudeProfileFiles.Refusal.missing {
                return Storage(userDataProfiles: nil, profileAssociations: nil)
            } catch {
                return nil
            }
        }

        func extensionList(of profile: String) throws -> Data {
            // The identifier is one folder's name; anything else would name another place.
            guard !["", ".", ".."].contains(profile), !profile.contains("/") else {
                throw ClaudeProfileFiles.Refusal.outside
            }
            return try files.read("profiles/\(profile)/extensions.json", in: files.folder(at: path))
        }
    }

    /// The extensions gathered from the lists of one editor.
    private struct Entries {
        private struct Entry: Decodable {
            struct Identifier: Decodable {
                let id: String
            }

            struct Location: Decodable {
                let path: String
            }

            struct Metadata: Decodable {
                let isApplicationScoped: Bool?
            }

            let identifier: Identifier
            let version: String
            let metadata: ClaudeTolerant<Metadata>?
            let relativeLocation: ClaudeTolerant<String>?
            let location: ClaudeTolerant<Location>?

            var folder: String? {
                relativeLocation?.value ?? location?.value.flatMap { CleanupPathText.components(of: $0.path).last }
            }
        }

        let editor: AIToolsAgent
        /// The names in the editor's extensions folder.
        let present: Set<String>
        /// The folders marked for removal, in lower case.
        let removed: Set<String>
        private(set) var extensions: [EditorExtension] = []
        private(set) var unreadableCount = 0
        /// The default list's extensions the editor shows in every profile.
        private var forAllProfiles: [EditorExtension] = []

        /// Fails, adding nothing, when `data` is no list. The default list is added first.
        ///
        /// A profile's list is what the editor shows there: the default list's extensions for all
        /// profiles take the place of its own copies, and its own entries marked so are skipped.
        mutating func add(_ data: Data, profile: String?, block: EditorExtensionChangeBlock?) throws {
            var listed: Set<String> = []
            let replaced = Set(profile == nil ? [] : forAllProfiles.map { $0.id.lowercased() })
            for element in try JSONDecoder().decode([ClaudeTolerant<Entry>].self, from: data) {
                guard let entry = element.value, let folder = entry.folder,
                      let (publisher, name) = Self.identity(entry.identifier.id),
                      AIToolsFact.reading(entry.version) != nil else {
                    unreadableCount += 1
                    continue
                }
                let isForAllProfiles = entry.metadata?.value?.isApplicationScoped == true
                guard present.contains(folder), !removed.contains(folder.lowercased()),
                      profile == nil || !(isForAllProfiles || replaced.contains(entry.identifier.id.lowercased()))
                else { continue }
                // Two entries of one extension would share a key; which one the editor loads is unknown.
                guard listed.insert(entry.identifier.id.lowercased()).inserted else {
                    unreadableCount += 1
                    continue
                }
                let found = EditorExtension(
                    publisher: publisher,
                    name: name,
                    version: entry.version,
                    editor: editor,
                    profile: profile,
                    changeBlock: block
                )
                extensions.append(found)
                if profile == nil, isForAllProfiles { forAllProfiles.append(found) }
            }
            if let profile { addForAllProfiles(to: profile, block: block) }
        }

        mutating func addForAllProfiles(to profile: String, block: EditorExtensionChangeBlock?) {
            extensions += forAllProfiles.map {
                EditorExtension(
                    publisher: $0.publisher,
                    name: $0.name,
                    version: $0.version,
                    editor: editor,
                    profile: profile,
                    changeBlock: block
                )
            }
        }

        private static func identity(_ id: String) -> (String, String)? {
            let parts = id.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, !parts.contains(""), !id.contains("/") else { return nil }
            return (parts[0], parts[1])
        }
    }

    private func userFolder(of editor: Editor) -> UserFolder {
        let root = home.appending(path: editor.user, directoryHint: .isDirectory)
        return UserFolder(files: ClaudeProfileFiles(root: root), path: root.path)
    }

    /// Reads a profile's own list into `entries` and says which list the profile has.
    private func read(
        _ profile: Storage.Profile,
        of user: UserFolder,
        among profiles: [Storage.Profile],
        editor: Editor,
        into entries: inout Entries
    ) -> EditorExtensionProfileList {
        guard !profile.sharesDefault else { return .sharesDefault }
        let block = Self.block(for: profile, among: profiles, editor: editor)
        do {
            try entries.add(user.extensionList(of: profile.location), profile: profile.location, block: block)
            return .own
        } catch ClaudeProfileFiles.Refusal.missing {
            // A profile nothing was installed in has no list.
            entries.addForAllProfiles(to: profile.location, block: block)
            return .own
        } catch let refusal as ClaudeProfileFiles.Refusal {
            return .unreadable(Self.failure(refusal))
        } catch {
            return .unreadable(.damagedData)
        }
    }

    /// A command takes a profile by its name, so the name must be its own and not read as an option.
    private static func block(
        for profile: Storage.Profile,
        among profiles: [Storage.Profile],
        editor: Editor
    ) -> EditorExtensionChangeBlock? {
        guard editor.isConfirmed else { return .productUnconfirmed }
        guard let name = profile.name?.value, !name.isEmpty, !name.hasPrefix("-"),
              profiles.count(where: { $0.name?.value == name }) == 1 else { return .noSelectableProfile }
        return nil
    }

    private static func failure(_ refusal: ClaudeProfileFiles.Refusal) -> AIToolsCheckFailure {
        refusal == .noPermission ? .noPermission : .damagedData
    }
}
