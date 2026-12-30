/// Whether VoiceOver hears the end of a check: only of one the user waits for. Checks also run after
/// an update and by themselves, and their end would talk over the result of that update.
struct AIToolsAwaitedEnd {
    private var isAwaited: Bool

    /// `opensEmpty`: the page was opened before Wega had anything to show on it.
    init(opensEmpty: Bool) {
        isAwaited = opensEmpty
    }

    mutating func asked() { isAwaited = true }

    /// Called at the end of every check. An open sheet has its own words, so the end stays unsaid.
    mutating func isSpoken(underSheet: Bool) -> Bool {
        defer { isAwaited = false }
        return isAwaited && !underSheet
    }
}
