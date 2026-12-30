import CryptoKit
import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("The volume that holds the models of Ollama")
struct OllamaModelsSpaceTests {
    @Test(arguments: [
        ("m:1b", "manifests/registry.ollama.ai/library/m/1b"),
        ("team/m:1b", "manifests/registry.ollama.ai/team/m/1b"),
        ("m:1b", "manifests/ollama.com/library/m/1b"),
        ("m:1b", "manifests-v2/ollama.com/library/m/1b"),
        ("example.invalid:5000/team/m:1b", "manifests/example.invalid:5000/team/m/1b"),
        ("example.invalid:5000/team/m:1b", "manifests-v2/example.invalid%3A5000/team/m/1b"),
    ])
    func aFolderIsProvenByTheManifestOfAListedModel(name: String, path: String) throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/\(path)", "content")

        #expect(disk.measured([model(name, digest)], ["other", "big"]) == .found(freeBytes: 7))
        #expect(disk.measured([model(name, "sha256:\(digest.uppercased())")], ["big"]) == .found(freeBytes: 7))
    }

    @Test func otherContentOrNoFileProvesNothing() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "content")

        #expect(disk.measured([model("m:1b", String(repeating: "0", count: 64))], ["big"]) == .folderUnknown)
        #expect(disk.measured([model("m:1b", nil)], ["big"]) == .folderUnknown)
        #expect(disk.measured([model("m:2b", digest)], ["big"]) == .folderUnknown)
        #expect(disk.measured([model("m:1b", digest), model("n:1b", digest)], ["big"]) == .folderUnknown)
    }

    @Test func theNewerPlaceOfAManifestDecidesOverTheOlderOne() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let old = try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "old")
        let new = try disk.write("big/manifests-v2/ollama.com/library/m/1b", "new")

        #expect(disk.measured([model("m:1b", old)], ["big"]) == .folderUnknown)
        #expect(disk.measured([model("m:1b", new)], ["big"]) == .found(freeBytes: 7))
    }

    @Test func withoutAModelOnThisMacNothingIsProven() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/manifests/registry.ollama.ai/library/m/cloud", "content")
        let cloud = OllamaModel(name: "m:cloud", sizeInBytes: nil, digest: digest, kind: .cloudReference)

        #expect(disk.measured([], ["big"]) == .folderUnknown)
        #expect(disk.measured([cloud], ["big"]) == .folderUnknown)
    }

    @Test func twoFoldersWithTheSameModelsLeaveTheDiskUnknown() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "content")
        try disk.write("copy/manifests/registry.ollama.ai/library/m/1b", "content")
        try disk.link("same", to: "big")

        #expect(disk.measured([model("m:1b", digest)], ["big", "copy"]) == .folderUnknown)
        #expect(disk.measured([model("m:1b", digest)], ["big", "same"]) == .found(freeBytes: 7))
    }

    @Test func aNameNeverLeadsOutOfTheFolder() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("outside", "content")
        try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "content")
        try disk.link("big/manifests/registry.ollama.ai/library/m/2b", to: "outside")

        #expect(disk.measured([model("../../../../outside:x", digest)], ["big"]) == .folderUnknown)
        #expect(disk.measured([model("m:2b", digest)], ["big"]) == .folderUnknown)
    }

    @Test func theDiskOfTheDownloadsIsMeasured() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "content")
        try disk.write("elsewhere/part", "")
        try disk.link("big/blobs", to: "elsewhere")

        let space = OllamaModelsSpace.measured(for: [model("m:1b", digest)], among: [disk.url("big")]) {
            $0.lastPathComponent == "elsewhere" ? 5 : nil
        }

        #expect(space.freeBytes == 5)
    }

    @Test(arguments: [nil, 0, -1] as [Int64?])
    func aVolumeThatDoesNotTellGivesNoNumber(bytes: Int64?) {
        #expect(OllamaModelsSpace.found(freeBytes: bytes).freeBytes == nil)
    }

    @Test func aDownloadIsHeldAgainstTheProvenDiskAndNoOther() async throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let digest = try disk.write("big/manifests/registry.ollama.ai/library/m/1b", "content")
        let answer = #"{"models":[{"name":"m:1b","digest":"\#(digest)"}]}"#
        func bytes(among folders: [String], address: URL? = OllamaModelLister.defaultAddress) async -> Int64? {
            await OllamaChangeConditions.availableBytes(
                settings: OllamaSettings(address: address, modelsFolders: folders.map(disk.url)),
                transport: FakeHTTPTransport([.success(.init(data: Data(answer.utf8), status: 200, headers: [:]))]),
                probe: { _ in 7 })
        }

        #expect(await bytes(among: ["other", "big"]) == 7)
        #expect(await bytes(among: ["other"]) == nil)
        #expect(await bytes(among: ["big"], address: nil) == nil)
    }

    private func model(_ name: String, _ digest: String?) -> OllamaModel {
        OllamaModel(name: name, sizeInBytes: 1, digest: digest, kind: .local)
    }
}

private struct ModelsDisk {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ollama-models-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func url(_ path: String) -> URL {
        root.appending(path: path)
    }

    @discardableResult
    func write(_ path: String, _ text: String) throws -> String {
        let file = URL(filePath: "\(root.path)/\(path)")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func link(_ path: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(at: url(path), withDestinationURL: url(target))
    }

    func measured(_ models: [OllamaModel], _ folders: [String]) -> OllamaModelsSpace {
        OllamaModelsSpace.measured(for: models, among: folders.map(url)) { _ in 7 }
    }
}
