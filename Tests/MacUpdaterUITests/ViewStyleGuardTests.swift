import Foundation
import Testing
import WegaTestSupport

/// Jedna Wega R7 — the content has no shadows, one card surface and one font source, wherever a
/// view lives under `Sources/`. A new view that reaches for `.shadow(`, the raw system card
/// colour or a hand-picked font fails here.
@Suite("View style guard")
struct ViewStyleGuardTests {
    /// A font call allowed to bypass `Font.wega`, keyed by file name and the literal that follows
    /// `.font(`. Each carries the reason it cannot take a semantic text style.
    struct FontException {
        let file: String
        let literal: String
        let reason: String
    }

    static let fontExceptions: [FontException] = [
        FontException(
            file: "SharedViews.swift", literal: ".system(size: size * 0.46",
            reason: "the AppIcon letter is a glyph inside a fixed size × size tile and scales with the icon"),
        FontException(
            file: "SharedViews.swift", literal: "glyphFont)",
            reason: "WegaCheckboxToggleStyle passes on the Font its caller built with Font.wega"),
        FontException(
            file: "ReleaseNoteView.swift", literal: "bodyFont)",
            reason: "ReleaseNoteView passes on the Font its caller built with Font.wega"),
        FontException(
            file: "BinaryStream.swift", literal: "font)",
            reason: "BinaryStream lane glyphs are decorative Canvas text sized per lane to fake depth"),
    ]

    @Test func noViewDrawsAShadow() throws {
        let offenders = try codeLines().filter { $0.text.contains(".shadow(") }.map(\.place)
        #expect(offenders.isEmpty, "content separates by surface and hairline, not by shadow: \(offenders)")
    }

    @Test func theCardSurfaceIsNamedOnlyInTheTheme() throws {
        let offenders = try codeLines()
            .filter { $0.file != "WegaTheme.swift" && $0.text.contains("controlBackgroundColor") }
            .map(\.place)
        #expect(offenders.isEmpty, "use Color.wegaCardSurface, the one card surface: \(offenders)")
    }

    @Test func everyFontComesFromTheWegaScaleOrAListedException() throws {
        var offenders: [String] = []
        for line in try codeLines() {
            for tail in line.text.components(separatedBy: ".font(").dropFirst() where !tail.hasPrefix(".wega(") {
                let listed = Self.fontExceptions.contains { $0.file == line.file && tail.hasPrefix($0.literal) }
                if !listed { offenders.append("\(line.place): .font(\(tail.prefix(30))") }
            }
        }
        #expect(offenders.isEmpty, "take the font from Font.wega, or list the exception with its reason: \(offenders)")
    }

    @Test func everyFontExceptionIsStillNeededAndSaysWhy() throws {
        let lines = try codeLines()
        for exception in Self.fontExceptions {
            #expect(!exception.reason.isEmpty, "\(exception.file) \(exception.literal) needs its reason")
            let used = lines.contains { line in
                line.file == exception.file
                    && line.text.components(separatedBy: ".font(").dropFirst().contains { $0.hasPrefix(exception.literal) }
            }
            #expect(used, "\(exception.file) no longer uses \(exception.literal); drop it from the list")
        }
    }

    private struct SourceLine {
        let file: String
        let number: Int
        let text: String
        var place: String { "\(file):\(number)" }
    }

    /// Every non-comment line under `Sources/MacUpdater`; a doc comment may talk about a shadow.
    private func codeLines() throws -> [SourceLine] {
        let root = PackageSourceLocator.packageRoot().appendingPathComponent("Sources/MacUpdater")
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        let files = walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        try #require(files.count > 100, "the guard must see the whole codebase")
        return try files.flatMap { file -> [SourceLine] in
            try String(contentsOf: file, encoding: .utf8)
                .components(separatedBy: "\n").enumerated()
                .filter { !$0.element.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .map { SourceLine(file: file.lastPathComponent, number: $0.offset + 1, text: $0.element) }
        }
    }
}
