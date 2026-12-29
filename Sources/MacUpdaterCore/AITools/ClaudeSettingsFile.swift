import Foundation

/// What the user's `settings.json` says about plugins. Only true and false count.
public enum ClaudeSettingsFile: Equatable, Sendable {
    case missing
    case damaged
    /// Enabled plugins by `name@catalog`, automatic updates by catalog name.
    case readable(enabledPlugins: [String: Bool], autoUpdate: [String: Bool])

    private struct Document: Decodable {
        let enabledPlugins: ClaudeTolerant<[String: ClaudeTolerant<Bool>]>?
        let extraKnownMarketplaces: ClaudeTolerant<[String: ClaudeTolerant<Marketplace>]>?
    }

    private struct Marketplace: Decodable {
        let autoUpdate: ClaudeTolerant<Bool>?
    }

    /// The content of an existing file: `.readable` or `.damaged`.
    public static func decode(_ data: Data) -> Self {
        guard let document = try? JSONDecoder().decode(Document.self, from: data) else { return .damaged }
        return .readable(
            enabledPlugins: (document.enabledPlugins?.value ?? [:]).compactMapValues(\.value),
            autoUpdate: (document.extraKnownMarketplaces?.value ?? [:]).compactMapValues { $0.value?.autoUpdate?.value }
        )
    }

    public func isEnabled(_ identity: AIToolsPluginIdentity) -> Bool? {
        guard case .readable(let enabledPlugins, _) = self else { return nil }
        return enabledPlugins[identity.claudeKey]
    }

    /// `recorded` is what the list of catalogs says. A damaged file gives nothing, because it could
    /// have overridden that.
    public func autoUpdate(catalog: String, recorded: Bool?) -> Bool? {
        switch self {
        case .missing: recorded
        case .damaged: nil
        case .readable(_, let autoUpdate): autoUpdate[catalog] ?? recorded
        }
    }
}
