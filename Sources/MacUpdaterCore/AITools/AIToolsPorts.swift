import Foundation

/// Reads the plugins of Claude Code. Throws only on cancellation.
public protocol AIToolsReading: Sendable {
    func check(commandFound: Bool, at time: Date) async throws -> AIToolsCheckOutcome
}

/// Refreshes one catalog. Cancelling it ends as `.stopped`.
public protocol AIToolsRefreshing: Sendable {
    func refresh(catalog: String) async -> AIToolsRefreshEnd
}

/// Keeps the last check result between launches. Saving `nil` empties the file.
public protocol AIToolsResultStoring {
    func load() -> AIToolsCheckResult?
    func save(_ result: AIToolsCheckResult?)
}
