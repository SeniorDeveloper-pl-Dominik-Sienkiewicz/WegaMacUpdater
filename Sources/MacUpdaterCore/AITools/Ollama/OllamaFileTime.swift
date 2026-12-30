import Foundation

/// The modification time of a file to the nanosecond, which `Date` cannot hold.
public struct OllamaFileTime: Equatable, Sendable {
    let seconds: Int
    let nanoseconds: Int

    init(seconds: Int, nanoseconds: Int) {
        self.seconds = seconds
        self.nanoseconds = nanoseconds
    }

    /// The text Go writes for a time: RFC 3339 with up to nine digits of a fraction of a second.
    init?(_ text: String) {
        guard let parts = text.wholeMatch(of: /([0-9T:-]{19})(?:\.([0-9]{1,9}))?(Z|[+-][0-9]{2}:[0-9]{2})/),
              let whole = ISO8601DateFormatter().date(from: "\(parts.1)\(parts.3)"),
              let fraction = Int((parts.2 ?? "").padding(toLength: 9, withPad: "0", startingAt: 0)) else { return nil }
        self.init(seconds: Int(whole.timeIntervalSince1970), nanoseconds: fraction)
    }

    /// Of the file itself; a link is not followed.
    init?(ofFileAt path: String) {
        var status = stat()
        guard lstat(path, &status) == 0 else { return nil }
        self.init(seconds: status.st_mtimespec.tv_sec, nanoseconds: status.st_mtimespec.tv_nsec)
    }
}
