import Foundation

package enum UpdateRisk {
    case unknown, high, limited, lower

    package static func assess(_ publisher: TeamIDAudit?, _ valid: Bool?, _ checksum: CaskChecksumSignal,
                               _ protection: RollbackProtection.Verdict?) -> Self {
        if case .changed = publisher { return .high }
        if valid == false || checksum == .absent { return .high }
        if case .unprotected = protection { return .limited }
        guard valid == true, checksum == .present, protection == .protected,
              case .unchanged(let teamID) = publisher, teamID?.isEmpty == false else { return .unknown }
        return .lower
    }
}
