import Foundation
import Testing
@testable import MacUpdaterCore

@Suite("Update pages of the agent commands")
struct AppEndpointsAgentPagesTests {
    private static let claude = "https://code.claude.com/docs/en/setup#update-claude-code"
    private static let codex = "https://learn.chatgpt.com/docs/codex/cli"

    private static func pages(overlaying json: [String: String]) throws -> [String?] {
        let overlay = try JSONDecoder().decode(AppEndpointsOverlay.self, from: JSONEncoder().encode(json))
        let endpoints = try AppEndpoints.loadBundled().overlaying(overlay)
        return [AIToolsAgent.claudeCode, .codex].map { endpoints.agentUpdatePageURL($0)?.absoluteString }
    }

    @Test
    func onlyTheAgentsWithACheckedPageHaveOne() throws {
        let endpoints = try AppEndpoints.loadBundled()
        let pages = AIToolsAgent.allCases.reduce(into: [AIToolsAgent: String]()) { pages, agent in
            pages[agent] = endpoints.agentUpdatePageURL(agent)?.absoluteString
        }

        #expect(pages == [.claudeCode: Self.claude, .codex: Self.codex])
    }

    @Test
    func anOverlayMayMoveAPageOnItsOwnHost() throws {
        let moved = try Self.pages(overlaying: [
            "claudeCodeUpdatePage": "https://code.claude.com/docs/en/updates",
            "codexUpdatePage": "https://learn.chatgpt.com/docs/codex/update",
        ])

        #expect(moved == ["https://code.claude.com/docs/en/updates", "https://learn.chatgpt.com/docs/codex/update"])
    }

    @Test(arguments: [
        "https://example.invalid/docs",
        "https://github.com/someone/page",
        "http://code.claude.com/docs/en/setup",
        "https://user@code.claude.com/docs/en/setup",
        "https://code.claude.com:8443/docs/en/setup",
        "file:///etc/hosts",
    ])
    func anOverlayCannotSendTheUserElsewhere(address: String) throws {
        let pages = try Self.pages(overlaying: ["claudeCodeUpdatePage": address, "codexUpdatePage": address])

        #expect(pages == [Self.claude, Self.codex])
    }
}
