import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("Microsoft Edge published macOS packages")
struct MicrosoftEdgeUpdateCheckerTests {
    @Test(arguments: [
        ("com.microsoft.edgemac", "145.0.10.2", "Microsoft Edge"),
        ("com.microsoft.edgemac.Beta", "146.0.20.2", "Microsoft Edge Beta"),
        ("com.microsoft.edgemac.Dev", "147.0.30.2", "Microsoft Edge Dev")
    ])
    func reportsOnlyPublishedPackagesForInstalledChannel(bundleID: String, version: String, label: String) async throws {
        let installed = app(bundleID, "144.0.0.1")
        let checker = MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(ok: Self.feed))
        let plan = try #require(checker.plan(for: installed))
        #expect(plan.request.url.absoluteString == "https://edgeupdates.microsoft.com/api/products?view=enterprise")
        let result = await checker.check(app: installed)
        guard case .outdated(let update) = result else {
            Issue.record("Expected the published \(label) package, received \(result)")
            return
        }
        #expect(update.availableVersion == version)
        #expect(update.source.badgeLabel == label)
        #expect(update.source.supportsVendorCompletion)
        #expect(update.source.provenance == .vendorDirect)
        #expect(update.source.updateActionKind == .openURL(URL(string: "https://www.microsoft.com/edge/business/download"), style: .vendorDownload))
        #expect(CatalogReporting.hasKnownUpdateSource(installed, catalog: AppCatalog.shared))
        var updated = installed
        updated.version = version
        #expect(update.completionRequirement?.isReached(in: installed) == false)
        #expect(update.completionRequirement?.isReached(in: updated) == true)
        let encoded = try JSONEncoder().encode(update.source)
        #expect(try JSONDecoder().decode(ManualOutdatedApp.UpdateSource.self, from: encoded) == update.source)
    }

    @Test(arguments: ["145.0.10.2", "145.0.10.10", "150.0.0.0"])
    func equalOrAheadInstalledVersionDoesNotOfferDowngrade(version: String) async {
        #expect(await MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(ok: Self.feed))
            .check(app: app("com.microsoft.edgemac", version)) == .upToDate)
    }

    @Test(arguments: ["", "145.0.1", "145.0.1.beta", "145.0.-1.2", "145.0.9223372036854775808.2"])
    func invalidInstalledVersionRemainsUnconfirmed(version: String) async {
        #expect(await MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(ok: Self.feed))
            .check(app: app("com.microsoft.edgemac", version)) == .failed)
    }

    @Test(arguments: ["[]", "{}", "not JSON", #"[{"Product":"Stable","Releases":[]}]"#,
                      #"[{"Product":"Stable","Releases":[{"Platform":"MacOS","Architecture":"universal","ProductVersion":"999.0.0.0","Artifacts":[]}]}]"#,
                      #"[{"Product":"Stable","Releases":[{"Platform":"MacOS","Architecture":"universal","ProductVersion":"999.0.0.0","Artifacts":[{"ArtifactName":"pkg","Location":"http://example.test/edge.pkg"}]}]}]"#])
    func noValidPackageIsUnconfirmed(body: String) async {
        #expect(await MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(ok: body))
            .check(app: app("com.microsoft.edgemac", "144.0.0.1")) == .failed)
    }

    @Test(arguments: ["com.microsoft.edgemac.Canary", "com.microsoft.edgemac.helper", "com.example.Edge"])
    func unsupportedBundleNeverPlansNetworkRequest(bundleID: String) {
        #expect(MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(ok: Self.feed)).plan(for: app(bundleID, "144.0.0.1")) == nil)
    }

    @Test(arguments: [
        ("com.microsoft.edgemac", "microsoft-edge"),
        ("com.microsoft.edgemac.Beta", "microsoft-edge@beta"),
        ("com.microsoft.edgemac.Dev", "microsoft-edge@dev")
    ])
    func matchingCaskChannelDoesNotAllowAnotherChannel(bundleID: String, matchingToken: String) {
        let installed = app(bundleID, "144.0.0.1")
        for token in ["microsoft-edge", "microsoft-edge@beta", "microsoft-edge@dev"] {
            #expect(CaskChannelPolicy.permits(token, for: installed) == (matchingToken == token))
        }
    }

    @Test func transportAndServerFailuresRemainUnavailable() async {
        let installed = app("com.microsoft.edgemac", "144.0.0.1")
        #expect(await MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(status: 503)).check(app: installed) == .unavailable)
        #expect(await MicrosoftEdgeUpdateChecker(client: FakeHTTP.client(error: URLError(.notConnectedToInternet)))
            .check(app: installed) == .unavailable)
    }

    @Test func manualScanUsesTheEdgeChannelAndRecordsItsEvidence() async throws {
        let fixture = try CleanupTempHome()
        let path = try fixture.directory("Microsoft Edge Beta.app/Contents")
        let plist = ["CFBundleName": "Microsoft Edge Beta", "CFBundleIdentifier": "com.microsoft.edgemac.Beta",
                     "CFBundleShortVersionString": "144.0.0.1"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: path.appendingPathComponent("Info.plist"))
        let (defaults, teardown) = TestDefaults.isolated("MicrosoftEdgeScanTests")
        defer { teardown() }
        let cache = fixture.url("casks.json")
        try CaskDatabaseCache(fileURL: cache).save([])
        let scanner = ManualUpdateScanner(
            brewService: BrewService(locator: BinaryLocator(brewCandidates: [])),
            scanDirectories: [fixture.home, fixture.home], caskCacheURL: cache, maxConcurrentChecks: 1,
            dependencies: .init(
                selfUpdateChecker: WegaSelfUpdateChecker(client: FakeHTTP.client(ok: #"{"tag_name":"0.0.0","draft":false,"prerelease":false}"#)),
                rollbackLedger: CaskRollbackLedger(defaults: defaults), javaRuntimeDirectories: [],
                adobeUninstallDirectory: fixture.url("no-adobe"),
                sparkleChecker: SparkleUpdateChecker(client: FakeHTTP.client(status: 503), feedOverrides: [:]),
                vendorClient: FakeHTTP.client(ok: Self.feed)
            )
        )
        let report = await scanner.scanReport()
        let identity = InstallationIdentity(path: path.deletingLastPathComponent())
        let row = try #require(report.apps.first { InstallationIdentity(path: $0.path) == identity })
        #expect(row.availableVersion == "146.0.20.2")
        #expect(row.source.badgeLabel == "Microsoft Edge Beta")
        #expect(report.installations.contains { InstallationIdentity(path: $0.path) == identity && $0.sources.contains {
            $0.source == "Microsoft Edge Beta" && $0.outcome == .outdated
        } })
    }

    @Test(arguments: ["http://edgeupdates.microsoft.com/api/products", "https://example.test/api/products",
                      "https://user@edgeupdates.microsoft.com/api/products", "https://edgeupdates.microsoft.com:8080/api/products"])
    func feedOverlayCannotLeaveItsTrustedHTTPSOrigin(override: String) throws {
        let base = try AppEndpoints.loadBundled()
        let overlay = try JSONDecoder().decode(AppEndpointsOverlay.self, from: JSONEncoder().encode(["edgeProducts": override]))
        #expect(base.overlaying(overlay).edgeProductsURL == base.edgeProductsURL)
    }

    @Test func validHTTPSFeedOverlayCanFollowTheVendorOnItsOwnHost() throws {
        let base = try AppEndpoints.loadBundled()
        let override = "https://edgeupdates.microsoft.com/api/v2/products"
        let overlay = try JSONDecoder().decode(AppEndpointsOverlay.self, from: JSONEncoder().encode(["edgeProducts": override]))
        #expect(base.overlaying(overlay).edgeProductsURL.absoluteString == override)
    }

    @Test(arguments: [("999.0", false), ("145.0.10.2", true), ("150.0.0.0", true)])
    func scanCompletionRequiresACompleteEdgeVersion(version: String, expected: Bool) {
        let installed = app("com.microsoft.edgemac", version)
        let row = ManualOutdatedApp(name: installed.name, path: installed.path, installedVersion: "144.0.0.1",
                                    availableVersion: "145.0.10.2", source: .edge(channel: .stable),
                                    bundleIdentifier: installed.bundleIdentifier,
                                    completionRequirement: .init(version: "145.0.10.2", scheme: .numericBuild))
        let check = InstallationCheck(app: installed, sources: [.init(source: "Microsoft Edge", outcome: .failed)],
                                      checkedAt: Date(timeIntervalSince1970: 100))
        let confirmed = VendorHandoffScanEvidence.confirmedCurrent([row], installationChecks: [check], stillOutdated: [])
        #expect(confirmed.isEmpty == !expected)
    }

    private func app(_ bundleID: String, _ version: String) -> ApplicationInfo {
        ApplicationInfo(path: URL(filePath: "/Applications/Edge-fixture.app"), name: "Edge fixture",
                        bundleIdentifier: bundleID, version: version, installDate: nil, updateDate: nil, isManagedByBrew: false)
    }

    private static let feed = """
    [
      {"Product":"Stable","Releases":[
        {"Platform":"MacOS","Architecture":"universal","ProductVersion":"145.0.10.2","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]},
        {"Platform":"Windows","Architecture":"universal","ProductVersion":"999.0.0.0","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]},
        {"Platform":"MacOS","Architecture":"x64","ProductVersion":"999.0.0.0","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]},
        {"Platform":"MacOS","Architecture":"universal","ProductVersion":"145.0.9.9","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]},
        {"Platform":"MacOS","Architecture":"universal","ProductVersion":"145.0.10.2","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]},
        {"Platform":"MacOS","Architecture":"universal","ProductVersion":"999.0.0.0","Artifacts":[{"ArtifactName":"zip","Location":"https://example.test/edge.zip"}]}
      ]},
      {"Product":"Beta","Releases":[{"Platform":"MacOS","Architecture":"universal","ProductVersion":"146.0.20.2","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]}]},
      {"Product":"Dev","Releases":[{"Platform":"MacOS","Architecture":"universal","ProductVersion":"147.0.30.2","Artifacts":[{"ArtifactName":"pkg","Location":"https://example.test/edge.pkg"}]}]}
    ]
    """
}
