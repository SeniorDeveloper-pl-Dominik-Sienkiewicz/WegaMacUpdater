import Foundation
import Testing
@testable import MacUpdaterCore

/// Every test has a home folder of its own with the files an editor keeps.
@Suite("Reading the extensions of VS Code and Cursor")
struct EditorExtensionReaderTests {
    private static let code = "Library/Application Support/Code/User"

    @Test func anExtensionIsListedByPublisherNameVersionAndProfile() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [entry("acme.tool", "1.2.0", folder: "acme.tool-1.2.0")])

        let list = try await list(of: .vsCode, in: home)

        let found = try #require(list.extensions.first)
        #expect(list.extensions.count == 1)
        #expect(found.publisher == "acme")
        #expect(found.name == "tool")
        #expect(found.version == "1.2.0")
        #expect(found.editor == .vsCode)
        #expect(found.profile == nil)
        #expect(found.changeBlock == nil)
        #expect(found.item.key == "ai:extension:vs-code::acme.tool")
    }

    @Test func foldersThatAreUnlistedObsoleteOrGoneAreNotListed() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [
            entry("acme.kept", "1.0.0", folder: "acme.kept-1.0.0"),
            entry("acme.Removed", "1.0.0", folder: "acme.removed-1.0.0"),
        ])
        try home.directory(".vscode/extensions/acme.unlisted-1.0.0")
        try home.file(".vscode/extensions/.obsolete", text: #"{"acme.Removed-1.0.0":true}"#)
        try home.file(
            ".vscode/extensions/extensions.json",
            text: array([
                entry("acme.kept", "1.0.0", folder: "acme.kept-1.0.0"),
                entry("acme.Removed", "1.0.0", folder: "acme.removed-1.0.0"),
                entry("acme.gone", "1.0.0", folder: "acme.gone-1.0.0"),
            ])
        )

        let list = try await list(of: .vsCode, in: home)

        #expect(list.extensions.map(\.id) == ["acme.kept"])
        #expect(list.unreadableEntryCount == 0)
    }

    @Test func anEntryWithoutAnIdentityOrAVersionIsCountedAndNotListed() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [
            entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0"),
            entry("nopublisher", "1.0.0", folder: "nopublisher-1.0.0"),
            entry("acme.other", "", folder: "acme.other-1.0.0"),
        ])
        try home.file(
            ".vscode/extensions/extensions.json",
            text: array([
                entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0"),
                entry("nopublisher", "1.0.0", folder: "nopublisher-1.0.0"),
                entry("acme.other", "", folder: "acme.other-1.0.0"),
                "7",
            ])
        )

        let list = try await list(of: .vsCode, in: home)

        #expect(list.extensions.map(\.id) == ["acme.tool"])
        #expect(list.unreadableEntryCount == 3)
    }

    @Test func aProfileWithItsOwnListHasEntriesOfItsOwnAndASharingOneHasNone() async throws {
        let home = try CleanupTempHome()
        let tool = entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")
        try install(in: home, ".vscode", [tool])
        try storage(in: home, profiles: [Profile("own", "Work"), Profile("shared", "Play", shares: true)])
        try home.file("\(Self.code)/profiles/own/extensions.json", text: array([tool]))

        let list = try await list(of: .vsCode, in: home)

        #expect(list.extensions.map(\.profile) == [nil, "own"])
        #expect(Set(list.extensions.map(\.item.key)).count == 2)
        #expect(list.extensions.allSatisfy { $0.changeBlock == nil })
        #expect(list.profiles == [
            EditorExtensionProfile(id: "own", name: "Work", list: .own),
            EditorExtensionProfile(id: "shared", name: "Play", list: .sharesDefault),
        ])
        #expect(list.areProfilesReadable)
    }

    @Test func aProfileRecordedTwiceIsReadOnce() async throws {
        let home = try CleanupTempHome()
        let tool = entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")
        try install(in: home, ".vscode", [tool])
        try storage(in: home, profiles: [Profile("own", "Work"), Profile("own", "Play")])
        try home.file("\(Self.code)/profiles/own/extensions.json", text: array([tool]))

        let list = try await list(of: .vsCode, in: home)

        #expect(list.profiles.map(\.id) == ["own"])
        #expect(Set(list.extensions.map(\.item)).count == list.extensions.count)
    }

    @Test func aProfileThatCannotBeNamedToTheEditorBlocksADirectChange() async throws {
        let home = try CleanupTempHome()
        let tool = entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")
        try install(in: home, ".vscode", [tool])
        try storage(in: home, profiles: [Profile("a", "Same"), Profile("b", "Same"), Profile("c", "-x"), Profile("d", "")])
        for id in ["a", "b", "c", "d"] {
            try home.file("\(Self.code)/profiles/\(id)/extensions.json", text: array([tool]))
        }

        let list = try await list(of: .vsCode, in: home)

        let blocks = list.extensions.filter { $0.profile != nil }.map(\.changeBlock)
        #expect(blocks == Array(repeating: .noSelectableProfile, count: 4))
    }

    @Test func noExtensionIsEverCountedAsHavingAnUpdate() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")])

        let list = try await list(of: .vsCode, in: home)

        #expect(list.extensions.count == 1)
        #expect(list.extensions.count { $0.comparison == .newer } == 0)
    }

    @Test func theSameExtensionInTwoEditorsIsTwoEntriesAndCursorIsNotChanged() async throws {
        let home = try CleanupTempHome()
        let tool = entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")
        try install(in: home, ".vscode", [tool])
        try install(in: home, ".cursor", [tool])

        let code = try await list(of: .vsCode, in: home)
        let cursor = try await list(of: .cursor, in: home)

        #expect(code.extensions.map(\.editor) == [.vsCode])
        #expect(cursor.extensions.map(\.editor) == [.cursor])
        #expect(code.extensions.first?.item.key != cursor.extensions.first?.item.key)
        #expect(cursor.extensions.first?.changeBlock == .productUnconfirmed)
    }

    @Test func oneEditorsFailureLeavesTheOthersResult() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".cursor", [entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")])
        try home.file(".vscode/extensions/extensions.json", text: "{ damaged")

        #expect(await outcome(of: .vsCode, in: home) == .failed(.damagedData))
        #expect(try await list(of: .cursor, in: home).extensions.count == 1)
    }

    @Test func aMissingEditorIsNotFoundAndADamagedListOfRemovalsIsNotIgnored() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")])
        try home.file(".vscode/extensions/.obsolete", text: "{ damaged")

        #expect(await outcome(of: .vsCode, in: home) == .failed(.damagedData))
        #expect(await outcome(of: .cursor, in: home) == .notFound)
    }

    @Test func damagedProfilesLeaveTheDefaultListAndADamagedProfileListIsSaid() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")])
        try home.file("\(Self.code)/globalStorage/storage.json", text: "{ damaged")

        let unknown = try await list(of: .vsCode, in: home)
        #expect(!unknown.areProfilesReadable)
        #expect(unknown.extensions.count == 1)

        try storage(in: home, profiles: [Profile("own", "Work")])
        try home.file("\(Self.code)/profiles/own/extensions.json", text: "{ damaged")
        let damaged = try await list(of: .vsCode, in: home)
        #expect(damaged.profiles.map(\.list) == [.unreadable(.damagedData)])
        #expect(damaged.extensions.count == 1)
    }

    @Test func aProfileFolderOutsideTheEditorsFolderIsNotOpened() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [])
        try home.file("secret/extensions.json", text: array([entry("acme.tool", "1.0.0", folder: "acme.tool-1.0.0")]))
        try home.directory("\(Self.code)/profiles")
        try home.symlink("\(Self.code)/profiles/linked", to: home.url("secret").path)
        try storage(in: home, profiles: [Profile("linked", "Work"), Profile("../../escape", "Other")])

        let list = try await list(of: .vsCode, in: home)

        #expect(list.profiles.map(\.list) == [.unreadable(.damagedData), .unreadable(.damagedData)])
        #expect(list.extensions.isEmpty)
    }

    @Test func aRemoteWindowIsMarked() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [])
        try storage(in: home, profiles: [], workspaces: ["file:///a"])
        #expect(try await list(of: .vsCode, in: home).hasRemoteWindows == false)

        try storage(in: home, profiles: [], workspaces: ["file:///a", "vscode-remote://ssh-remote%2Bhost/a"])
        #expect(try await list(of: .vsCode, in: home).hasRemoteWindows)
    }

    /// Entries and `storage.json` as VS Code 1.151.1 wrote them, trimmed; the paths are not the real ones.
    @Test func anExtensionForAllProfilesIsInEveryProfileThatHasItsOwnList() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [written("wegalab.probe", "1.0.0")])
        try home.directory(".vscode/extensions/wegalab.lang-1.0.0")
        try home.file(
            ".vscode/extensions/extensions.json",
            text: array([written("wegalab.probe", "1.0.0"), written("wegalab.lang", "1.0.0", allProfiles: true)])
        )
        try writtenStorage(in: home)
        try home.file("\(Self.code)/profiles/5e6f7a8b/extensions.json", text: "[]")

        let list = try await list(of: .vsCode, in: home)

        #expect(versions(list, profile: nil) == ["wegalab.lang@1.0.0", "wegalab.probe@1.0.0"])
        // The first profile never had a list written, the second one has an empty list.
        #expect(versions(list, profile: "-1a2b3c4d") == ["wegalab.lang@1.0.0"])
        #expect(versions(list, profile: "5e6f7a8b") == ["wegalab.lang@1.0.0"])
        #expect(versions(list, profile: "77aa88bb").isEmpty)
        #expect(list.unreadableEntryCount == 0)
    }

    @Test func theCopyForAllProfilesTakesThePlaceOfAProfilesOwnCopy() async throws {
        let home = try CleanupTempHome()
        try install(in: home, ".vscode", [written("wegalab.probe", "1.0.0")])
        try home.directory(".vscode/extensions/wegalab.probe-2.0.0")
        try home.directory(".vscode/extensions/wegalab.shared-1.0.0")
        try home.file(
            ".vscode/extensions/extensions.json",
            text: array([written("wegalab.probe", "1.0.0", allProfiles: true)])
        )
        try writtenStorage(in: home)
        // A mark in a profile's own list, without the default list's, makes the editor skip the entry.
        try home.file(
            "\(Self.code)/profiles/-1a2b3c4d/extensions.json",
            text: array([written("wegalab.probe", "2.0.0"), written("wegalab.shared", "1.0.0", allProfiles: true)])
        )

        let list = try await list(of: .vsCode, in: home)

        #expect(versions(list, profile: "-1a2b3c4d") == ["wegalab.probe@1.0.0"])
        #expect(list.unreadableEntryCount == 0)
    }

    // MARK: - the files of an editor

    private struct Profile {
        let id: String
        let name: String
        let shares: Bool

        init(_ id: String, _ name: String, shares: Bool = false) {
            (self.id, self.name, self.shares) = (id, name, shares)
        }
    }

    private func written(_ id: String, _ version: String, allProfiles: Bool = false) -> String {
        let folder = "\(id)-\(version)"
        let scope = allProfiles ? #","isApplicationScoped":true"# : ""
        return #"{"identifier":{"id":"\#(id)"},"version":"\#(version)","#
            + #""location":{"$mid":1,"path":"/x/extensions/\#(folder)","scheme":"file"},"relativeLocation":"\#(folder)","#
            + #""metadata":{"installedTimestamp":1,"pinned":true,"source":"vsix"\#(scope)}}"#
    }

    private func writtenStorage(in home: CleanupTempHome) throws {
        try home.file(
            "\(Self.code)/globalStorage/storage.json",
            text: #"{"userDataProfiles":[{"location":"-1a2b3c4d","name":"Work"},{"location":"5e6f7a8b","name":"Play"},"#
                + #"{"location":"77aa88bb","name":"Sharing","useDefaultFlags":{"extensions":true}}]}"#
        )
    }

    private func versions(_ list: EditorExtensionList, profile: String?) -> [String] {
        list.extensions.filter { $0.profile == profile }.map { "\($0.id)@\($0.version)" }.sorted()
    }

    private func entry(_ id: String, _ version: String, folder: String) -> String {
        #"{"identifier":{"id":"\#(id)"},"version":"\#(version)","relativeLocation":"\#(folder)"}"#
    }

    private func array(_ entries: [String]) -> String {
        "[" + entries.joined(separator: ",") + "]"
    }

    /// Writes the default list and a folder for every entry that names one.
    private func install(in home: CleanupTempHome, _ editor: String, _ entries: [String]) throws {
        try home.file("\(editor)/extensions/extensions.json", text: array(entries))
        for entry in entries {
            guard let start = entry.range(of: #""relativeLocation":""#)?.upperBound else { continue }
            try home.directory("\(editor)/extensions/" + entry[start...].prefix { $0 != "\"" })
        }
    }

    private func storage(
        in home: CleanupTempHome,
        profiles: [Profile],
        workspaces: [String] = []
    ) throws {
        let listed = profiles.map {
            #"{"location":"\#($0.id)","name":"\#($0.name)","useDefaultFlags":{"extensions":\#($0.shares)}}"#
        }
        let windows = workspaces.map { #""\#($0)":"__default__profile__""# }.joined(separator: ",")
        try home.file(
            "\(Self.code)/globalStorage/storage.json",
            text: #"{"userDataProfiles":\#(array(listed)),"profileAssociations":{"workspaces":{\#(windows)}}}"#
        )
    }

    private func outcome(of editor: AIToolsAgent, in home: CleanupTempHome) async -> EditorExtensionOutcome? {
        await EditorExtensionReader(home: home.home).read().first { $0.editor == editor }?.outcome
    }

    private func list(of editor: AIToolsAgent, in home: CleanupTempHome) async throws -> EditorExtensionList {
        guard case .read(let list) = await outcome(of: editor, in: home) else { throw CocoaError(.fileNoSuchFile) }
        return list
    }
}
