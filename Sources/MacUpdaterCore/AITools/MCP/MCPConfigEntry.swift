import Foundation

/// One server's entry while it is read. It holds raw text that can be a secret, so it is turned into
/// a launch at once and never stored, shown or logged. Fields without a property here are not read.
struct MCPConfigEntry {
    enum Client {
        case claudeCode
        case codex
        case geminiCLI
    }

    private let type: String?
    private let command: String?
    private let arguments: [String]
    private let address: String?
    /// Whether the entry sets a `PATH` for the server. The value is not read.
    private let hasOwnSearchPath: Bool

    init(
        type: String? = nil,
        command: String? = nil,
        arguments: [String] = [],
        address: String? = nil,
        hasOwnSearchPath: Bool = false
    ) {
        self.type = type
        self.command = command
        self.arguments = arguments
        self.address = address
        self.hasOwnSearchPath = hasOwnSearchPath
    }

    /// `nil` when the entry is in no form `client` accepts.
    func launch(for client: Client) -> AIToolsMCPLaunch? {
        switch client {
        case .claudeCode:
            switch type {
            case nil, "stdio": local
            case "http", "streamable-http", "sse", "ws": remote
            default: nil
            }
        case .codex:
            switch type {
            case nil where command != nil && address != nil: nil
            case nil: local ?? (command == nil ? remote : nil)
            case "stdio": local
            case "http", "streamable-http", "streamable_http": remote
            default: nil
            }
        case .geminiCLI:
            address != nil ? remote : local
        }
    }

    /// `nil` when the command is not plainly one path.
    var programPlace: AIToolsMCPProgramPlace? {
        command.flatMap { command in
            Self.program(of: command).map { _ in
                AIToolsMCPProgramPlace(command: command, hasOwnSearchPath: hasOwnSearchPath)
            }
        }
    }

    private var local: AIToolsMCPLaunch? {
        command.flatMap(Self.program).map { .command(program: $0, target: MCPConfigTarget.read(arguments, of: $0)) }
    }

    private var remote: AIToolsMCPLaunch? {
        address.map { .remote(host: Self.host(of: $0)) }
    }

    /// The last component of a command that is plainly one path. Text with a blank, a quote, a colon
    /// or `=` can be a whole command line or a variable's default value, and its end a secret.
    private static func program(of command: String) -> String? {
        guard command.allSatisfy({ isPlain($0) || "/~${}".contains($0) }),
              let name = command.split(separator: "/", omittingEmptySubsequences: false).last,
              !name.isEmpty, name.allSatisfy(isPlain) else { return nil }
        return String(name)
    }

    private static func isPlain(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "-_.+@".contains(character)
    }

    /// The host of a web address, without user, password and port. An `@` after the first `/`, `?` or
    /// `#` can be the end of a password that holds that character, so there is no host to tell then.
    private static func host(of address: String) -> String? {
        let pattern = #"\A(?i:https?|wss?)://(?:[^/?#@]*@)?([A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(?::[0-9]+)?(?:[/?#][^@]*)?\z"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)),
              let range = Range(match.range(at: 1), in: address) else { return nil }
        return address[range].lowercased()
    }
}

extension MCPConfigEntry: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type, command, args, url, httpUrl, env
    }

    private enum EnvironmentKeys: String, CodingKey {
        case path = "PATH"
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String? {
            // A value of another type is there all the same, and as text it is in no accepted form.
            try fields.decodeIfPresent(ClaudeTolerant<String>.self, forKey: key).map { $0.value ?? "" }
        }
        try self.init(
            type: text(.type),
            command: text(.command),
            arguments: fields.decodeIfPresent(ClaudeTolerant<[String]>.self, forKey: .args)?.value ?? [],
            address: text(.httpUrl) ?? text(.url),
            hasOwnSearchPath: (try? fields.nestedContainer(keyedBy: EnvironmentKeys.self, forKey: .env))?.contains(.path) == true
        )
    }
}

