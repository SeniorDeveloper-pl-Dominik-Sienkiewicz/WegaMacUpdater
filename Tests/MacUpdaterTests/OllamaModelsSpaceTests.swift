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
        try disk.setTime(of: "big/manifests/registry.ollama.ai/library/m/2b", ModelsDisk.usualTime)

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

    /// The texts are what Go writes for the time of a file, down to the nanosecond.
    @Test(arguments: [
        ("2026-12-30T10:00:00.123456789+01:00", 123_456_789, true),
        ("2026-12-30T09:00:00.123456789Z", 123_456_789, true),
        ("2026-12-30T09:00:00.12Z", 120_000_000, true),
        ("2026-12-30T09:00:00Z", 0, true),
        ("2026-12-30T09:00:00.123456788Z", 123_456_789, false),
        ("2026-12-30T10:00:00.123456789Z", 123_456_789, false),
        ("2026-12-30", 0, false),
    ])
    func aCopyWrittenAtAnotherTimeIsNotTheFolderOfTheServer(text: String, nanoseconds: Int, isProven: Bool) throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let path = "big/manifests/registry.ollama.ai/library/m/1b"
        let digest = try disk.write(path, "content")
        try disk.setTime(of: path, OllamaFileTime(seconds: 1_798_621_200, nanoseconds: nanoseconds))
        let model = OllamaModel(
            name: "m:1b", sizeInBytes: 1, digest: digest, kind: .local, manifestTime: OllamaFileTime(text))

        #expect(disk.measured([model], ["big"]) == (isProven ? .found(freeBytes: 7) : .folderUnknown))
    }

    /// Ollama 0.40 keeps a link to the content and gives the time of the link.
    @Test func theTimeOfALinkedManifestIsTheOneOfTheLink() throws {
        let disk = try ModelsDisk()
        defer { disk.remove() }
        let (link, content) = ("big/manifests-v2/ollama.com/library/m/1b", "big/blobs/content")
        let digest = try disk.write(content, "content")
        try disk.write("big/manifests-v2/ollama.com/library/m/other", "other")
        try disk.link(link, to: content)
        let ofLink = OllamaFileTime(seconds: 2, nanoseconds: 2)
        let ofContent = OllamaFileTime(seconds: 1, nanoseconds: 1)
        try disk.setTime(of: link, ofLink)
        try disk.setTime(of: content, ofContent)
        func space(at time: OllamaFileTime?) -> OllamaModelsSpace {
            disk.measured(
                [OllamaModel(name: "m:1b", sizeInBytes: 1, digest: digest, kind: .local, manifestTime: time)], ["big"])
        }

        #expect(space(at: ofLink) == .found(freeBytes: 7))
        #expect(space(at: ofContent) == .folderUnknown)
        #expect(space(at: nil) == .folderUnknown)
    }

    private func model(_ name: String, _ digest: String?) -> OllamaModel {
        OllamaModel(name: name, sizeInBytes: 1, digest: digest, kind: .local, manifestTime: ModelsDisk.usualTime)
    }
}

private struct ModelsDisk {
    /// Every file gets it, so that a test of the content is not decided by the time.
    static let usualTime = OllamaFileTime(seconds: 1_700_000_000, nanoseconds: 5)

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
        try setTime(of: path, Self.usualTime)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func setTime(of path: String, _ time: OllamaFileTime) throws {
        let value = timespec(tv_sec: time.seconds, tv_nsec: time.nanoseconds)
        guard utimensat(AT_FDCWD, "\(root.path)/\(path)", [value, value], AT_SYMLINK_NOFOLLOW) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func link(_ path: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(at: url(path), withDestinationURL: url(target))
    }

    func measured(_ models: [OllamaModel], _ folders: [String]) -> OllamaModelsSpace {
        OllamaModelsSpace.measured(for: models, among: folders.map(url)) { _ in 7 }
    }
}
