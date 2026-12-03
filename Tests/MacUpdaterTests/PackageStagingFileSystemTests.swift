import Darwin
import Foundation
import Testing
@testable import WegaHelperKit

/// The copy the root helper makes of a package before it verifies and installs it: opened without
/// following links, gated on the opened descriptor, written exclusively into the slot and bounded.
///
/// In production the slot is a root-owned `0700` folder and the owner is the caller's uid. Here the
/// slot is a scratch folder the test owns and the owner is the test's own uid, so every refusal and
/// the copy itself are exercised on a real filesystem.
@Suite("Package staging: descriptor copy")
struct PackageStagingFileSystemTests {

    @Test func copiesARegularPackageByteForByteAndReportsTheCopysIdentity() throws {
        try withScratch { base in
            let contents = Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0) })
            let source = try makeFile(base + "/Downloads/Wega-1.0.pkg", contents: contents)
            let slot = try makeSlot(base)

            let staged = try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid())

            #expect(staged.url == slot.appendingPathComponent("Wega-1.0.pkg"))
            #expect(try Data(contentsOf: staged.url) == contents)
            let status = try linkStatus(staged.url.path)
            #expect(status.st_mode & S_IFMT == S_IFREG)
            #expect(status.st_mode & 0o7777 == 0o600)
            #expect(staged.identity == PackageStaging.ArtifactIdentity(
                device: UInt64(UInt32(bitPattern: status.st_dev)), inode: UInt64(status.st_ino)))
        }
    }

    /// `/var` is itself a link to `/private/var`, so a real download path runs through a link; the
    /// parent is resolved before it is opened, and only the package name must not be a link.
    @Test func copiesAPackageWhoseParentPathRunsThroughASymlink() throws {
        try withScratch { base in
            _ = try makeFile(base + "/Real/Wega.pkg", contents: Data("linked parent".utf8))
            try FileManager.default.createSymbolicLink(atPath: base + "/Linked", withDestinationPath: base + "/Real")
            let staged = try PackageStaging.copyPackage(
                fromPath: base + "/Linked/Wega.pkg", intoSlot: try makeSlot(base), requiredOwnerUID: getuid())
            #expect(try Data(contentsOf: staged.url) == Data("linked parent".utf8))
        }
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("wega-raw-\(UUID().uuidString).pkg")
        try Data("raw temporary".utf8).write(to: raw)
        defer { try? FileManager.default.removeItem(at: raw) }
        try withScratch { base in
            let staged = try PackageStaging.copyPackage(fromPath: raw.path, intoSlot: try makeSlot(base), requiredOwnerUID: getuid())
            #expect(try Data(contentsOf: staged.url) == Data("raw temporary".utf8))
        }
    }

    @Test func refusesASymlinkedPackageAndLeavesTheSlotEmpty() throws {
        try withScratch { base in
            let real = try makeFile(base + "/Downloads/Real.pkg", contents: Data("real".utf8))
            try FileManager.default.createSymbolicLink(atPath: base + "/Downloads/Link.pkg", withDestinationPath: real)
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.symbolicLink) {
                try PackageStaging.copyPackage(fromPath: base + "/Downloads/Link.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func refusesAHardLinkedPackage() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: Data("linked".utf8))
            try #require(link(source, base + "/Downloads/Other.pkg") == 0)
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.hardLinked) {
                try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    /// Without `O_NONBLOCK` the open of a FIFO would wait for a writer forever; the test returning
    /// at all is the assertion that it does not.
    @Test func refusesAFifoWithoutBlocking() throws {
        try withScratch { base in
            try makeDirectory(base + "/Downloads")
            try #require(mkfifo(base + "/Downloads/Wega.pkg", 0o600) == 0)
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.notRegularFile) {
                try PackageStaging.copyPackage(fromPath: base + "/Downloads/Wega.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func refusesAPackageOwnedBySomeoneElse() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: Data("mine".utf8))
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.notOwnedByCaller) {
                try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid() &+ 1)
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    /// The `fstat` size gate refuses a file already over the cap; the read loop refuses a source
    /// that delivers more than the cap anyway (one that grew after `fstat`), fed here by a pipe.
    @Test func refusesAnOversizedPackageAndLeavesNoPartialCopy() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: Data(repeating: 7, count: 17))
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.tooLarge) {
                try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid(), maximumSize: 16)
            }
            #expect(try entries(of: slot).isEmpty)

            var ends: [Int32] = [0, 0]
            try #require(pipe(&ends) == 0)
            defer { close(ends[0]) }
            let bytes = [UInt8](repeating: 9, count: 64)
            #expect(write(ends[1], bytes, bytes.count) == bytes.count)
            close(ends[1])
            let sink = open(base + "/sink", O_WRONLY | O_CREAT | O_EXCL, 0o600)
            try #require(sink >= 0)
            defer { close(sink) }
            #expect(throws: PackageStaging.Rejection.tooLarge) {
                try PackageStaging.copyBytes(from: ends[0], to: sink, limit: 16)
            }
        }
    }

    @Test func neverOverwritesAnExistingStagedName() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: Data("new bytes".utf8))
            let slot = try makeSlot(base)
            let existing = slot.appendingPathComponent("Wega.pkg")
            try Data("existing".utf8).write(to: existing)
            #expect(throws: POSIXError(.EEXIST)) {
                try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try Data(contentsOf: existing) == Data("existing".utf8))
        }
    }

    // MARK: - Gaps found in review

    @Test func refusesARelativePathBeforeOpeningAnything() throws {
        try withScratch { base in
            _ = try makeFile(base + "/Downloads/Wega.pkg", contents: Data("x".utf8))
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.invalidPackageName) {
                try PackageStaging.copyPackage(fromPath: "Downloads/Wega.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func refusesAnExistingFileThatIsNotNamedAsAPackage() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.txt", contents: Data("x".utf8))
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.invalidPackageName) {
                try PackageStaging.copyPackage(fromPath: source, intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func aMissingPackageOrParentIsASystemFailureAndLeavesTheSlotEmpty() throws {
        try withScratch { base in
            try makeDirectory(base + "/Downloads")
            let slot = try makeSlot(base)
            #expect(throws: POSIXError(.ENOENT)) {
                try PackageStaging.copyPackage(fromPath: base + "/Downloads/Gone.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(throws: POSIXError(.ENOENT)) {
                try PackageStaging.copyPackage(fromPath: base + "/Absent/Wega.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func aSlotThatIsASymlinkIsNeverWrittenThrough() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: Data("x".utf8))
            let target = try makeSlot(base)
            let linkedSlot = base + "/LinkedSlot"
            try FileManager.default.createSymbolicLink(atPath: linkedSlot, withDestinationPath: target.path)
            #expect(throws: POSIXError(.ELOOP)) {
                try PackageStaging.copyPackage(
                    fromPath: source, intoSlot: URL(fileURLWithPath: linkedSlot, isDirectory: true), requiredOwnerUID: getuid())
            }
            #expect(try entries(of: target).isEmpty)
        }
    }

    @Test func stagesAnUppercasePkgNameEndToEnd() throws {
        try withScratch { base in
            let source = try makeFile(base + "/Downloads/WEGA.PKG", contents: Data("upper".utf8))
            let staged = try PackageStaging.copyPackage(fromPath: source, intoSlot: try makeSlot(base), requiredOwnerUID: getuid())
            #expect(staged.url.lastPathComponent == "WEGA.PKG")
            #expect(try Data(contentsOf: staged.url) == Data("upper".utf8))
        }
    }

    @Test func refusesADirectoryNamedLikeAPackage() throws {
        try withScratch { base in
            try makeDirectory(base + "/Downloads/Wega.pkg")
            let slot = try makeSlot(base)
            #expect(throws: PackageStaging.Rejection.notRegularFile) {
                try PackageStaging.copyPackage(fromPath: base + "/Downloads/Wega.pkg", intoSlot: slot, requiredOwnerUID: getuid())
            }
            #expect(try entries(of: slot).isEmpty)
        }
    }

    @Test func aPackageExactlyAtTheCapIsStagedIntact() throws {
        try withScratch { base in
            let contents = Data(repeating: 3, count: 16)
            let source = try makeFile(base + "/Downloads/Wega.pkg", contents: contents)
            let staged = try PackageStaging.copyPackage(
                fromPath: source, intoSlot: try makeSlot(base), requiredOwnerUID: getuid(), maximumSize: 16)
            #expect(try Data(contentsOf: staged.url) == contents)
        }
    }

    // MARK: - Scratch

    private func withScratch(_ body: (String) throws -> Void) throws {
        let temporary = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(temporary) }
        let base = String(cString: temporary) + "/wega-package-staging-\(UUID().uuidString)"
        try makeDirectory(base)
        defer { try? FileManager.default.removeItem(atPath: base) }
        try body(base)
    }

    private func makeDirectory(_ path: String) throws {
        try FileManager.default.createDirectory(
            atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func makeSlot(_ base: String) throws -> URL {
        let slot = base + "/Slot-\(UUID().uuidString)"
        try makeDirectory(slot)
        return URL(fileURLWithPath: slot, isDirectory: true)
    }

    private func makeFile(_ path: String, contents: Data) throws -> String {
        try makeDirectory((path as NSString).deletingLastPathComponent)
        try contents.write(to: URL(fileURLWithPath: path))
        return path
    }

    private func entries(of slot: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: slot.path)
    }

    private func linkStatus(_ path: String) throws -> stat {
        var status = stat()
        try #require(lstat(path, &status) == 0)
        return status
    }
}
