import Foundation

/// The packages in a tool's own environment, by the records their installer left there.
struct UVToolPackages {
    struct Package {
        let name: UVToolName
        let version: UVToolVersion?
        let hasOtherSource: Bool
        /// The name and the version as recorded, separated by a tab.
        let label: String
        fileprivate let needs: [UVToolName]
        fileprivate let conditionalNeeds: [UVToolName]
    }

    private static let recordEnding = ".dist-info"

    let all: [Package]

    /// Throws when a package is there only in part. An upgrade that was cut short can leave a package
    /// without some of its files, two records of one package, or a package without one it needs.
    init(in place: ClaudeProfileFiles.Folder, of tool: ClaudeProfileFiles.Folder, _ files: ClaudeProfileFiles) throws {
        all = try Self.records(in: place, files).map { record in
            try Self.package(record, in: place, of: tool, files)
        }
        let names = Set(all.map(\.name.text))
        guard names.count == all.count, all.flatMap(\.needs).allSatisfy({ names.contains($0.text) }) else {
            throw AIToolsChangeBlock.unreadable
        }
    }

    /// The packages that are needed only on some Macs or Pythons and are not there. The condition is not
    /// worked out, so one of these is missing only if it was there before.
    var absentConditionalNeeds: Set<String> {
        Set(all.flatMap(\.conditionalNeeds).map(\.text)).subtracting(all.map(\.name.text))
    }

    /// The names of the records, each with the package's name and version.
    static func records(in place: ClaudeProfileFiles.Folder, _ files: ClaudeProfileFiles) throws -> [String] {
        try files.names(in: place).filter { $0.hasSuffix(recordEnding) }.sorted()
    }

    private static func package(
        _ record: String, in place: ClaudeProfileFiles.Folder, of tool: ClaudeProfileFiles.Folder,
        _ files: ClaudeProfileFiles
    ) throws -> Package {
        let metadata = String(decoding: try files.read(record + "/METADATA", in: place), as: UTF8.self)
        let headers = metadata.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix { !$0.isEmpty }
        func values(_ key: String) -> [String] {
            headers.filter { $0.hasPrefix(key + ":") }.map { $0.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        let recorded = record.dropLast(recordEnding.count).split(separator: "-", maxSplits: 1)
        guard recorded.count == 2, let name = UVToolName(normalising: values("Name").first ?? ""),
              UVToolName(normalising: recorded[0]) == name, let version = values("Version").first,
              UVToolVersion(version) == UVToolVersion(recorded[1])
        else { throw AIToolsChangeBlock.unreadable }
        try requireFiles(of: files.read(record + "/RECORD", in: place), in: place, of: tool)
        let needs = values("Requires-Dist").map { $0.split(separator: ";", maxSplits: 1) }
        return Package(
            name: name, version: UVToolVersion(version),
            hasOtherSource: try files.names(in: files.folder(record, in: place)).contains("direct_url.json"),
            label: name.text + "\t" + version,
            needs: needs.filter { $0.count == 1 }.compactMap(name(ofNeed:)),
            // What belongs to an optional extra is not needed by the package itself.
            conditionalNeeds: needs.filter { $0.count == 2 && !$0[1].contains(/\bextra\b/) }.compactMap(name(ofNeed:))
        )
    }

    private static func name(ofNeed need: [Substring]) -> UVToolName? {
        need.first?.prefixMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]*/).flatMap { UVToolName(normalising: $0.output) }
    }

    private static func requireFiles(
        of record: Data, in place: ClaudeProfileFiles.Folder, of tool: ClaudeProfileFiles.Folder
    ) throws {
        let paths = String(decoding: record, as: UTF8.self).split(whereSeparator: \.isNewline).map(path(ofRow:))
        guard !paths.isEmpty else { throw AIToolsChangeBlock.unreadable }
        let disk = LiveCleanupFileSystem()
        // Python writes and removes its compiled files by itself.
        for path in paths where !path.hasSuffix(".pyc") {
            let file = URL(filePath: place.path + "/" + path, directoryHint: .notDirectory).standardized
            guard !CleanupPathText.isAbsolute(path), !CleanupPathText.containsNUL(path),
                  file.path.hasPrefix(tool.path + "/"), try disk.entry(at: file) != nil
            else { throw AIToolsChangeBlock.unreadable }
        }
    }

    /// The first field of a row; one with a comma or a quote in it stands in quotes.
    private static func path(ofRow row: Substring) -> String {
        guard row.hasPrefix("\"") else { return String(row.prefix { $0 != "," }) }
        guard let quoted = row.prefixMatch(of: /"((?:[^"]|"")*)"/)?.output.1 else { return "" }
        return quoted.replacingOccurrences(of: "\"\"", with: "\"")
    }
}
