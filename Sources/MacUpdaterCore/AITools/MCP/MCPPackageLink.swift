/// The installed package that a server's program was confirmed to come from.
public enum AIToolsMCPPackage: Equatable, Sendable {
    /// A global package of the npm that Wega updates with.
    case npm(String)
    /// `tap` is `nil` for a formula of Homebrew's own.
    case homebrewFormula(String, tap: String?)
    case homebrewCask(String)
    case uvTool(String)

    /// Without the tap, which can be a private repository.
    public var name: String {
        switch self {
        case .npm(let name), .homebrewFormula(let name, _), .homebrewCask(let name), .uvTool(let name): name
        }
    }

    /// The key „Aktualizacje” uses for the package; `nil` when Wega does not update its kind.
    public var updateKey: String? {
        switch self {
        case .npm(let name): UpdatePlanner.key(name: name, kind: .npm)
        case .homebrewFormula(let name, let tap):
            UpdatePlanner.key(name: tap.map { "\($0)/\(name)" } ?? name, kind: .formula)
        case .homebrewCask(let token): UpdatePlanner.key(name: token, kind: .cask)
        case .uvTool: nil
        }
    }
}

public enum AIToolsMCPPackageLink: Equatable, Sendable {
    case package(AIToolsMCPPackage)
    /// No package is confirmed, so no action may be offered.
    case none(AIToolsMCPNoLinkReason)
}

public enum AIToolsMCPNoLinkReason: CaseIterable, Equatable, Sendable {
    /// Which copy of the program the client runs is not known.
    case placeNotEstablished
    case programMissing
    /// The program lies where an installer puts packages, but what lies there does not confirm one.
    case packageNotConfirmed
    /// A global npm package, but not of the npm that Wega updates with.
    case anotherNpm
    case versionManager
    case partOfAnApp
    case unknownInstaller
}
