import Foundation
import Testing
@testable import MacUpdaterCore
@testable import WegaHelperKit

@Suite("Homebrew installer release selection and package signature validation")
struct HomebrewInstallerReleaseTests {

    @Test("selectPackageAsset picks Homebrew-*.pkg from a stable GitHub release")
    func selectsValidPkgAssetFromStableRelease() throws {
        let release = GitHubRelease(
            tagName: "4.6.0",
            draft: false,
            prerelease: false,
            body: nil,
            htmlURL: "https://github.com/Homebrew/brew/releases/tag/4.6.0",
            assets: [
                GitHubRelease.Asset(
                    name: "Homebrew-4.6.0.pkg.sha256",
                    browserDownloadURL: "https://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg.sha256"
                ),
                GitHubRelease.Asset(
                    name: "Homebrew-4.6.0.pkg",
                    browserDownloadURL: "https://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg"
                ),
            ],
            publishedAt: nil
        )

        let selected = try #require(HomebrewInstallerRelease.selectPackageAsset(from: release))
        #expect(selected.version == "4.6.0")
        #expect(selected.name == "Homebrew-4.6.0.pkg")
        #expect(selected.downloadURL.absoluteString == "https://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg")
        #expect(selected.releaseURL.absoluteString == "https://github.com/Homebrew/brew/releases/tag/4.6.0")
    }

    @Test("selectPackageAsset rejects draft and prerelease releases")
    func rejectsDraftAndPrerelease() {
        let asset = GitHubRelease.Asset(
            name: "Homebrew-4.6.0-rc1.pkg",
            browserDownloadURL: "https://github.com/Homebrew/brew/releases/download/4.6.0-rc1/Homebrew-4.6.0-rc1.pkg"
        )
        let draft = GitHubRelease(
            tagName: "4.6.0",
            draft: true,
            prerelease: false,
            body: nil,
            htmlURL: "https://github.com/Homebrew/brew/releases/tag/4.6.0",
            assets: [asset],
            publishedAt: nil
        )
        let prerelease = GitHubRelease(
            tagName: "4.6.0-rc1",
            draft: false,
            prerelease: true,
            body: nil,
            htmlURL: "https://github.com/Homebrew/brew/releases/tag/4.6.0-rc1",
            assets: [asset],
            publishedAt: nil
        )

        #expect(HomebrewInstallerRelease.selectPackageAsset(from: draft) == nil)
        #expect(HomebrewInstallerRelease.selectPackageAsset(from: prerelease) == nil)
    }

    @Test("selectPackageAsset returns nil when no Homebrew-*.pkg asset is present")
    func returnsNilWhenNoPkgAsset() {
        let release = GitHubRelease(
            tagName: "4.6.0",
            draft: false,
            prerelease: false,
            body: nil,
            htmlURL: "https://github.com/Homebrew/brew/releases/tag/4.6.0",
            assets: [
                GitHubRelease.Asset(
                    name: "Source code (tar.gz)",
                    browserDownloadURL: "https://github.com/Homebrew/brew/archive/refs/tags/4.6.0.tar.gz"
                ),
            ],
            publishedAt: nil
        )

        #expect(HomebrewInstallerRelease.selectPackageAsset(from: release) == nil)
    }

    private struct UntrustedCase {
        let name: String
        let downloadURL: String
        let htmlURL: String
    }

    @Test("selectPackageAsset rejects untrusted schemes, hosts, and paths")
    func rejectsUntrustedURLs() {
        let html = "https://github.com/Homebrew/brew/releases/tag/4.6.0"
        let cases: [UntrustedCase] = [
            UntrustedCase(
                name: "Homebrew-4.6.0.pkg",
                downloadURL: "http://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg",
                htmlURL: html
            ),
            UntrustedCase(
                name: "Homebrew-4.6.0.pkg",
                downloadURL: "https://evil.test/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg",
                htmlURL: html
            ),
            UntrustedCase(
                name: "Homebrew-4.6.0.pkg",
                downloadURL: "https://github.com/Attacker/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg",
                htmlURL: html
            ),
            UntrustedCase(
                name: "Homebrew-4.6.0.pkg",
                downloadURL: "https://github.com/Homebrew/brew/releases/download/4.6.0/Homebrew-4.6.0.pkg",
                htmlURL: "https://evil.test/Homebrew/brew/releases/tag/4.6.0"
            ),
        ]

        for entry in cases {
            let release = GitHubRelease(
                tagName: "4.6.0",
                draft: false,
                prerelease: false,
                body: nil,
                htmlURL: entry.htmlURL,
                assets: [
                    GitHubRelease.Asset(name: entry.name, browserDownloadURL: entry.downloadURL),
                ],
                publishedAt: nil
            )
            #expect(HomebrewInstallerRelease.selectPackageAsset(from: release) == nil)
        }
    }

    @Test("verifyPackageSignature rejects non-pkg files, empty allowlists, and malformed team IDs")
    func verifyPackageSignatureRejectsInvalidInputs() {
        let dmgURL = URL(fileURLWithPath: "/tmp/Homebrew-4.6.0.dmg")
        #expect(throws: CodeSignatureVerifier.VerifyError.unsupportedArtifact("dmg")) {
            try CodeSignatureVerifier.verifyPackageSignature(at: dmgURL, allowedTeamIDs: ["927JGANW46"])
        }

        let pkgURL = URL(fileURLWithPath: "/tmp/Homebrew-4.6.0.pkg")
        #expect(throws: CodeSignatureVerifier.VerifyError.badRequirement) {
            try CodeSignatureVerifier.verifyPackageSignature(at: pkgURL, allowedTeamIDs: [])
        }
        #expect(throws: CodeSignatureVerifier.VerifyError.badRequirement) {
            try CodeSignatureVerifier.verifyPackageSignature(at: pkgURL, allowedTeamIDs: ["invalid"])
        }
    }
}
