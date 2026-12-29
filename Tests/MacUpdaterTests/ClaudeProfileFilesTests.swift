import Darwin
import Foundation
import Testing
@testable import MacUpdaterCore

/// The profile's own files name the folders Wega reads next, and anyone could have written them.
/// Every test has a home folder of its own, with a small profile and something worth hiding beside it.
@Suite("Opening the files of a Claude Code profile")
struct ClaudeProfileFilesTests {
    private typealias Refusal = ClaudeProfileFiles.Refusal

    @Test func aPathOrALinkThatLeavesTheProfileIsRefused() throws {
        let home = try CleanupTempHome()
        let profile = home.url(".claude").path
        try home.file(".claude/plugins/catalog/list.json", text: "catalog")
        try home.file(".claude-other/list.json", text: "secret")
        try home.file("\u{301}accent/list.json", text: "secret")
        try home.symlink(".claude/plugins/absolute-link", to: home.url(".claude-other").path)
        try home.symlink(".claude/plugins/relative-link", to: "../../.claude-other")
        try home.symlink(".claude/plugins/inner-link", to: home.url(".claude/plugins/catalog").path)
        let files = ClaudeProfileFiles(home: home.home)

        for path in [
            home.url(".claude-other").path, home.home.path, home.url("nothing-here").path,
            profile + "/../.claude-other", profile + "/plugins/absolute-link", profile + "/plugins/relative-link",
            profile + "/../\u{301}accent", ".claude/plugins/catalog", "~/.claude/plugins/catalog",
        ] {
            #expect(throws: Refusal.outside, "\(path)") { try files.folder(at: path) }
        }

        let catalog = try files.folder(at: profile + "/plugins/catalog")
        #expect(try files.folder(at: profile + "/plugins/inner-link") == catalog)
        #expect(try files.read("list.json", in: catalog) == Data("catalog".utf8))

        try FileManager.default.removeItem(atPath: profile + "/plugins/catalog")
        try home.symlink(".claude/plugins/catalog", to: home.url(".claude-other").path)
        #expect(throws: Refusal.outside, "a link put there after the check") { try files.read("list.json", in: catalog) }
        #expect(throws: Refusal.unreadable, "a link put there after the check") { try files.names(in: catalog) }
    }

    @Test func aRelativePathStaysInTheFolderItStartsFrom() throws {
        let home = try CleanupTempHome()
        try home.file(".claude/plugins/one/plugin/list.json", text: "one")
        try home.file(".claude/plugins/two/list.json", text: "two")
        try home.symlink(".claude/plugins/one/to-two", to: "../two")
        try home.symlink(".claude/plugins/one/to-plugin", to: "plugin")
        let files = ClaudeProfileFiles(home: home.home)
        let one = try files.folder(at: home.url(".claude/plugins/one").path)

        for path in ["../two", "plugin/../../two", "to-two", home.url(".claude/plugins/one/plugin").path] {
            #expect(throws: Refusal.outside, "\(path)") { try files.folder(path, in: one) }
            #expect(throws: Refusal.outside, "\(path)") { try files.read(path + "/list.json", in: one) }
        }
        let plugin = try files.folder("./plugin", in: one)
        #expect(try files.folder("to-plugin", in: one) == plugin)
        #expect(try files.folder("./", in: one) == one)
        #expect(try files.read("to-plugin/list.json", in: one) == Data("one".utf8))
        #expect(try files.names(in: one).sorted() == ["plugin", "to-plugin", "to-two"])
    }

    @Test func anotherToolsFolderKeepsTheSameLimits() throws {
        let home = try CleanupTempHome()
        try home.file("tool/skills/review/SKILL.md", text: "review")
        try home.file("secret/SKILL.md", text: "secret")
        try home.symlink("tool/skills/linked", to: "review")
        try home.symlink("tool/skills/escaping", to: "../../secret")
        let files = ClaudeProfileFiles(root: home.url("tool"))

        let skills = try files.folder(at: home.url("tool/skills").path)
        let review = try files.folder("review", in: skills)
        #expect(try files.read("SKILL.md", in: review) == Data("review".utf8))
        #expect(try files.folder("linked", in: skills).path == review.path)
        #expect(throws: Refusal.outside) { try files.folder("escaping", in: skills) }
        #expect(throws: Refusal.outside) { try files.folder(at: home.url("secret").path) }
    }

