import Foundation
import Testing

/// The root helper's self-update staging, pinned on the daemon's source.
///
/// `WegaPrivilegedHelper` runs only as root and no test target compiles it. W-01: copying the
/// client's package by path (`FileManager.copyItem`) stages a symlink as a symlink, so the
/// identity checks read the link while `pkgutil` and `installer` follow it to a target the user
/// can swap. The copy must go through the descriptor primitive in `WegaHelperKit`, gated on the
/// caller's UID taken from the XPC connection.
@Suite("Helper package staging: daemon wiring")
struct HelperPackageStagingSourceTests {

    @Test func stagingNeverCopiesTheClientPackageByPath() throws {
        let body = try functionBody(named: "func stageForInstallation(")
        #expect(!body.contains("copyItem("), "the client's package must not be copied by path")
        #expect(body.contains("PackageStaging.copyPackage("), "staging must copy through the descriptor primitive")
    }

    @Test func stagingIsGatedOnTheCallerFromTheConnection() throws {
        let install = try functionBody(named: "private func installVerifiedPackage(")
        #expect(
            install.contains("stageForInstallation(clientPath: path, callerUID: callerUID)"),
            "the source package must be owned by the connection's caller")
    }

    /// The baseline for the post-verification comparison is the copy's descriptor identity; a
    /// second path read would add a step the copy already covers. The path read that remains
    /// must agree with the Kit's `UInt32` bit-pattern device number, or the two never match.
    @Test func theBaselineIdentityComesFromTheCopy() throws {
        let install = try functionBody(named: "private func installVerifiedPackage(")
        #expect(!install.contains("guard let beforeVerification = Self.identity(of: staged)"),
                "the baseline must be the identity the copy returned")
        let identity = try functionBody(named: "private static func identity(of url: URL)")
        #expect(identity.contains("UInt32(bitPattern:"), "the path read must use the Kit's device-number form")
    }

    /// The launchd daemon has no controlling terminal: opening a tty the caller names without
    /// `O_NOCTTY` could make it the root helper's terminal and hand the caller its signals.
    @Test func theRootOpensNeverAcquireAControllingTerminal() throws {
        let open = try functionBody(
            named: "private static func openSource(",
            in: "Sources/WegaHelperKit/PackageStagingFileSystem.swift")
        #expect(open.contains("openat(directory, name, O_RDONLY | O_NOCTTY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)"),
                "the caller's file must be opened with O_NOCTTY")
        #expect(open.contains("open(parent, O_RDONLY | O_NOCTTY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)"),
                "the parent directory must be opened with O_NOCTTY")
    }

    // MARK: - Source access

    private func source(_ relativePath: String, file: String = #filePath) throws -> String {
        let root = URL(fileURLWithPath: file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func functionBody(
        named signature: String, in relativePath: String = "Sources/WegaPrivilegedHelper/HelperDelegate.swift"
    ) throws -> String {
        let helper = try source(relativePath)
        let start = try #require(helper.range(of: signature), "\(relativePath) must declare \(signature)")
        let opening = try #require(helper[start.upperBound...].firstIndex(of: "{"))
        var depth = 0
        var index = opening
        while index < helper.endIndex {
            if helper[index] == "{" { depth += 1 }
            if helper[index] == "}" {
                depth -= 1
                if depth == 0 { return String(helper[opening...index]) }
            }
            index = helper.index(after: index)
        }
        Issue.record("the body of \(signature) is not closed")
        return ""
    }
}
