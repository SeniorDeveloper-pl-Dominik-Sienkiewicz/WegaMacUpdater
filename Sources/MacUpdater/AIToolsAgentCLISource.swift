import Foundation
import MacUpdaterCore
import Synchronization

/// The agent commands of this Mac and who updates each copy.
struct AIToolsAgentCLISource: AIToolsSourceProviding {
    let source = AIToolsSource.agentCLIs
    private let scan: @Sendable () async -> AgentCLIScan
    private let checkedNpmPrefix: @Sendable () async -> String?
    /// The vendor's documentation of an agent, `nil` where Wega has no checked address.
    private let vendorPage: @Sendable (AIToolsAgent) -> URL?
    private let history = History()

    init(
        scan: @escaping @Sendable () async -> AgentCLIScan,
        checkedNpmPrefix: @escaping @Sendable () async -> String?,
        vendorPage: @escaping @Sendable (AIToolsAgent) -> URL? = { _ in nil }
    ) {
        self.scan = scan
        self.checkedNpmPrefix = checkedNpmPrefix
        self.vendorPage = vendorPage
    }

    func read() async -> AIToolsSourceReading {
        let found = await scan()
        let hasNpmCopy = found.installs.contains { if case .npm = $0.owner { true } else { false } }
        let prefix = hasNpmCopy ? await checkedNpmPrefix() : nil
        let changes = history.changes(to: found)
        let vendorPage = vendorPage
        return AIToolsSourceReading {
            AIToolsAgentCLIText.page(found, changes: changes, checkedNpmPrefix: prefix, vendorPage: vendorPage)
        }
    }

    /// The last scan of this run of the app; it is never saved.
    private final class History: Sendable {
        private let previous = Mutex<AgentCLIScan?>(nil)

        func changes(to scan: AgentCLIScan) -> [AgentCLIActiveChange] {
            previous.withLock { previous in
                defer { previous = scan }
                return previous.map { scan.activeChanges(since: $0) } ?? []
            }
        }
    }
}
