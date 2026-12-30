import Foundation

/// A public version of a Python package, ordered as Python orders them (PEP 440). A local version,
/// such as `1.0+cpu`, is never on PyPI and is not read.
struct UVToolVersion: Comparable, Sendable {
    /// The normalised spelling, so that two sources of one version give one text.
    let text: String
    let release: [Int]
    let isStable: Bool
    private let epoch: Int
    /// The places of the pre-release, the post-release and the development release, in this order.
    private let suffix: [Int]

    init?(_ raw: some StringProtocol) {
        let form = /v?(?:([0-9]+)!)?([0-9]+(?:\.[0-9]+)*)(?:[-_.]?(alpha|beta|preview|pre|a|b|c|rc)[-_.]?([0-9]*))?(?:-([0-9]+)|[-_.]?(?:post|rev|r)[-_.]?([0-9]*))?(?:[-_.]?dev[-_.]?([0-9]*))?/
        guard let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().wholeMatch(of: form)?.output,
              let epoch = Self.number(parts.1 ?? "") else { return nil }
        let release = parts.2.split(separator: ".").compactMap { Int($0) }
        guard release.count == parts.2.split(separator: ".").count else { return nil }

        var text = (epoch == 0 ? "" : "\(epoch)!") + release.map(String.init).joined(separator: ".")
        var pre: [Int]?
        if let phase = parts.3 {
            guard let number = Self.number(parts.4 ?? "") else { return nil }
            let (rank, label) = switch phase {
            case "a", "alpha": (1, "a")
            case "b", "beta": (2, "b")
            default: (3, "rc")
            }
            pre = [rank, number]
            text += "\(label)\(number)"
        }
        var post: Int?
        if let digits = parts.5 ?? parts.6 {
            guard let number = Self.number(digits) else { return nil }
            post = number
            text += ".post\(number)"
        }
        var development: Int?
        if let digits = parts.7 {
            guard let number = Self.number(digits) else { return nil }
            development = number
            text += ".dev\(number)"
        }

        self.text = text
        self.release = release
        self.epoch = epoch
        isStable = pre == nil && development == nil
        let isBareDevelopment = development != nil && post == nil
        suffix = (pre ?? [isBareDevelopment ? 0 : 4, 0]) + [post ?? -1, development ?? .max]
    }

    static func == (left: Self, right: Self) -> Bool {
        left.epoch == right.epoch && left.significant == right.significant && left.suffix == right.suffix
    }

    static func < (left: Self, right: Self) -> Bool {
        if left.epoch != right.epoch { return left.epoch < right.epoch }
        if left.significant != right.significant { return left.significant.lexicographicallyPrecedes(right.significant) }
        return left.suffix.lexicographicallyPrecedes(right.suffix)
    }

    /// `1.0` and `1` are one release.
    private var significant: [Int] {
        Array(release.prefix((release.lastIndex { $0 != 0 } ?? -1) + 1))
    }

    /// A left out number is zero.
    private static func number(_ digits: Substring) -> Int? {
        digits.isEmpty ? 0 : Int(digits)
    }
}
