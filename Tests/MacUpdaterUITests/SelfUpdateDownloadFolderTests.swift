import Foundation
import Testing
@testable import WegaMacUpdater

@Suite("Self-update download folder")
struct SelfUpdateDownloadFolderTests {
    private func scratchBase() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("wega-download-folder-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        return base
    }

    private func makeFile(named name: String, in directory: URL) throws -> URL {
        let file = directory.appendingPathComponent(name)
        try Data("payload".utf8).write(to: file)
        return file
    }

    private func downloadFolders(in base: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasPrefix(SelfUpdateDownloadFolder.prefix) }
    }

    @Test func placesEachDownloadInItsOwnPrivateFolder() throws {
        let base = try scratchBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let first = try SelfUpdateDownloadFolder.place(
            makeFile(named: "one.tmp", in: base), named: "Wega.pkg", under: base
        )
        let second = try SelfUpdateDownloadFolder.place(
            makeFile(named: "two.tmp", in: base), named: "Wega.pkg", under: base
        )
        let folder = first.deletingLastPathComponent()
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o700)
        #expect((attributes[.ownerAccountID] as? Int) == Int(getuid()))
        #expect(folder.deletingLastPathComponent().standardizedFileURL == base.standardizedFileURL)
        #expect(folder.lastPathComponent.hasPrefix("wega-selfupdate-"))
        #expect(first.lastPathComponent == "Wega.pkg")
        #expect(FileManager.default.fileExists(atPath: first.path))
        #expect(folder != second.deletingLastPathComponent())
    }

    @Test func aFailedMoveLeavesNoFolderBehind() throws {
        let base = try scratchBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let missing = base.appendingPathComponent("absent.tmp")
        #expect(throws: (any Error).self) {
            try SelfUpdateDownloadFolder.place(missing, named: "Wega.pkg", under: base)
        }
        let present = try makeFile(named: "present.tmp", in: base)
        for name in ["", ".", ".."] {
            #expect(throws: (any Error).self) {
                try SelfUpdateDownloadFolder.place(present, named: name, under: base)
            }
        }
        #expect(try downloadFolders(in: base).isEmpty)
        #expect(FileManager.default.fileExists(atPath: present.path))
    }

    @Test func discardRemovesTheWholeDownloadFolder() throws {
        let base = try scratchBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let placed = try SelfUpdateDownloadFolder.place(
            makeFile(named: "one.tmp", in: base), named: "Wega.pkg", under: base
        )
        SelfUpdateDownloadFolder.discard(placed, under: base, removingBareFile: false)
        #expect(try downloadFolders(in: base).isEmpty)
    }

    @Test(arguments: [true, false])
    func discardOutsideADownloadFolderRemovesOnlyTheFile(removingBareFile: Bool) throws {
        let base = try scratchBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let bare = try makeFile(named: "Wega.pkg", in: base)
        let sibling = try makeFile(named: "sibling.txt", in: base)
        SelfUpdateDownloadFolder.discard(bare, under: base, removingBareFile: removingBareFile)
        #expect(FileManager.default.fileExists(atPath: bare.path) == !removingBareFile)
        #expect(FileManager.default.fileExists(atPath: sibling.path))
        #expect(FileManager.default.fileExists(atPath: base.path))
    }

    @Test func discardKeepsAPrefixedFolderThatIsNotDirectlyUnderTheBase() throws {
        let base = try scratchBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let elsewhere = base.appendingPathComponent("nested", isDirectory: true)
        let lookalike = elsewhere.appendingPathComponent("\(SelfUpdateDownloadFolder.prefix)lookalike", isDirectory: true)
        try FileManager.default.createDirectory(at: lookalike, withIntermediateDirectories: true)
        let package = try makeFile(named: "Wega.pkg", in: lookalike)
        SelfUpdateDownloadFolder.discard(package, under: base, removingBareFile: false)
        #expect(FileManager.default.fileExists(atPath: package.path))
    }
}
