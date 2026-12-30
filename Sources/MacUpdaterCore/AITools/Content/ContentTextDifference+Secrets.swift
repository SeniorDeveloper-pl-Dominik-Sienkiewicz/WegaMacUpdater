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
        /// Without the extension.
        private static let stems: Set<String> = [
            "credential", "credentials", "passwd", "password", "passwords", "secret", "secrets",
        ]
        private static let names: Set<String> = [
            ".boto", ".dockercfg", ".envrc", ".git-credentials", ".gitconfig", ".htpasswd", ".pgpass", ".s3cfg", "_netrc", "config",
        ]
        private static let folders: Set<String> = [".aws", ".docker", ".gnupg", ".kube", ".ssh", "credentials", "secrets"]
        private static let sshKeys = ["id_dsa", "id_ecdsa", "id_ed25519", "id_rsa"]

        /// The files the plugin declares its hooks, servers and settings in; a manifest may give them any name.
        private let declared: Set<String>

        init(declared: Set<String>) {
            self.declared = Set(declared.map(Self.normal))
        }

        func contains(_ path: String, in folders: [ClaudeProfileFiles.Folder]) -> Bool {
            let path = Self.normal(path)
            if declared.contains(path) || Self.isWithheld(path) { return true }
            // A link shows the content of the file it leads to.
            return folders.contains { folder in
                let place = URL(filePath: folder.path).appending(path: path).resolvingSymlinksInPath()
                return Self.isWithheld(Self.normal(place.lastPathComponent))
            }
        }

        private static func normal(_ path: String) -> String {
            var parts: [Substring] = []
            for part in path.lowercased().split(separator: "/") where part != "." {
                if part == ".." { _ = parts.popLast() } else { parts.append(part) }
            }
            return parts.joined(separator: "/")
        }

        private static func isWithheld(_ path: String) -> Bool {
            let parts = path.split(separator: "/").map(String.init)
            guard let name = parts.last else { return false }
            // `settings.json.bak` and `.env~` hold what the file they were copied from holds.
            let pieces = name.split(separator: ".").map { $0.trimmingCharacters(in: ["~", "#"]) }
            let suffixes = name.hasPrefix(".") ? pieces[...] : pieces.dropFirst()
            return names.contains(name)
                || suffixes.contains(where: formats.contains)
                || pieces.first.map(stems.contains) == true
                || name.hasPrefix(".") && pieces.first?.hasSuffix("rc") == true
                || sshKeys.contains(where: name.hasPrefix)
                || parts.dropLast().contains(where: folders.contains)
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
