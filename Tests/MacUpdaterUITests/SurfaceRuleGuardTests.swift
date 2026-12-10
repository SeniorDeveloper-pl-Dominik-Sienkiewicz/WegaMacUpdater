import Foundation
import Testing
import WegaTestSupport

/// Jedna Wega R1 — three layers: glass belongs to navigation (the sidebar, the toolbar and
/// Wega's card), content sits on full `WegaCard`s, and the ink outline with its ledge marks only
/// what can be clicked or is selected. A content view that reaches for glass or a material again
/// fails here, wherever it lives under `Sources/`.
@Suite("Surface rule guard")
struct SurfaceRuleGuardTests {
    /// The navigation files allowed to draw glass or a material, each with its reason. The
    /// sidebar and toolbar take theirs from `NavigationSplitView` and draw none themselves.
    static let navigationAllowList: [String: String] = [
        "WegaCompanionCard.swift": "Wega's card is navigation chrome at the bottom of the sidebar",
    ]

    static let surfaceMarkers = [".glassEffect(", ".buttonStyle(.glass", "Material"]

    @Test func glassAndMaterialAppearOnlyInNavigationFiles() throws {
        var offenders: [String] = []
        for file in try swiftSources() where Self.navigationAllowList[file.lastPathComponent] == nil {
            let text = try String(contentsOf: file, encoding: .utf8)
            for marker in Self.surfaceMarkers where text.contains(marker) {
                offenders.append("\(file.lastPathComponent): \(marker)")
            }
        }
        #expect(offenders.isEmpty, "content draws on WegaCard, not glass: \(offenders)")
    }

    @Test func everyAllowedFileStillDrawsGlassAndSaysWhy() throws {
        let files = Dictionary(try swiftSources().map { ($0.lastPathComponent, $0) }) { first, _ in first }
        for (name, reason) in Self.navigationAllowList {
            #expect(!reason.isEmpty, "\(name) needs its reason")
            let file = try #require(files[name], "\(name) is gone; drop it from the list")
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(Self.surfaceMarkers.contains { text.contains($0) }, "\(name) no longer needs its place on the list")
        }
    }

    private func swiftSources() throws -> [URL] {
        let root = PackageSourceLocator.packageRoot().appendingPathComponent("Sources")
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        let files = walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        try #require(files.count > 100, "the guard must see the whole codebase")
        return files
    }
}
