import Foundation

/// The catalogs of `known_marketplaces.json`, ordered by name.
public struct ClaudeKnownCatalogs: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let name: String
        public let kind: AIToolsCatalogKind
        /// Host and path, fit to be shown and saved.
        public let source: String?
        /// Where the copy of the catalog lies. Used while reading and never saved.
        public let folderPath: String?
        public let copiedAt: Date?
        public let autoUpdate: Bool?
        public let refreshBlock: AIToolsRefreshBlock?
    }

    public let entries: [Entry]

    public var known: [AIToolsKnownCatalog] {
        entries.map { AIToolsKnownCatalog(name: $0.name, refreshBlock: $0.refreshBlock) }
    }

    private struct Record: Decodable {
        let source: ClaudeTolerant<Source>?
        let installLocation: ClaudeTolerant<String>?
        let lastUpdated: ClaudeTolerant<String>?
        let autoUpdate: ClaudeTolerant<Bool>?
    }

    private struct Source: Decodable {
        let source: ClaudeTolerant<String>?
        let repo: ClaudeTolerant<String>?
        let url: ClaudeTolerant<String>?
    }

    /// `nil` when the list itself is damaged. A damaged catalog stays listed under its name; one whose
    /// name is a path is left out, because no plugin can belong to it.
    public static func decode(_ data: Data) -> Self? {
        guard let records = try? JSONDecoder().decode([String: ClaudeTolerant<Record>].self, from: data) else {
            return nil
        }
        let named = records.filter { !AIToolsPathText.isPath($0.key) }.sorted { $0.key < $1.key }
        return Self(entries: named.map { entry(name: $0.key, record: $0.value.value) })
    }

    private static func entry(name: String, record: Record?) -> Entry {
        let source = record?.source?.value
        let kind: AIToolsCatalogKind
        let address: String?
        switch source?.source?.value {
        case "github":
            kind = .git
            address = source?.repo?.value.flatMap(gitHubAddress)
        case "git":
            kind = .git
            address = source?.url?.value.flatMap(displayedAddress)
        case "directory":
            kind = .folder
            address = nil
        default:
            kind = .other
            address = nil
        }
        let refreshBlock: AIToolsRefreshBlock? = if kind == .folder {
            .folderOnThisMac
        } else if !AIToolsCatalogName.isAccepted(name) {
            .nameNotAccepted
        } else {
            nil
        }
        return Entry(
            name: name,
            kind: kind,
            source: address,
            folderPath: record?.installLocation?.value,
            copiedAt: record?.lastUpdated?.value.flatMap(date),
            autoUpdate: record?.autoUpdate?.value,
            refreshBlock: refreshBlock
        )
    }

    private static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }

    // MARK: - displayed source

    // What is shown is built only from allowed characters, so that no user name, password, query
    // or token passes. Whatever is not plainly an address is not shown at all.

    private static func gitHubAddress(_ repository: String) -> String? {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && consists($0, of: "-._") }) else { return nil }
        return joined(host: "github.com", rest: repository[...])
    }

    /// Host and path of `scheme://…` or `user@host:path`, without scheme, user, password, port,
    /// query and the ending `.git`.
    private static func displayedAddress(_ address: String) -> String? {
        if let mark = address.range(of: "://") {
            let scheme = address[..<mark.lowerBound].lowercased()
            guard ["https", "http", "ssh", "git", "git+ssh"].contains(scheme) else { return nil }
            let afterScheme = address[mark.upperBound...]
            let end = afterScheme.firstIndex { "/?#".contains($0) } ?? afterScheme.endIndex
            let authority = afterScheme[..<end]
            let server = authority.lastIndex(of: "@").map { authority[authority.index(after: $0)...] } ?? authority
            return host(of: server).flatMap { joined(host: $0, rest: afterScheme[end...]) }
        }
        // A colon before any slash, after a user name: anything else is a path on this Mac or unknown.
        guard let colon = address.firstIndex(of: ":"),
              let at = address[..<colon].lastIndex(of: "@"),
              !address[..<colon].contains("/") else { return nil }
        let server = address[address.index(after: at)..<colon]
        return host(of: server).flatMap { joined(host: $0, rest: address[address.index(after: colon)...]) }
    }

    /// The host of `server`, which may name a port. A port that is no number means that this is a
    /// user name and a part of a password.
    private static func host(of server: Substring) -> Substring? {
        let end: Substring.Index
        if server.first == "[" {
            guard let close = server.firstIndex(of: "]"),
                  consists(server[server.index(after: server.startIndex)..<close], of: ":.") else { return nil }
            end = server.index(after: close)
        } else {
            end = server.firstIndex(of: ":") ?? server.endIndex
            guard !server[..<end].isEmpty, consists(server[..<end], of: "-.") else { return nil }
        }
        let port = server[end...]
        guard port.isEmpty || (port.first == ":" && port.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return server[..<end]
    }

    /// `rest` is what follows the host. An `@` there can be the end of a password that holds `/`,
    /// `?` or `#`, so nothing is shown then. A `%` is allowed only as an encoded space.
    private static func joined(host: Substring, rest: Substring) -> String? {
        guard !rest.contains("@") else { return nil }
        var path = rest.prefix { $0 != "?" && $0 != "#" }.split(separator: "/").joined(separator: "/")
        if path.lowercased().hasSuffix(".git") {
            path.removeLast(4)
            path = path.split(separator: "/").joined(separator: "/")
        }
        guard consists(path.replacingOccurrences(of: "%20", with: "")[...], of: "-._+/") else { return nil }
        return path.isEmpty ? String(host) : "\(host)/\(path)"
    }

    /// Whether `text` holds only ASCII letters, digits and `marks`.
    private static func consists(_ text: Substring, of marks: String) -> Bool {
        text.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || marks.contains($0) }
    }
}
