import Dispatch
import MacUpdaterCore
import Synchronization

/// Answers at once with what the last look found and looks again away from the caller, so a folder
/// on a disk that does not answer cannot freeze the window.
///
/// Only the first look makes the caller wait: without it the first frame could not tell whether the
/// section is visible. One further look runs at a time, and `onChange` reports a new answer.
final class AIToolsBackgroundProbe: AIToolsProbing {
    private struct State {
        var answer: AIToolsProbe?
        var isLooking = false
    }

    private let state = Mutex(State())
    private let wrapped: any AIToolsProbing
    private let onChange: @Sendable () -> Void

    init(_ wrapped: any AIToolsProbing, onChange: @escaping @Sendable () -> Void) {
        self.wrapped = wrapped
        self.onChange = onChange
    }

    func probe() -> AIToolsProbe {
        let (last, mustLook) = state.withLock { state -> (AIToolsProbe?, Bool) in
            guard let answer = state.answer else { return (nil, false) }
            let mustLook = !state.isLooking
            state.isLooking = true
            return (answer, mustLook)
        }
        guard let last else {
            let first = wrapped.probe()
            state.withLock { $0.answer = first }
            return first
        }
        if mustLook {
            // Not a task: a look that never returns must not hold a thread of the concurrency pool.
            DispatchQueue.global(qos: .userInitiated).async { self.look() }
        }
        return last
    }

    private func look() {
        let fresh = wrapped.probe()
        let changed = state.withLock { state in
            let changed = state.answer != fresh
            state.answer = fresh
            state.isLooking = false
            return changed
        }
        if changed { onChange() }
    }
}
