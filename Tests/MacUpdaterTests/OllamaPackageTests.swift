import Foundation
import MacUpdaterCore
import Testing

@Suite("Homebrew copies of Ollama")
struct OllamaPackageTests {
    @Test func theFormulaAndTheAppAreFoundBySeparateLinks() throws {
        let brew = try FakeOllamaBrew()
        defer { brew.remove() }
        try brew.installFormula(version: "0.40.2")
        try brew.installCask(version: "0.40.1", bundle: "com.electron.ollama", stated: "0.40.3")

        let packages = brew.packages()

        #expect(packages == [
            OllamaPackage(kind: .formula, name: "ollama", version: "0.40.2"),
            OllamaPackage(kind: .cask, name: "ollama-app", version: "0.40.3"),
        ])
        #expect(packages.map(\.updateKey) == ["f:ollama", "c:ollama-app"])
    }

    @Test func aProgramOutsideTheCellarIsNotTheFormula() throws {
        let brew = try FakeOllamaBrew()
        defer { brew.remove() }
        try brew.executable("own/bin/ollama")
        try brew.link("brew/opt/ollama", to: "own")

        #expect(brew.packages().isEmpty)
    }

    @Test func anotherAppOrAMissingOneIsNotTheCask() throws {
        let brew = try FakeOllamaBrew()
        defer { brew.remove() }
        try brew.installCask(version: "1", bundle: "com.example.other", stated: "1")
        #expect(brew.packages().isEmpty)

        try brew.link("brew/Caskroom/ollama-app/2/Ollama.app", to: "Applications/Gone.app")
        #expect(brew.packages().isEmpty)
    }

    @Test func withoutHomebrewThereIsNoCopy() {
        #expect(OllamaPackage.installed(brewPrefix: nil).isEmpty)
    }
}

private struct FakeOllamaBrew {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ollama-brew-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: root.appending(path: "brew"), withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func packages() -> [OllamaPackage] {
        OllamaPackage.installed(brewPrefix: root.appending(path: "brew"))
    }

    func executable(_ path: String) throws {
        try write(path, "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appending(path: path).path)
    }

    func link(_ path: String, to target: String) throws {
        let link = root.appending(path: path)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appending(path: target))
    }

    func installFormula(version: String) throws {
        try executable("brew/Cellar/ollama/\(version)/bin/ollama")
        try link("brew/opt/ollama", to: "brew/Cellar/ollama/\(version)")
    }

    func installCask(version: String, bundle: String, stated: String) throws {
        try write("Applications/Ollama.app/Contents/Info.plist", """
            <plist><dict><key>CFBundleIdentifier</key><string>\(bundle)</string>\
            <key>CFBundleShortVersionString</key><string>\(stated)</string></dict></plist>
            """)
        try link("brew/Caskroom/ollama-app/\(version)/Ollama.app", to: "Applications/Ollama.app")
    }

    private func write(_ path: String, _ text: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
}
