import Foundation
import MacUpdaterCore
import Testing

@Suite("Owner of an agent CLI")
struct AgentCLIScannerTests {
    @Test
    func homebrewAndNpmCopiesKeepTheirOwnVersionsAndTheActiveOneIsMarked() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.installCask("codex", version: "0.180.0", command: "codex")
        try mac.installNpm("@openai/codex", version: "0.150.0", command: "codex", prefix: "home/.npm-global")

        let scan = mac.scan(["home/.npm-global/bin", "brew/bin"])

        #expect(scan.installs.map(\.version) == ["0.150.0", "0.180.0"])
        #expect(scan.installs.map(\.owner) == [.npm(prefix: mac.real("home/.npm-global")), .homebrewCask("codex")])
        #expect(scan.installs.map(\.isActive) == [true, false])
        #expect(scan.installs.map(\.agent) == [.codex, .codex])
        #expect(scan.agentsWithUnknownActive.isEmpty)
    }

    @Test
    func vendorInstallerAndFormulaAreRecognised() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.executable("home/.local/share/claude/versions/2.1.0")
        try mac.link("home/.local/bin/claude", to: "home/.local/share/claude/versions/2.1.0")
        try mac.executable("brew/Cellar/gemini-cli/0.74.1/libexec/lib/node_modules/@google/gemini-cli/index.js")
        try mac.link("brew/bin/gemini", to: "brew/Cellar/gemini-cli/0.74.1/libexec/lib/node_modules/@google/gemini-cli/index.js")

        let scan = mac.scan(["home/.local/bin", "brew/bin"])

        #expect(scan.installs.map(\.owner) == [.vendorInstaller, .homebrewFormula("gemini-cli")])
        #expect(scan.installs.map(\.version) == ["2.1.0", "0.74.1"])
    }

    @Test(arguments: ["bin/codex", "codex"])
    func codexFromItsOwnInstallerIsRecognisedWithTheVersionOfItsFolder(file: String) throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        let releases = "home/.codex/packages/standalone/releases"
        try mac.executable("\(releases)/0.150.0-aarch64-apple-darwin/\(file)")
        try mac.link("home/.codex/packages/standalone/current", to: "\(releases)/0.150.0-aarch64-apple-darwin")
        try mac.link("home/.local/bin/codex", to: "home/.codex/packages/standalone/current/\(file)")

        let install = try #require(mac.scan(["home/.local/bin"]).installs.first)

        #expect(install.owner == .vendorInstaller)
        #expect(install.version == "0.150.0")
    }

    @Test(arguments: [
        "releases/0.150.0-aarch64-apple-darwin/tools/codex",
        "releases/nightly/bin/codex",
        "codex",
    ])
    func anotherFileInTheFolderOfTheCodexInstallerIsNotConfirmed(file: String) throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.executable("home/.codex/packages/standalone/\(file)")
        try mac.link("home/.local/bin/codex", to: "home/.codex/packages/standalone/\(file)")

        let install = try #require(mac.scan(["home/.local/bin"]).installs.first)

        #expect(install.owner == .notEstablished(.packageNotConfirmed))
    }

    @Test
    func copyKeptByAnAppBelongsToThatAppAndStatesItsBundleVersion() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        let app = "home/Library/Application Support/Claude/claude-code/2.1.358/abc/claude.app/Contents"
        try mac.executable("\(app)/MacOS/claude")
        try mac.write("\(app)/Info.plist", "<plist><dict><key>CFBundleShortVersionString</key><string>2.1.358</string></dict></plist>")
        try mac.link("home/.local/bin/claude", to: "\(app)/MacOS/claude")

        let install = try #require(mac.scan(["home/.local/bin"]).installs.first)

        #expect(install.owner == .application("Claude"))
        #expect(install.version == "2.1.358")
    }

    @Test(arguments: [
        ("home/work/app/node_modules/.bin", AgentCLIUnknownOwner.projectFolder),
        ("home/projects/tool/bin", .projectFolder),
        ("home/.asdf/shims", .versionManager),
        ("home/bin", .unknownLocation),
    ])
    func copyWithoutATrustedLinkHasNoOwnerAndNoVersion(directory: String, reason: AgentCLIUnknownOwner) throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.executable("\(directory)/codex")

        let install = try #require(mac.scan([directory], projects: ["home/projects"]).installs.first)

        #expect(install.owner == .notEstablished(reason))
        #expect(install.version == nil)
    }

    @Test(arguments: [
        ("lib/node_modules/@someone/codex", "@someone/codex"),
        ("lib/node_modules/@openai/codex", "codex-fork"),
    ])
    func npmPlaceWithAnotherPackageIsNotConfirmed(folder: String, name: String) throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.executable("home/.npm-global/\(folder)/bin/codex.js")
        try mac.write("home/.npm-global/\(folder)/package.json", #"{"name":"\#(name)","version":"9.9.9"}"#)
        try mac.link("home/.npm-global/bin/codex", to: "home/.npm-global/\(folder)/bin/codex.js")

        let install = try #require(mac.scan(["home/.npm-global/bin"]).installs.first)

        #expect(install.owner == .notEstablished(.packageNotConfirmed))
        #expect(install.version == nil)
    }

    @Test
    func copyOutsidePathIsListedButNeverActive() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.installCask("codex", version: "0.180.0", command: "codex")

        let scan = mac.scan(["home/bin"], known: ["brew/bin"])

        #expect(scan.installs.map(\.isActive) == [false])
        #expect(scan.agentsWithUnknownActive.isEmpty)
    }

    @Test
    func activeCopyStaysUnknownWithoutPathOrBehindAProtectedFolder() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.installCask("codex", version: "0.180.0", command: "codex")

        let unread = mac.scan(nil, known: ["brew/bin"])
        let hidden = mac.scan(["home/Documents/bin", "brew/bin"])

        #expect(unread.installs.map(\.isActive) == [false])
        #expect(unread.agentsWithUnknownActive == [.claudeCode, .codex, .geminiCLI])
        #expect(hidden.installs.map(\.isActive) == [false])
        #expect(hidden.agentsWithUnknownActive == [.claudeCode, .codex, .geminiCLI])
    }

    @Test
    func anotherActiveCopyIsAChangeAndAnUpgradeInPlaceIsNot() throws {
        let mac = try FakeMac()
        defer { mac.remove() }
        try mac.installCask("codex", version: "0.150.0", command: "codex")
        let first = mac.scan(["brew/bin"])

        try mac.installCask("codex", version: "0.180.0", command: "codex")
        let upgraded = mac.scan(["brew/bin"])
        try mac.installNpm("@openai/codex", version: "0.160.0", command: "codex", prefix: "home/.npm-global")
        let switched = mac.scan(["home/.npm-global/bin", "brew/bin"])
        let gone = mac.scan(["home/bin"])

        #expect(upgraded.activeChanges(since: first).isEmpty)
        #expect(switched.activeChanges(since: upgraded) == [
            AgentCLIActiveChange(
                previous: try #require(upgraded.activeInstall(of: .codex)),
                current: switched.activeInstall(of: .codex)
            ),
        ])
        #expect(gone.activeChanges(since: upgraded).map(\.current) == [nil])
        #expect(mac.scan(nil).activeChanges(since: upgraded).isEmpty)
        #expect(upgraded.activeChanges(since: mac.scan(["home/bin"])).isEmpty)
    }
}

