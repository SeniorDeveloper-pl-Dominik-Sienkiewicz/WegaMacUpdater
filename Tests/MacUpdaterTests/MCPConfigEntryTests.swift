import Testing
@testable import MacUpdaterCore

@Suite("What is kept of how an MCP server starts")
struct MCPConfigEntryTests {
    @Test(arguments: [
        ("npx", ["-y", "pkg"], "pkg"),
        ("/opt/homebrew/bin/npx", ["--yes", "@scope/pkg@1.2.3", "--key", "s"], "@scope/pkg@1.2.3"),
        ("npx", ["-y", "--package=@scope/pkg@^1.2", "bin"], "@scope/pkg@^1.2"),
        ("npx", ["-p", "pkg@latest", "bin"], "pkg@latest"),
        ("npx", ["-y", "mcp-remote", "https://example.com/s", "--header", "s"], "mcp-remote"),
        ("uvx", ["pkg==1.2.3"], "pkg==1.2.3"),
        ("uvx", ["--python", "3.12", "--with", "other", "pkg@latest"], "pkg@latest"),
        ("node", ["/srv/private-name/server.js", "s"], "server.js"),
        ("python3", ["server.py"], "server.py"),
        ("python3", ["-m", "module.server", "s"], "module.server"),
        ("bunx", ["--bun", "pkg@1.2.3"], "pkg@1.2.3"),
        ("npm", ["exec", "--yes", "--", "pkg@1.2.3"], "pkg@1.2.3"),
        ("pnpm", ["dlx", "pkg"], "pkg"),
        ("yarn", ["dlx", "-p", "pkg", "bin"], "pkg"),
        ("uv", ["tool", "run", "--from", "pkg==1.2.3", "serve"], "pkg==1.2.3"),
        ("uv", ["run", "--directory", "/srv/private-name", "server.py"], "server.py"),
        ("bash", ["/srv/private-name/start.sh"], "start.sh"),
    ])
    func aKnownLauncherKeepsOnlyThePackageOrScript(command: String, arguments: [String], target: String) {
        #expect(MCPConfigEntry(command: command, arguments: arguments).launch(for: .codex)
            == .command(program: String(command.split(separator: "/").last ?? ""), target: target))
    }

    @Test(arguments: [
        ("npx", ["--registry", "secret", "pkg"]),
        ("npx", ["-p", "a", "-p", "b", "bin"]),
        ("npx", ["private-owner/private-name"]),
        ("npx", ["pkg@${VERSION:-secret}"]),
        ("npx", []),
        ("uvx", ["--from", "git+https://secret@example.com/r", "serve"]),
        ("uvx", ["--index-url", "https://secret@example.com", "pkg"]),
        ("node", ["--import", "x.js", "server.js"]),
        ("node", ["secret"]),
        ("node", ["-e", "secret.js"]),
        ("python3", ["-c", "secret.py"]),
        ("sh", ["-c", "KEY=secret start.sh"]),
        ("npm", ["run", "start"]),
        ("pnpm", ["start"]),
        ("uv", ["run", "server"]),
        ("npx", ["https://example.com/pkg.tgz?token=secret"]),
        ("docker", ["run", "-e", "KEY=secret", "image"]),
        ("server", ["pkg"]),
    ])
    func anArgumentOfAnUnknownFormIsNotKept(command: String, arguments: [String]) {
        #expect(MCPConfigEntry(command: command, arguments: arguments).launch(for: .codex) == .command(program: command, target: nil))
    }

    @Test(arguments: ["npx -y pkg --key a/secret", "${KEY:-/srv/secret}", "KEY=a/secret", "https://secret@example.com/secret", "/srv/", ""])
    func aCommandThatIsNotPlainlyAPathIsNotEstablished(command: String) {
        #expect(MCPConfigEntry(command: command).launch(for: .codex) == nil)
    }

    @Test(arguments: [
        ("https://mcp.Example.com/path?key=s", "mcp.example.com"),
        ("https://user:s@example.com:8443/", "example.com"),
        ("http://[::1]:3000/mcp", "[::1]"),
        ("https://${HOST}/mcp", nil),
        ("https://secret/part@example.com/", nil),
        ("https://secret#part@example.com/", nil),
        ("https://user:secret", nil),
        ("file:///srv/secret", nil),
        ("secret", nil),
    ] as [(String, String?)])
    func onlyAPlainHostOfAnAddressIsKept(address: String, host: String?) {
        #expect(MCPConfigEntry(address: address).launch(for: .codex) == .remote(host: host))
    }

    @Test func claudeCodeNeedsATypeForAnAddress() {
        let address = "https://a.example.com"
        for type in ["http", "streamable-http", "sse", "ws"] {
            #expect(MCPConfigEntry(type: type, address: address).launch(for: .claudeCode) == .remote(host: "a.example.com"))
        }
        #expect(MCPConfigEntry(address: address).launch(for: .claudeCode) == nil)
        #expect(MCPConfigEntry(type: "sdk", command: "a").launch(for: .claudeCode) == nil)
    }
}
