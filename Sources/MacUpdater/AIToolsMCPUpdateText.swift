import Foundation
import MacUpdaterCore

/// What is said about the MCP servers of a package after it was updated: the version on disk, the
/// running server and the connection, each on its own, and how to connect again.
enum AIToolsMCPUpdateText {
    static func sentence(_ check: MCPPackageUpdateCheck) -> String {
        [
            trf("Korzystają z niego serwery MCP: %@.", AIToolsMCPText.names(check.servers)),
            disk(check.disk),
            process(check.process),
            connection(check.connection),
            reconnect(check),
        ].compactMap(\.self).joined(separator: " ")
    }

    private static func disk(_ disk: MCPPackageUpdateCheck.Disk) -> String {
        switch disk {
        case .confirmed(let version): trf("Wersja na dysku: %@.", version)
        case .older(let version): trf("Wersja na dysku: nadal starsza, %@.", version)
        case .notConfirmed: tr("Wersja na dysku: niepotwierdzona.")
        }
    }

    private static func process(_ process: MCPPackageUpdateCheck.ServerProcess) -> String {
        switch process {
        case .stillOld: tr("Działający program: nadal stary.")
        case .notEstablished: tr("Działający program: nieustalony, bo nie wiem, czy to już nowa wersja.")
        }
    }

    private static func connection(_ connection: MCPPackageUpdateCheck.Connection) -> String {
        switch connection {
        case .notReady: tr("Połączenie: jeszcze nie z nową wersją.")
        case .notEstablished: tr("Połączenie: nieustalone.")
        }
    }

    /// `nil` when the servers would only start the older version again.
    private static func reconnect(_ check: MCPPackageUpdateCheck) -> String? {
        if case .older = check.disk { return nil }
        return trf("Żeby zadziałała nowa wersja, połącz je ponownie: %@. Sama niczego nie uruchamiam ponownie.",
                   check.clients.map(way).joined(separator: ", "))
    }

    private static func way(of client: AIToolsAgent) -> String {
        switch client {
        case .claudeCode: trf("w %@ wpisz /mcp", AIToolsMCPText.name(of: client))
        case .claudeDesktop, .codex, .copilot, .cursor, .geminiCLI, .vsCode:
            trf("w %@ zacznij nową sesję", AIToolsMCPText.name(of: client))
        }
    }
}
