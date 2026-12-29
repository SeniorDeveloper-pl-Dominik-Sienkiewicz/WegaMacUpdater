import Foundation

// MARK: - Identity

/// Where an install applies.
public enum AIToolsScope: Hashable, Sendable, Codable {
    case user
    case project
    case local
    case managed
    case other(String)

    public init(name: String) {
        switch name {
        case "user": self = .user
        case "project": self = .project
        case "local": self = .local
        case "managed": self = .managed
        default: self = .other(name)
        }
    }
}

/// A plugin by name, catalog and scope. It is never an item key of Wega.
public struct AIToolsPluginIdentity: Hashable, Sendable, Codable {
    public let name: String
    public let catalog: String
    public let scope: AIToolsScope

    /// Splits Claude Code's key at its last `@`; `nil` without one, with an empty part, or when the key holds a path.
    public init?(key: String, scope: AIToolsScope) {
        guard let at = key.lastIndex(of: "@") else { return nil }
        let name = String(key[..<at])
        let catalog = String(key[key.index(after: at)...])
        guard !name.isEmpty, !catalog.isEmpty,
              !AIToolsPathText.isPath(key), AIToolsPathText.atBeforePath(in: key) == nil else { return nil }
        self.name = name
        self.catalog = catalog
        self.scope = scope
    }

    /// Claude Code's own key, `name@catalog`.
    public var claudeKey: String { "\(name)@\(catalog)" }
}

public enum AIToolsPluginID: Hashable, Sendable, Codable {
    case plugin(AIToolsPluginIdentity)
    /// An entry without a full identity: the text that could be read and its place in the list.
    case incomplete(text: String, position: Int)
}

// MARK: - Comparison

/// The first word names the install, the second the catalog.
public enum AIToolsNotComparableReason: Equatable, Sendable, Codable {
    case anotherRevision(coversWholeCatalog: Bool)
    case versionAgainstRevision
    case revisionAgainstVersion
    case versionsWithoutOrder
}

public enum AIToolsNoDataReason: Equatable, Sendable, Codable {
    case noVersionOnEitherSide
    case catalogDamaged
    case catalogOutsideProfile
    case pluginNotInCatalog
    case catalogUnknown
    case catalogListDamaged
    case pluginUnreadableInCatalog
    case catalogStatesNothing
    case installedVersionUnknown
    case incompleteEntry
    case entriesDifferInVersion
    case entriesDifferInRevision
}

public enum AIToolsComparison: Equatable, Sendable, Codable {
    case equal
    case newer
    case older
    case notComparable(AIToolsNotComparableReason)
    case noData(AIToolsNoDataReason)
}

/// Where the catalog's answer came from.
public enum AIToolsEvidenceSource: Equatable, Sendable, Codable {
    case pluginManifest
    case catalogEntryVersion
    case catalogEntryRevision
    case catalogRevision
}

public enum AIToolsComparedBy: Equatable, Sendable, Codable {
    case version
    case revision
}

public struct AIToolsEvidence: Equatable, Sendable, Codable {
    public let source: AIToolsEvidenceSource?
    public let offered: AIToolsFact?
    public let catalogDate: Date?
    /// `nil` when nothing was compared.
    public let comparedBy: AIToolsComparedBy?

    public init(source: AIToolsEvidenceSource?, offered: AIToolsFact?, catalogDate: Date?, comparedBy: AIToolsComparedBy?) {
        self.source = source
        self.offered = offered
        self.catalogDate = catalogDate
        self.comparedBy = comparedBy
    }
}

public enum AIToolsCatalogOffer: Equatable, Sendable {
    case offers(AIToolsFact, from: AIToolsEvidenceSource)
    case nothing
    case unavailable(AIToolsNoDataReason)
}

// MARK: - Plugin and catalog

/// How many of each component a plugin holds; `nil` when that cannot be told.
public struct AIToolsContents: Equatable, Sendable, Codable {
    public let skills: Int?
    public let agents: Int?
    public let hooks: Int?

    public static let unknown = AIToolsContents(skills: nil, agents: nil, hooks: nil)

    public init(skills: Int?, agents: Int?, hooks: Int?) {
        self.skills = skills
        self.agents = agents
        self.hooks = hooks
    }
}

public struct AIToolsPlugin: Identifiable, Equatable, Sendable, Codable {
    public let id: AIToolsPluginID
    public let installedVersion: String?
    public let installedRevision: String?
    public let isEnabled: Bool?
    public let comparison: AIToolsComparison
    public let evidence: AIToolsEvidence
    public let contents: AIToolsContents
    /// Whether a later stage may ever change this install: only with a full identity.
    public let mayBeWritten: Bool

    /// `mayBeWritten` follows from `id`, so it is neither saved nor read back.
    private enum CodingKeys: String, CodingKey {
        case id, installedVersion, installedRevision, isEnabled, comparison, evidence, contents
    }

