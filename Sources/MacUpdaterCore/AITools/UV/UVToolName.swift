/// The normalised name of a Python package, the only form that enters an address, an argument or a path.
struct UVToolName: Equatable, Sendable {
    private static let lengthLimit = 100

    let text: String

    /// `nil` for a name in any other form than the one uv calls a tool's folder by.
    init?(_ text: String) {
        guard text.utf8.count <= Self.lengthLimit, text.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil else { return nil }
        self.text = text
    }

    init?(normalising text: some StringProtocol) {
        self.init(text.split { "-_.".contains($0) }.joined(separator: "-").lowercased())
    }
}
