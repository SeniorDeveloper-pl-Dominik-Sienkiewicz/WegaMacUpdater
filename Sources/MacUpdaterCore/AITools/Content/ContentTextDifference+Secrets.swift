import Foundation

/// What of a changed file is not shown, because it can be a key or a password: the author's, or one
/// the user wrote into the installed copy.
extension ContentTextDifference {
    /// The files whose content is withheld whatever it says. Better one file too many than a key.
    struct Withheld {
        private static let formats: Set<String> = [
            // Settings, with the values a program is given.
            "cfg", "cnf", "conf", "env", "ini", "json", "json5", "jsonc", "plist", "properties", "tfstate", "tfvars", "toml",
            "xml", "yaml", "yml",
            // Keys, certificates and the stores that hold them.
            "age", "asc", "cer", "crt", "der", "gpg", "jks", "kdbx", "key", "keystore", "mobileprovision", "ovpn", "p12", "p8",
            "pem", "pfx", "pgp", "ppk",
        ]
        /// Words that name a key or a password, or a file known to hold one.
        private static let secretWords: Set<String> = [
            "accesskey", "apikey", "apikeys", "authtoken", "boto", "config", "credential", "credentials", "dockercfg", "dsa",
            "ecdsa", "ed25519", "envrc", "gitconfig", "htpasswd", "keys", "netrc", "passphrase", "passwd", "password", "passwords",
            "pgpass", "privatekey", "rsa", "s3cfg", "secret", "secretkey", "secrets", "token", "tokens",
        ]
        /// A source or a text for reading is withheld only for its whole name: `token-counter.py` and
        /// `api-key.md` are about keys, `secrets.py` holds them.
        private static let secretStems: Set<String> = [
            "credential", "credentials", "passwd", "password", "passwords", "secret", "secrets",
        ]
        private static let readable: Set<String> = [
            "applescript", "bash", "bat", "c", "cjs", "cmd", "cpp", "css", "cts", "fish", "go", "h", "htm", "html", "java", "js", "jsx",
            "kt", "lua", "markdown", "md", "mdx", "mjs", "mts", "php", "pl", "ps1", "py", "rb", "rs", "rst", "scss", "sh", "sql",
            "svelte", "swift", "ts", "tsx", "vue", "zsh",
        ]
        private static let folders: Set<String> = [".aws", ".docker", ".gnupg", ".kube", ".ssh", "credentials", "secrets"]

        private let roots: [String]
        /// The files the plugin declares its hooks, servers and settings in, whatever their names, and
        /// what these files and the ones withheld for their name lead to when they are links.
        private let places: Set<String>

        init(declared: Set<String>, trees: [ContentComparison.Tree]) {
            roots = trees.map(\.root.path)
            let paths = declared.union(trees.flatMap(\.files).filter { Self.isWithheld(Self.normal($0)) })
            var places = Set(paths.map(Self.normal))
            for root in roots {
                for path in paths {
                    if case .inside(let place) = Self.place(of: path, in: root) { places.insert(place) }
                }
            }
            self.places = places
        }

        func contains(_ path: String) -> Bool {
            let name = Self.normal(path)
            return places.contains(name) || Self.isWithheld(name) || roots.contains { root in
                switch Self.place(of: path, in: root) {
                case .missing: false
                case .outside: true
                case .inside(let place): places.contains(place) || Self.isWithheld(place)
                }
            }
        }

        private enum Place {
            case missing, outside
            /// Relative to the folder, every link followed.
            case inside(String)
        }

        private static func place(of path: String, in root: String) -> Place {
            guard let place = resolved(root + "/" + path) else { return .missing }
            guard let root = resolved(root), place.utf8.starts(with: (root + "/").utf8) else { return .outside }
            return .inside(normal(String(decoding: place.utf8.dropFirst(root.utf8.count + 1), as: UTF8.self)))
        }

        private static func resolved(_ path: String) -> String? {
            guard let place = realpath(path, nil) else { return nil }
            defer { free(place) }
            return String(cString: place)
        }

        private static func normal(_ path: String) -> String {
            var parts: [Substring] = []
            for part in path.lowercased().split(separator: "/") where part != "." {
                if part == ".." { _ = parts.popLast() } else { parts.append(part) }
            }
            return parts.joined(separator: "/")
        }

        private static func isWithheld(_ path: String) -> Bool {
            let parts = path.split(separator: "/")
            guard let name = parts.last else { return false }
            if parts.dropLast().contains(where: { folders.contains(String($0)) }) { return true }
            let isHidden = name.hasPrefix(".")
            let pieces = name.split(separator: ".").map(String.init)
            if !isHidden, let last = pieces.last, pieces.count > 1, readable.contains(last) {
                return secretStems.contains(pieces[0]) || pieces.dropFirst().contains(where: formats.contains)
            }
            // A copy such as `settings.json_bak` or `.env-prod` holds what the file it was made from holds.
            let words = name.split { ".-_~# ".contains($0) }.map(String.init)
            return words.contains { formats.contains($0) || secretWords.contains($0) }
                || isHidden && words.first?.hasSuffix("rc") == true
        }
    }

    /// Whether `text` has a private key written out in it. Its lines show nothing that tells them
    /// from other text, so the whole file is withheld.
    static func holdsPrivateKey(_ text: String) -> Bool {
        text.range(of: "-----BEGIN [A-Z0-9 ]*PRIVATE KEY", options: .regularExpression) != nil
    }

    /// Letters, digits and the signs a key is made of, or what stands between two such words.
    static func pieces(of line: ArraySlice<UInt8>) -> [(bytes: ArraySlice<UInt8>, isWord: Bool)] {
        var pieces: [(bytes: ArraySlice<UInt8>, isWord: Bool)] = []
        var start = line.startIndex
        while start < line.endIndex {
            let isWord = isKeySign(line[start])
            let end = line[start...].firstIndex { isKeySign($0) != isWord } ?? line.endIndex
            pieces.append((line[start..<end], isWord))
            start = end
        }
        return pieces
    }

    private static func isKeySign(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"), UInt8(ascii: "-"), UInt8(ascii: "."): true
        default: false
        }
    }

    /// How the keys begin that ``LogRedaction`` knows by their shape.
    private static let keyStarts = ["ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_", "xox", "sk-", "AKIA", "eyJ"]
    /// The time ``LogRedaction`` takes grows with the square of a word's length.
    private static let longestCheckedWord = 256

    /// `word` with every key replaced that ``LogRedaction`` knows by its shape, or `nil` when it holds
    /// none. Its other rules are not used, because they would also hide what a script calls and where
    /// it writes, such as `password=$(curl …)`. They need a space, `=`, `/` or `@`, which no word has.
    static func masked(_ word: String) -> String? {
        guard keyStarts.contains(where: word.contains) else { return nil }
        guard word.utf8.count <= longestCheckedWord else { return LogRedaction.secretPlaceholder }
        let masked = LogRedaction.redact(word)
        return masked == word ? nil : masked
    }
}
