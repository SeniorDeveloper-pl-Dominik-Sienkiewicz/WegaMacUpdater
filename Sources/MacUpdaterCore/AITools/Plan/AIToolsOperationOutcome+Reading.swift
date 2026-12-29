extension AIToolsOperationOutcome {
    /// The version and the revision one side of an update is known by.
    struct Facts {
        let version: String?
        let revision: String?

        init(version: String?, revision: String?) {
            self.version = version
            self.revision = revision
        }

        init(_ installed: AIToolsInstalledFacts) {
            self.init(version: installed.version, revision: installed.revision)
        }

        init(_ candidate: AIToolsFact) {
            switch candidate {
            case .version(let version): self.init(version: version, revision: nil)
            case .revision(let revision): self.init(version: nil, revision: revision)
            }
        }

        /// `nil` when `now` and these facts have nothing in common to compare.
        fileprivate func match(_ now: AIToolsInstalledFacts) -> Bool? {
            var checks: [Bool] = []
            if let version, let installed = now.version { checks.append(version == installed) }
            if let revision, let installed = now.revision { checks.append(AIToolsRevision.same(revision, installed)) }
            return checks.isEmpty ? nil : checks.allSatisfy { $0 }
        }
    }

    /// What a read made after an update proves; `now` is `nil` when the read failed. How the command
    /// ended and what the catalog offers play no part, so this never gives `failed`.
    static func proven(by now: AIToolsInstalledFacts?, previous: Facts, candidate: Facts) -> Self {
        guard let now, let isCandidate = candidate.match(now) else { return .unconfirmed }
        if isCandidate { return .updated }
        return switch previous.match(now) {
        case true?: .unchanged
        case false?: .otherTarget
        case nil: .unconfirmed
        }
    }
}
