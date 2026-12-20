import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("VLC architecture-specific appcast")
struct VLCFeedTests {
    @Test func architectureSelectsVendorFeedAndUnknownArchitectureCannotBeChecked() {
        let arm = SparkleUpdateChecker(vlcArchitecture: { _ in .arm64 })
        let intel = SparkleUpdateChecker(vlcArchitecture: { _ in .intel64 })
        let unknown = SparkleUpdateChecker(vlcArchitecture: { _ in nil })
        #expect(arm.plan(for: app)?.request.url.absoluteString == "https://update.videolan.org/vlc/sparkle/vlc-arm64.xml")
        #expect(intel.plan(for: app)?.request.url.absoluteString == "https://update.videolan.org/vlc/sparkle/vlc-intel64.xml")
        #expect(unknown.plan(for: app) == nil)
    }

    @Test func feedVersionIsComparedAgainstShortVersionAndNeverDowngrades() async {
        let xml = """
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
        <item><enclosure sparkle:version="3.0.24"/></item>
        <item><enclosure sparkle:version="3.0.20"/></item>
        <item><enclosure sparkle:version="1.1.10.1"/></item>
        </channel></rss>
        """
        let checker = SparkleUpdateChecker(client: FakeHTTP.client(ok: xml), vlcArchitecture: { _ in .intel64 })
        var installed = app
        installed.buildVersion = "99999"
        guard case .outdated(let update) = await checker.check(app: installed) else {
            Issue.record("Expected update to VLC 3.0.24"); return
        }
        #expect(update.availableVersion == "3.0.24")
        #expect(update.completionRequirement?.field == .shortVersion)
        #expect(update.completionRequirement?.isReached(in: installed) == false)
        installed.version = "3.0.24"
        #expect(update.completionRequirement?.isReached(in: installed) == true)
        #expect(await SparkleUpdateChecker(client: FakeHTTP.client(ok: xml), vlcArchitecture: { _ in .intel64 })
            .check(app: installed) == .upToDate)
        installed.version = "3.0.25"
        #expect(await SparkleUpdateChecker(client: FakeHTTP.client(ok: xml), vlcArchitecture: { _ in .intel64 })
            .check(app: installed) == .upToDate)
    }

    @Test func malformedCandidateCannotMakeTheFeedLookCurrent() async {
        let xml = """
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
        <item><enclosure sparkle:version="3.0.20"/></item>
        <item><enclosure sparkle:version="unknown"/></item>
        </channel></rss>
        """
        let checker = SparkleUpdateChecker(client: FakeHTTP.client(ok: xml), vlcArchitecture: { _ in .arm64 })
        #expect(await checker.check(app: app) == .failed)
    }

    private var app: ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/VLC.app"), name: "VLC", bundleIdentifier: "org.videolan.vlc",
                        version: "3.0.20", buildVersion: "3.0.20", installDate: nil, updateDate: nil, isManagedByBrew: false)
    }
}
