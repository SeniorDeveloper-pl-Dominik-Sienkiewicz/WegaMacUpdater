import Foundation

/// The configuration file of one repository, read as data before Git is pointed at the repository.
struct SkillGitConfiguration {
    struct Source: Equatable, Sendable {
        let remote: String
        /// The full name of the branch in the source.
        let branch: String
        /// It may name a private repository, so it is kept in memory only.
        let address: String
    }

    private struct Entry {
        let section: String
        let subsection: String?
        let name: String
        let value: String

        /// As `git config --null --list` prints one: the key, a line feed and the value.
        init?(_ text: Substring) {
            let halves = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            guard let key = halves.first, let start = key.firstIndex(of: "."), let end = key.lastIndex(of: ".") else {
                return nil
            }
            section = key[..<start].lowercased()
            subsection = start == end ? nil : String(key[key.index(after: start)..<end])
            name = key[key.index(after: end)...].lowercased()
            value = halves.count == 2 ? String(halves[1]) : "true"
        }
    }

    /// What `git clone`, `git branch` and common tools write, and what has no part in a fast-forward.
    /// Any other setting could start a program or change what the update does.
    private static let harmless: [String: Set<String>] = [
        "core": ["repositoryformatversion", "filemode", "bare", "logallrefupdates", "ignorecase", "precomposeunicode"],
        "remote": ["url", "pushurl", "fetch", "gh-resolved"],
        "branch": ["remote", "merge", "rebase", "description", "pushremote", "vscode-merge-base"],
        "user": ["name", "email", "signingkey"],
        "commit": ["gpgsign"],
        "pull": ["rebase", "ff"],
        "push": ["default", "autosetupremote", "followtags"]
    ]

    private let entries: [Entry]

    static func read(_ repository: String, _ command: SkillGitCommand) async throws -> Self {
        let file = repository + "/.git/config"
        let listing = try await command.answer(["config", "--file", file, "--no-includes", "--null", "--list"], in: "/")
        let records = listing.split(separator: "\0")
        let entries = records.compactMap(Entry.init)
        guard entries.count == records.count else { throw AIToolsChangeBlock.unreadable }
        return Self(entries: entries)
    }

    func requireOnlyHarmless() throws {
        let isHarmless = entries.allSatisfy { entry in
            Self.harmless[entry.section]?.contains(entry.name) == true && !(entry.name == "url" && Self.startsProgram(entry.value))
        }
        guard isHarmless else { throw AIToolsChangeBlock.repositoryHooks }
    }

    func source(of branch: String, transports: Set<String>) throws -> Source {
        guard let remote = single("branch", branch, "remote"), let tracked = single("branch", branch, "merge"),
              tracked.hasPrefix("refs/heads/"), Self.isPlainName(tracked), Self.isPlainName(remote), remote != ".",
              let address = single("remote", remote, "url")
        else { throw AIToolsChangeBlock.noTrackedBranch }
        guard let transport = Self.transport(of: address), transports.contains(transport) else {
            throw AIToolsChangeBlock.notSupported
        }
        return Source(remote: remote, branch: tracked, address: address)
    }

    // MARK: - Private

    private func single(_ section: String, _ subsection: String, _ name: String) -> String? {
        let values = entries.filter { $0.section == section && $0.subsection == subsection && $0.name == name }
        return values.count == 1 ? values.first?.value : nil
    }

    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && !name.contains("..")
            && name.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 && !":?*[\\^~".unicodeScalars.contains($0) }
    }

    /// `ext::command` and every other `helper::address` starts the program `git-remote-helper`.
    private static func startsProgram(_ address: String) -> Bool {
        address.wholeMatch(of: /[A-Za-z0-9+.\-]+::.*/.dotMatchesNewlines()) != nil
    }

    /// `nil` for an address Wega does not use: also one that carries a password or a token.
    private static func transport(of address: String) -> String? {
        guard address.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value != 127 }) else { return nil }
        if address.hasPrefix("/") { return "file" }
        if let separator = address.range(of: "://") {
            let authority = address[separator.upperBound...].prefix { $0 != "/" }
            let user = authority.lastIndex(of: "@").map { authority[..<$0] }
            switch address[..<separator.lowerBound] {
            case "file": return "file"
            case "https": return authority.isEmpty || user != nil || address.contains("?") ? nil : "https"
            case "ssh":
                let host = user.map { authority.dropFirst($0.count + 1) } ?? authority
                let isUsable = !host.isEmpty && !host.hasPrefix("-") && !authority.hasPrefix("-")
                return isUsable && user?.contains(":") != true ? "ssh" : nil
            default: return nil
            }
        }
        // `host:path`, unless a slash comes first: then it is a relative path.
        let host = address.prefix { $0 != ":" && $0 != "/" }
        let isRemote = address.dropFirst(host.count).first == ":" && !host.isEmpty && !host.hasPrefix("-")
        return isRemote ? "ssh" : nil
    }
}