private struct FakeMac {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "agent-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url("home"), withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func url(_ path: String) -> URL {
        root.appending(path: path)
    }

    /// The temporary folder lies behind the `/var` link.
    func real(_ path: String) -> String {
        "/private" + url(path).path
    }

    func write(_ path: String, _ text: String) throws {
        try FileManager.default.createDirectory(at: url(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url(path))
    }

    func executable(_ path: String) throws {
        try write(path, "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url(path).path)
    }

    func link(_ path: String, to target: String) throws {
        try FileManager.default.createDirectory(at: url(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url(path))
        try FileManager.default.createSymbolicLink(atPath: url(path).path, withDestinationPath: url(target).path)
    }

    func installCask(_ token: String, version: String, command: String) throws {
        let binary = "brew/Caskroom/\(token)/\(version)/bin/\(command)"
        try executable(binary)
        try link("brew/bin/\(command)", to: binary)
    }

    func installNpm(_ package: String, version: String, command: String, prefix: String) throws {
        let folder = "\(prefix)/lib/node_modules/\(package)"
        try executable("\(folder)/bin/\(command).js")
        try write("\(folder)/package.json", #"{"name":"\#(package)","version":"\#(version)"}"#)
        try link("\(prefix)/bin/\(command)", to: "\(folder)/bin/\(command).js")
    }

    func scan(_ searchPath: [String]?, projects: [String] = [], known: [String] = []) -> AgentCLIScan {
        AgentCLIScanner(
            home: url("home"),
            brewPrefix: url("brew"),
            projectFolders: projects.map(url),
            knownDirectories: known.map(url)
        ).scan(searchPath: searchPath?.map { url($0).path })
    }
}
