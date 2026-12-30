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

        init(_ state: AIToolsChangeState) {
            self.init(version: state.version, revision: state.revision)
        }

        init(_ candidate: AIToolsFact) {
            switch candidate {
            case .version(let version): self.init(version: version, revision: nil)
            case .revision(let revision): self.init(version: nil, revision: revision)
            }
        }

        /// `nil` when `now` and these facts have nothing in common to compare.
        fileprivate func match(_ now: Facts) -> Bool? {
            var checks: [Bool] = []
            if let version, let installed = now.version { checks.append(version == installed) }
            if let revision, let installed = now.revision { checks.append(AIToolsRevision.same(revision, installed)) }
            return checks.isEmpty ? nil : checks.allSatisfy { $0 }
        }
    }

    /// What a read made after an update proves; `now` is `nil` when the read failed. How the command
    /// ended and what the catalog offers play no part, so this never gives `failed`.
    static func proven(by now: AIToolsInstalledFacts?, previous: Facts, candidate: Facts) -> Self {
        proven(by: now.map(Facts.init), previous: previous, candidate: candidate)
    }

    /// The same for a change of a skill, a uv tool or a model. Without a candidate nobody could tell in
    /// advance what comes, so anything but the previous state is the update.
    static func proven(
        by now: AIToolsChangeState?, previous: AIToolsChangeState, candidate: AIToolsChangeState?
    ) -> Self {
        if let candidate { return proven(by: now.map(Facts.init), previous: Facts(previous), candidate: Facts(candidate)) }
        guard let now, let isPrevious = Facts(previous).match(Facts(now)) else { return .unconfirmed }
        return isPrevious ? .unchanged : .updated
    }

    /// The same for an undo. Of what a broken update left, nobody can name the version, so there the
    /// state found again is the one it was.
    static func provenUndo(
        by now: AIToolsChangeState?, previous: AIToolsChangeState, candidate: AIToolsChangeState?
    ) -> Self {
        let outcome = proven(by: now, previous: previous, candidate: candidate)
        return outcome == .unconfirmed && now == previous ? .unchanged : outcome
    }

    /// Whether something else than before may be installed after this outcome.
    var mayHaveChanged: Bool {
        switch self {
        case .updated, .otherTarget, .unconfirmed: true
        case .unchanged, .failed: false
        }
    }

    private static func proven(by now: Facts?, previous: Facts, candidate: Facts) -> Self {
        guard let now, let isCandidate = candidate.match(now) else { return .unconfirmed }
        if isCandidate { return .updated }
        return switch previous.match(now) {
        case true?: .unchanged
        case false?: .otherTarget
        case nil: .unconfirmed
        }
    }
}