    @Test func theThreeFixedFilesOpenAlsoThroughALink() throws {
        let home = try CleanupTempHome()
        try home.file("dotfiles/settings.json", text: "settings")
        try home.file("dotfiles/plugins/installed_plugins.json", text: "plugins")
        try home.file("dotfiles/plugins/known_marketplaces.json", text: "catalogs")
        try home.symlink(".claude/settings.json", to: "../dotfiles/settings.json")
        try home.symlink(".claude/plugins", to: home.url("dotfiles/plugins").path)
        try home.symlink("second/.claude", to: home.url("dotfiles").path)

        for owner in [home.home, home.url("second")] {
            let files = ClaudeProfileFiles(home: owner)
            #expect(try files.read(.settings) == Data("settings".utf8), "\(owner.path)")
            #expect(try files.read(.pluginList) == Data("plugins".utf8), "\(owner.path)")
            #expect(try files.read(.catalogList) == Data("catalogs".utf8), "\(owner.path)")
        }
        let linked = ClaudeProfileFiles(home: home.url("second"))
        let plugins = try linked.folder(at: home.url("second/.claude/plugins").path)
        #expect(try linked.read("installed_plugins.json", in: plugins) == Data("plugins".utf8), "inside a profile that is itself a link")
    }

    @Test func onlyRegularFilesUpToSixteenMegabytesAreRead() throws {
        let sixteenMegabytes = 16 * 1024 * 1024
        let home = try CleanupTempHome()
        try home.directory(".claude/plugins/installed_plugins.json")
        try home.symlink(".claude/plugins/known_marketplaces.json", to: "/dev/null")
        try #require(mkfifo(home.url(".claude/pipe").path, 0o600) == 0)
        try makeSocket(at: home.url(".claude/socket"))
        try sparseFile(at: home.file(".claude/full.json"), size: sixteenMegabytes)
        try sparseFile(at: home.file(".claude/over.json"), size: sixteenMegabytes + 1)
        let files = ClaudeProfileFiles(home: home.home)
        let profile = try files.folder(at: home.url(".claude").path)

        #expect(throws: Refusal.notRegular, "a folder") { try files.read(.pluginList) }
        #expect(throws: Refusal.notRegular, "a device") { try files.read(.catalogList) }
        #expect(throws: Refusal.notRegular, "a pipe nobody writes to") { try files.read("pipe", in: profile) }
        #expect(throws: Refusal.notRegular, "a socket") { try files.read("socket", in: profile) }
        #expect(try files.read("full.json", in: profile).count == sixteenMegabytes)
        #expect(throws: Refusal.tooLarge) { try files.read("over.json", in: profile) }

        let grown = try FileHandle(forReadingFrom: home.file("grown.json", size: 11))
        #expect(throws: Refusal.tooLarge, "a file that grew after its size was checked") {
            try ClaudeProfileFiles.bytes(of: grown, upTo: 10)
        }
        #expect(try grown.offset() == 10, "nothing past the limit is read")
    }

    @Test func missingAndWithoutPermissionAreToldApart() throws {
        let home = try CleanupTempHome()
        let files = ClaudeProfileFiles(home: home.home)
        #expect(throws: Refusal.missing) { try files.read(.settings) }
        #expect(throws: Refusal.missing) { try files.folder(at: home.url(".claude/plugins").path) }

        try home.file(".claude/settings.json", text: "{}")
        try home.file(".claude/plugins/catalog/list.json", text: "{}")
        let plugins = try files.folder(at: home.url(".claude/plugins").path)
        let catalog = try files.folder("catalog", in: plugins)
        #expect(throws: Refusal.missing) { try files.read("gone.json", in: catalog) }
        #expect(throws: Refusal.missing) { try files.folder("gone", in: plugins) }
        #expect(throws: Refusal.missing, "a file is no folder") { try files.folder("list.json", in: catalog) }
        #expect(throws: Refusal.missing, "no name holds a NUL") { try files.read("list.json\0", in: catalog) }

        try home.withoutPermission(at: ".claude/settings.json") {
            #expect(throws: Refusal.noPermission) { try files.read(.settings) }
        }
        try home.withoutPermission(at: ".claude/plugins/catalog") {
            #expect(throws: Refusal.noPermission) { try files.read("list.json", in: catalog) }
            #expect(throws: Refusal.noPermission) { try files.names(in: catalog) }
        }
        try home.withoutPermission(at: ".claude") {
            #expect(throws: Refusal.noPermission) { try files.read(.pluginList) }
            #expect(throws: Refusal.noPermission) { try files.folder(at: home.url(".claude/plugins/catalog").path) }
        }
    }

    private func sparseFile(at url: URL, size: Int) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
    }

    /// A socket's address holds about a hundred bytes, fewer than the path of a test's home folder,
    /// so the socket gets a short path first and is moved.
    private func makeSocket(at url: URL) throws {
        let short = FileManager.default.temporaryDirectory.appending(path: String(UUID().uuidString.prefix(8))).path
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        try #require(short.utf8.count < MemoryLayout.size(ofValue: address.sun_path))
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: short.utf8) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(descriptor) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        try #require(bound == 0)
        try #require(rename(short, url.path) == 0)
    }
}

extension CleanupTempHome {
    /// Runs `body` while nobody may read or enter `relative`, then restores its mode.
    func withoutPermission(at relative: String, _ body: () throws -> Void) throws {
        let path = url(relative).path
        let mode = try #require(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions])
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path) }
        try body()
    }
}