extension MCPConfigEntry {
    init?(_ value: CodexConfigValue) {
        guard let fields = value.fields else { return nil }
        let arguments = fields["args"]?.items.map { $0.map(\.text) } ?? []
        self.init(
            command: fields["command"].map { $0.text ?? "" },
            arguments: arguments.contains(nil) ? [] : arguments.compactMap(\.self),
            address: fields["url"].map { $0.text ?? "" },
            hasOwnSearchPath: fields["env"]?.fields?["PATH"] != nil
        )
    }
}

/// The package, module or script a launcher was given. Every other argument can be a secret, so an
/// argument that is not in a known form ends the search instead of being skipped.
private enum MCPConfigTarget {
    static func read(_ arguments: [String], of program: String) -> String? {
        let afterFirst = Array(arguments.dropFirst())
        return switch (program, arguments.first) {
        case ("npx", _): npmPackage(in: arguments)
        case ("bunx", _): npmPackage(in: arguments, flags: ["--bun"])
        case ("npm", "exec"), ("npm", "x"), ("pnpm", "dlx"), ("yarn", "dlx"): npmPackage(in: afterFirst)
        case ("uvx", _): pythonPackage(in: arguments)
        case ("uv", "tool") where afterFirst.first == "run": pythonPackage(in: Array(afterFirst.dropFirst()))
        case ("uv", "run"):
            package(in: afterFirst, flags: [], naming: [], valued: ["--directory", "--project", "--with", "--python"])
                .flatMap { script($0, extensions: "py") }
        case ("python", "-m"), ("python3", "-m"): afterFirst.first.flatMap { matching($0, #"[A-Za-z_][\w.]*"#) }
        case ("python", let script?), ("python3", let script?): Self.script(script, extensions: "py")
        case ("node", let script?): Self.script(script, extensions: "js|mjs|cjs|ts|mts|cts")
        case ("sh", let script?), ("bash", let script?), ("zsh", let script?): Self.script(script, extensions: "sh|bash|zsh")
        default: nil
        }
    }

    private static func npmPackage(in arguments: [String], flags: Set<String> = ["-y", "--yes"]) -> String? {
        package(in: arguments, flags: flags, naming: ["-p", "--package"], valued: [])
            .flatMap { matching($0, #"(@[A-Za-z0-9][\w.-]*/)?[A-Za-z0-9][\w.-]*(@[\w.^~<>=*+-]+)?"#) }
    }

    private static func pythonPackage(in arguments: [String]) -> String? {
        package(in: arguments, flags: [], naming: ["--from"], valued: ["--with", "--python"])
            .flatMap { matching($0, #"[A-Za-z0-9][\w.-]*(\[[\w.,-]+\])?((==|>=|<=|~=|!=|<|>|@)[\w.*+!-]+)?"#) }
    }

    private static func package(
        in arguments: [String],
        flags: Set<String>,
        naming: Set<String>,
        valued: Set<String>
    ) -> String? {
        var rest = arguments[...]
        var named: String?
        while let argument = rest.popFirst() {
            if argument == "--" { return named ?? rest.first }
            guard argument.hasPrefix("-") else { return named ?? argument }
            if flags.contains(argument) { continue }
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard naming.union(valued).contains(parts[0]),
                  let value = parts.count == 2 ? parts[1] : rest.popFirst() else { return nil }
            if naming.contains(parts[0]) {
                guard named == nil else { return nil }
                named = value
            }
        }
        return named
    }

    /// The file name only: its folder can name the user or a private project.
    private static func script(_ path: String, extensions: String) -> String? {
        CleanupPathText.components(of: path).last
            .flatMap { matching($0, #"[A-Za-z0-9_][\w.-]*\.(\#(extensions))"#) }
    }

    /// `text` when all of it has the form of `pattern`, where a word holds ASCII characters only.
    private static func matching(_ text: String, _ pattern: String) -> String? {
        let isWhole = text.range(of: "\\A(\(pattern))\\z", options: .regularExpression) != nil
        return isWhole && text.allSatisfy(\.isASCII) ? text : nil
    }
}
