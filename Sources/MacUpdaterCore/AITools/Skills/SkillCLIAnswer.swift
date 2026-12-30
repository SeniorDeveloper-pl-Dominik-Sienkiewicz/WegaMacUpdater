import Foundation

/// What `skills check` and `skills update` answer with `--json` about one named skill. The exit code
/// of a check says 1 both for an update and for a failure, so it plays no part.
struct SkillCLIAnswer: Decodable {
    let status: String
    let hash: String?
    let latestHash: String?
    let reason: String?

    private let name: String?
    private let scope: String?

    /// `nil` unless the answer is about this one skill of the user's own scope and nothing else.
    init?(_ output: String, about name: String) {
        guard let answers = try? JSONDecoder().decode([SkillCLIAnswer].self, from: Data(output.utf8)),
              answers.count == 1, answers[0].name == name, answers[0].scope == "global" else { return nil }
        self = answers[0]
    }
}
