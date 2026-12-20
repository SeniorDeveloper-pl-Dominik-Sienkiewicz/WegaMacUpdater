import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Brave stable public release")
struct BraveUpdateCheckerTests {
    @Test func architectureSelectsThePublicDesktopEndpoint() {
        let arm = checker(latest: "1.101.67", architecture: .arm64)
        let intel = checker(latest: "1.101.67", architecture: .intel64)
        #expect(arm.plan(for: app("159.1.101.66"))?.request.url.absoluteString ==
                "https://versions.brave.com/latest/release-macos-arm64.version")
        #expect(intel.plan(for: app("159.1.101.66"))?.request.url.absoluteString ==
                "https://versions.brave.com/latest/release-macos-x64.version")
        #expect(checker(latest: "1.101.67", architecture: nil).plan(for: app("159.1.101.66")) == nil)
    }

    @Test func chromiumPrefixIsNotComparedAsBraveVersion() async {
        let checker = checker(latest: "1.101.67\n", architecture: .arm64)
        let installed = app("159.1.101.66")
        guard case .outdated(let update) = await checker.check(app: installed) else {
            Issue.record("Expected Brave update"); return
        }
        #expect(update.installedVersion == "1.101.66")
        #expect(update.availableVersion == "1.101.67")
        #expect(update.source == .brave)
        #expect(update.completionRequirement?.isReached(in: installed) == false)
        #expect(update.completionRequirement?.isReached(in: app("159.1.101.67")) == true)
        #expect(await self.checker(latest: "1.101.67", architecture: .arm64).check(app: app("159.1.101.67")) == .upToDate)
        #expect(await self.checker(latest: "1.101.67", architecture: .arm64).check(app: app("160.1.102.1")) == .upToDate)
    }

    @Test func unsupportedChannelsAndMalformedVersionsAreRejected() async {
        let stable = checker(latest: "1.101.67", architecture: .arm64)
        var beta = app("159.1.101.66")
        beta.bundleIdentifier = "com.brave.Browser.beta"
        #expect(await stable.check(app: beta) == .notApplicable)
        for malformed in ["1.101", "159.1.101", "159..101.66", "159.1.101.66-beta"] {
            // Exactly three numeric components are a supported plain Brave version; a Chromium
            // prefix masquerading as the major is rejected by the known Brave major shape.
            #expect(await stable.check(app: app(malformed)) == .notApplicable)
        }
        for invalid in ["", "1.101.67\n1.101.68", "159.1.101.67", "1.101.beta"] {
            #expect(await checker(latest: invalid, architecture: .arm64).check(app: app("159.1.101.66")) == .failed)
        }
    }

    private func checker(latest: String, architecture: MacVendorArchitecture?) -> BraveUpdateChecker {
        BraveUpdateChecker(client: FakeHTTP.client(ok: latest), architecture: { _ in architecture })
    }

    private func app(_ version: String) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/Brave Browser.app"), name: "Brave Browser",
                        bundleIdentifier: "com.brave.Browser", version: version, buildVersion: "201.67",
                        installDate: nil, updateDate: nil, isManagedByBrew: false)
    }
}
