package struct CaskBatchGate {
    package private(set) var isClosed = false

    package init() {}

    package mutating func observe(_ verdict: CaskValidationVerdict?) {
        switch verdict {
        case .rolledBack, .rollbackFailed, .publisherChanged, .publisherChangedAndRolledBack:
            isClosed = true
        case .healthy, .notUpgraded, .replacedByAppUpdater, nil:
            break
        }
    }
}
