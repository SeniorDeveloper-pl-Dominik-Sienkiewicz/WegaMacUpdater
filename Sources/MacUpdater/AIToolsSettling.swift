/// The one settling, for the whole launch, of what an earlier launch left unfinished. While „Narzędzia AI”
/// is switched off no tool is read, so it then waits until the section is switched on.
@MainActor
final class AIToolsSettling {
    private let settle: @MainActor () async -> Void
    private let removeOldCopies: @MainActor () async -> Void
    private var hasSettled = false
    private var work: Task<Void, Never>?

    init(settle: @escaping @MainActor () async -> Void, removeOldCopies: @escaping @MainActor () async -> Void) {
        self.settle = settle
        self.removeOldCopies = removeOldCopies
    }

    /// Wega's own old copies go also while the section is switched off.
    func start(isSwitchedOff: Bool) {
        guard work == nil else { return }
        guard isSwitchedOff else { return settleOnce() }
        work = Task { [removeOldCopies] in await removeOldCopies() }
    }

    func switchedOn() { settleOnce() }

    /// A new change waits here, so that it does not meet an operation still left open.
    func wait() async { await work?.value }

    private func settleOnce() {
        guard !hasSettled else { return }
        hasSettled = true
        let earlier = work
        work = Task { [settle] in
            await earlier?.value
            await settle()
        }
    }
}
