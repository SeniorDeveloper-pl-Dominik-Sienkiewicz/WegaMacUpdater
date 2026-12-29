import Foundation

/// What one identity has installed, set against what its catalog offers.
public struct AIToolsComparedInstall: Equatable, Sendable {
    public let installedVersion: String?
    public let installedRevision: String?
    public let comparison: AIToolsComparison
    public let evidence: AIToolsEvidence
}

public enum AIToolsComparator {
    /// `entries` are the installs of one identity.
    public static func compare(
        _ entries: [AIToolsInstalledFacts],
        with offer: AIToolsCatalogOffer,
        catalogDate: Date?
    ) -> AIToolsComparedInstall {
        let version = entries.first?.version
        let revision = entries.first?.revision

        var source: AIToolsEvidenceSource?
        var offered: AIToolsFact?
        if case .offers(let fact, let from) = offer {
            source = from
            offered = fact
        }

        let (comparison, comparedBy) = judge(version: version, revision: revision, against: offer)

        return AIToolsComparedInstall(
            installedVersion: version,
            installedRevision: revision,
            comparison: comparison,
            evidence: AIToolsEvidence(source: source, offered: offered, catalogDate: catalogDate, comparedBy: comparedBy)
        )
    }

    private static func judge(
        version: String?,
        revision: String?,
        against offer: AIToolsCatalogOffer
    ) -> (AIToolsComparison, AIToolsComparedBy?) {
        switch offer {
        case .offers(.version(let offered), _):
            if let version {
                (order(installed: version, offered: offered), .version)
            } else if revision != nil {
                (.notComparable(.revisionAgainstVersion), nil)
            } else {
                (.noData(.installedVersionUnknown), nil)
            }
        case .offers(.revision(let offered), let source):
            if let revision, AIToolsRevision.same(revision, offered) {
                (.equal, .revision)
            } else if revision != nil {
                (.notComparable(.anotherRevision(coversWholeCatalog: source == .catalogRevision)), .revision)
            } else if version != nil {
                (.notComparable(.versionAgainstRevision), nil)
            } else {
                (.noData(.noVersionOnEitherSide), nil)
            }
        case .nothing:
            (.noData(version == nil ? .noVersionOnEitherSide : .catalogStatesNothing), nil)
        case .unavailable(let reason):
            (.noData(reason), nil)
        }
    }

    /// The same text is equal. Anything else needs two semantic versions: the parser behind
    /// `compareVersions` also puts dates and words in an order, which means nothing.
    private static func order(installed: String, offered: String) -> AIToolsComparison {
        if installed == offered { return .equal }
        let unordered = AIToolsComparison.notComparable(.versionsWithoutOrder)
        guard isSemantic(installed), isSemantic(offered) else { return unordered }
        switch compareVersions(installed, offered, scheme: .semver) {
        case .orderedAscending:
            return .newer
        case .orderedDescending:
            return .older
        case .orderedSame:
            // Precedence ignores build metadata, so two different builds are not known to be one.
            let builds = [installed, offered].compactMap { $0.split(separator: "+").dropFirst().first }
            return builds.count == 2 && builds[0] != builds[1] ? unordered : .equal
        case .unknown:
            return unordered
        }
    }

    /// SemVer 2.0.0, with `1.9` also read as `1.9.0`; a pre-release or a build needs all three numbers.
    private static func isSemantic(_ text: String) -> Bool {
        let number = "(0|[1-9][0-9]*)"
        let preRelease = "(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
        let build = "[0-9A-Za-z-]+"
        let tail = "(-\(preRelease)(\\.\(preRelease))*)?(\\+\(build)(\\.\(build))*)?"
        let pattern = "\\A\(number)\\.\(number)(\\.\(number)\(tail))?\\z"
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}