    public init(
        id: AIToolsPluginID,
        installedVersion: String?,
        installedRevision: String?,
        isEnabled: Bool?,
        comparison: AIToolsComparison,
        evidence: AIToolsEvidence,
        contents: AIToolsContents
    ) {
        self.id = id
        self.installedVersion = installedVersion
        self.installedRevision = installedRevision
        self.isEnabled = isEnabled
        self.comparison = comparison
        self.evidence = evidence
        self.contents = contents
        if case .plugin = id {
            mayBeWritten = true
        } else {
            mayBeWritten = false
        }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(AIToolsPluginID.self, forKey: .id),
            installedVersion: values.decodeIfPresent(String.self, forKey: .installedVersion),
            installedRevision: values.decodeIfPresent(String.self, forKey: .installedRevision),
            isEnabled: values.decodeIfPresent(Bool.self, forKey: .isEnabled),
            comparison: values.decode(AIToolsComparison.self, forKey: .comparison),
            evidence: values.decode(AIToolsEvidence.self, forKey: .evidence),
            contents: values.decode(AIToolsContents.self, forKey: .contents)
        )
    }

    public var displayName: String {
        switch id {
        case .plugin(let identity): identity.name
        case .incomplete(let text, _): text
        }
    }

    public var catalogName: String? {
        guard case .plugin(let identity) = id else { return nil }
        return identity.catalog
    }

    public var isNewer: Bool { comparison == .newer }

    /// An incomplete entry always does; otherwise what cannot be judged. An older catalog does not.
    public var needsAttention: Bool {
        if case .incomplete = id { return true }
        switch comparison {
        case .notComparable, .noData: return true
        case .equal, .newer, .older: return false
        }
    }
}

public enum AIToolsCatalogKind: Equatable, Sendable, Codable {
    case git
    case folder
    case other
}

public enum AIToolsRefreshBlock: Equatable, Sendable, Codable {
    case folderOnThisMac
    case nameNotAccepted
}

public struct AIToolsCatalog: Identifiable, Equatable, Sendable, Codable {
    public let name: String
    /// Host and path; `nil` for a folder or when unknown.
    public let source: String?
    public let kind: AIToolsCatalogKind
    public let copiedAt: Date?
    public let autoUpdate: Bool?
    public let isReadable: Bool
    public let refreshBlock: AIToolsRefreshBlock?
    /// Whether a `.git` folder was seen in the saved copy; only then is `source` known to be where it came from.
    public let isCopyGitClone: Bool

    public var id: String { name }

    public init(
        name: String,
        source: String?,
        kind: AIToolsCatalogKind,
        copiedAt: Date?,
        autoUpdate: Bool?,
        isReadable: Bool,
        refreshBlock: AIToolsRefreshBlock?,
        isCopyGitClone: Bool
    ) {
        self.name = name
        self.source = source
        self.kind = kind
        self.copiedAt = copiedAt
        self.autoUpdate = autoUpdate
        self.isReadable = isReadable
        self.refreshBlock = refreshBlock
        self.isCopyGitClone = isCopyGitClone
    }
}

/// A catalog as the list of known catalogs names it, read just before a refresh.
public struct AIToolsKnownCatalog: Equatable, Sendable {
    public let name: String
    public let refreshBlock: AIToolsRefreshBlock?

    public init(name: String, refreshBlock: AIToolsRefreshBlock?) {
        self.name = name
        self.refreshBlock = refreshBlock
    }
}

// MARK: - Check

public struct AIToolsCheckResult: Equatable, Sendable, Codable {
    public let checkedAt: Date
    public let plugins: [AIToolsPlugin]
    public let catalogs: [AIToolsCatalog]
    public let isCatalogListReadable: Bool
    /// Installs of other scopes than the user's.
    public let otherScopeCount: Int
    public let otherScopesAreProjectsOnly: Bool

    public init(
        checkedAt: Date,
        plugins: [AIToolsPlugin],
        catalogs: [AIToolsCatalog],
        isCatalogListReadable: Bool,
        otherScopeCount: Int,
        otherScopesAreProjectsOnly: Bool
    ) {
        self.checkedAt = checkedAt
        self.plugins = plugins
        self.catalogs = catalogs
        self.isCatalogListReadable = isCatalogListReadable
        self.otherScopeCount = otherScopeCount
        self.otherScopesAreProjectsOnly = otherScopesAreProjectsOnly
    }

    public var newerCount: Int { plugins.count(where: \.isNewer) }

    public var attentionCount: Int { plugins.count(where: \.needsAttention) }

    public var incompleteCount: Int {
        plugins.count { if case .incomplete = $0.id { true } else { false } }
    }
}

public enum AIToolsCheckFailure: Equatable, Sendable {
    case noPermission
    case damagedData
}

public enum AIToolsCheckOutcome: Equatable, Sendable {
    case result(AIToolsCheckResult)
    case notFound
    case failed(AIToolsCheckFailure)
}

// MARK: - Refresh

public enum AIToolsRefreshOutcome: CaseIterable, Equatable, Sendable {
    case done
    case stopped
    case tooLong
    case noCommand
    case unexpectedAnswer
    case unknownCatalog
    case unreachable
}

public enum AIToolsRefreshEnd: Equatable, Sendable {
    case ended(AIToolsRefreshOutcome)
    /// Only closes the dialog.
    case notStarted
}

public enum AIToolsRefreshState: Equatable, Sendable {
    case running
    case ended(AIToolsRefreshOutcome)
}
