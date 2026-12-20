package enum UpdateGuidance {
    case inspectLog, rescan, manualRestore, verifyPublisher, keepPrevious

    package static func forVerdict(_ verdict: ItemUpdateVerdict) -> Self? {
        switch verdict {
        case .succeeded: nil
        case .publisherChanged, .publisherChangedAndRolledBack, .publisherMismatchBeforeUpgrade,
             .executionFailedWithPublisherChange, .executionFailedAfterPublisherRollback: .verifyPublisher
        case .notVerified, .stillOutdated: .rescan
        case .rolledBack, .executionFailedAfterRollback: .keepPrevious
        case .executionFailed: .inspectLog
        case .rollbackFailed: .manualRestore
        }
    }
}
