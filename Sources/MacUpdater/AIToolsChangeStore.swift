import Foundation
import MacUpdaterCore
import Observation

/// Takes one change of a skill, a uv tool or a model from the preview through the user's consent to
/// its end.
///
/// Only `confirm()` starts a change, only from an open preview, with the very plan it shows. Nothing
/// here starts by itself or a second time.
@MainActor
@Observable
final class AIToolsChangeStore {
    struct Dependencies {
        /// A read that changes nothing.
        let finding: @Sendable (AIToolsChangeTarget) async throws -> AIToolsChangeFinding
        let run: @Sendable (
            AIToolsChangePlan, Set<AIToolsChangeConsent>, @escaping @Sendable (AIToolsChangeStep) -> Void
        ) async -> AIToolsChangeEnd
        /// Called after every run, whatever its end: the page then shows what is installed.
        let readAgain: @MainActor (AIToolsSource) -> Void
        /// Asked once something else than before is installed; gives a further sentence for the result.
        /// The sentence is built when it is shown, in the language of that moment.
        let afterChange: @Sendable (AIToolsItem) async -> (@Sendable () -> String)?
    }

    enum Phase: Equatable {
        case idle
        case preparing
        case preview(AIToolsChangePreview)
        /// Without a step it still waits for another update to end.
        case running(AIToolsChangePlan, AIToolsChangeStep?, isStopping: Bool)
        case ended(AIToolsChangeResult)
    }

    private(set) var phase = Phase.idle
    /// The preparation or the run in progress.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    private let dependencies: Dependencies

    init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var isOpen: Bool { phase != .idle }

    // MARK: - Preview

    func prepare(_ request: AIToolsChangePreview.Request) {
        guard phase == .idle else { return }
        phase = .preparing
        work = Task { [weak self, dependencies] in
            let finding = await Self.finding(for: request.target, dependencies)
            guard !Task.isCancelled else { return }
            self?.phase = .preview(AIToolsChangePreview(request: request, finding: finding))
        }
    }

    func set(_ consent: AIToolsChangeConsent, given: Bool) {
        guard case .preview(var preview) = phase else { return }
        preview.set(consent, given: given)
        phase = .preview(preview)
    }

    /// Closes the preview or the result. A run stays open until it ends; `stop()` ends it.
    func close() {
        if case .running = phase { return }
        work?.cancel()
        work = nil
        phase = .idle
    }

    /// The section was turned off: nothing may be prepared or confirmed in it. A run and its result stay.
    func sectionSwitchedOff() {
        switch phase {
        case .preparing, .preview: close()
        case .idle, .running, .ended: break
        }
    }

    private static func finding(for target: AIToolsChangeTarget, _ dependencies: Dependencies) async -> AIToolsChangeFinding {
        do {
            return try await dependencies.finding(target)
        } catch {
            // The text of an error can hold a path.
            let nsError = error as NSError
            WegaLog.warning(.app, "AI tools change could not be planned: \(nsError.domain), code \(nsError.code)")
            return .blocked(.unreadable)
        }
    }

    // MARK: - Run

    func confirm() {
        guard case .preview(let preview) = phase, let plan = preview.plan, preview.isAgreed else { return }
        phase = .running(plan, nil, isStopping: false)
        work = Task { [weak self, dependencies] in
            let (steps, continuation) = AsyncStream.makeStream(of: AIToolsChangeStep.self, bufferingPolicy: .bufferingNewest(1))
            // A task of its own, so stopping the run does not end what the screen hears.
            let shown = Task { for await step in steps { self?.show(step) } }
            let end = await dependencies.run(plan, preview.consents) { continuation.yield($0) }
            continuation.finish()
            await shown.value
            var result = AIToolsChangeResult(plan: plan, end: end)
            if result.hasChanged {
                // A stopped run may have changed the item too, and its cancelled task could read nothing.
                result.note = await Task { await dependencies.afterChange(plan.item) }.value.map(AIToolsChangeNote.init)
            }
            self?.end(with: result, on: preview.request.source)
        }
    }

    /// Ends the change where that is possible. The run stays until its end is known.
    func stop() {
        guard case .running(let plan, let step, isStopping: false) = phase else { return }
        phase = .running(plan, step, isStopping: true)
        work?.cancel()
    }

    private func show(_ step: AIToolsChangeStep) {
        guard case .running(let plan, _, let isStopping) = phase else { return }
        phase = .running(plan, step, isStopping: isStopping)
    }

    private func end(with result: AIToolsChangeResult, on source: AIToolsSource) {
        guard case .running = phase else { return }
        phase = .ended(result)
        work = nil
        dependencies.readAgain(source)
    }
}
