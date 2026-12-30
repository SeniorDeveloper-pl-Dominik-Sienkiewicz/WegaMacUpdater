import Foundation

/// Ties a copy of an agent's command to the row „Aktualizacje” keeps for its package, so both
/// are one update with one set of rules.
public enum AgentCLIPackageLink: Equatable, Sendable {
    /// The key of that row, whether or not the package is out of date now.
    case linked(key: String)
    case notLinked(AgentCLINoLink)

    /// `checkedNpmPrefix` is the prefix of the npm Wega checks, `nil` when it could not be told.
    public static func link(for install: AgentCLIInstall, checkedNpmPrefix: String?) -> Self {
        switch install.owner {
        case let .homebrewFormula(name):
            return .linked(key: UpdatePlanner.key(name: name, kind: .formula))
        case let .homebrewCask(token):
            return .linked(key: UpdatePlanner.key(name: token, kind: .cask))
        case let .npm(prefix):
            guard let checkedNpmPrefix else { return .notLinked(.npmPrefixUnknown) }
            guard CleanupPathText.components(of: prefix) == CleanupPathText.components(of: checkedNpmPrefix)
            else { return .notLinked(.otherNpmPrefix) }
            guard let package = npmPackage(at: install.realPath)
            else { return .notLinked(.unknownOwner(.packageNotConfirmed)) }
            return .linked(key: UpdatePlanner.key(name: package, kind: .npm))
        case .vendorInstaller:
            return .notLinked(.vendorInstaller)
        case let .application(name):
            return .notLinked(.application(name))
        case let .notEstablished(reason):
            return .notLinked(.unknownOwner(reason))
        }
    }

    /// The scanner confirmed the package of an npm copy by its place below `node_modules`.
    private static func npmPackage(at path: String) -> String? {
        let below = CleanupPathText.components(of: path).drop { $0 != "node_modules" }.dropFirst()
        guard let first = below.first else { return nil }
        guard first.hasPrefix("@") else { return first }
        return below.dropFirst().first.map { "\(first)/\($0)" }
    }
}

/// Why Wega cannot update a copy.
public enum AgentCLINoLink: Equatable, Sendable {
    /// A global package of another npm than the one Wega checks.
    case otherNpmPrefix
    case npmPrefixUnknown
    case vendorInstaller
    case application(String)
    case unknownOwner(AgentCLIUnknownOwner)
}
