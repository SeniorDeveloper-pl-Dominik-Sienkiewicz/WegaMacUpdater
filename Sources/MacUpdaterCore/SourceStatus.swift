import Foundation

/// A zero count is meaningful only if the corresponding source answered.
public enum SourceStatus: Equatable, Sendable {
    case unknown
    case skipped
    case missingTool
    case failed
    case refreshed
    case answered(Int)

    public static func prefersPublishedResult(_ published: Date?, over window: Date?) -> Bool {
        guard let published else { return false }
        return window.map { published >= $0 } ?? true
    }

    public static func needsAttention(_ reports: ScanSourceReports, scanComplete: Bool) -> Bool {
        !scanComplete || !reports.isComplete
    }

    public static func list(_ report: ScanSourceReport?, count: Int?) -> Self {
        classify(report, absent: .unknown, success: count.map(Self.answered) ?? .unknown)
    }

    public static func catalog(in reports: ScanSourceReports) -> Self {
        classify(reports.brewMetadata, absent: reports.brew == nil ? .unknown : .skipped, success: .refreshed)
    }

    private static func classify(_ report: ScanSourceReport?, absent: Self, success: Self) -> Self {
        switch report?.outcome {
        case nil: absent
        case .notInstalled: .missingTool
        case .failed: .failed
        case .succeeded: success
        }
    }
}
