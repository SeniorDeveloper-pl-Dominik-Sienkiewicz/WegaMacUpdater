import Foundation
import MacUpdaterCore
import Observation

/// Takes chosen plugins of Claude Code from the preview through the user's consent to the queue.
///
/// Only `confirm()` reaches the queue, and only from an open preview, with the very plans it shows.
/// Nothing here starts by itself.
@MainActor
@Observable
final class AIToolsUpdateStore {
    struct Dependencies {
        let planning: any AIToolsUpdatePlanning
        let admission: any AIToolsAdmitting
        let queue: any AIToolsUpdateQueueing
        /// Called after every run, whatever its end: the list then shows what is installed.
        let readPluginsAgain: @MainActor () -> Void
        /// The words behind an update, `nil` when they cannot be had.
        var readText: @Sendable (AIToolsOperationPlan) async -> AIToolsPreviewText? = { _ in nil }
    }

    enum Phase: Equatable {
        case idle
        case preparing
        case preview(AIToolsUpdatePreview)
        case running([AIToolsQueueItem], isStopping: Bool)
        case ended([AIToolsQueueItem], wasStopped: Bool)
    }

    private(set) var phase = Phase.idle {
        didSet {
            if case .preview = phase { return }
            dropTexts()
        }
    }
    /// The words behind the updates of the open preview, by plugin, once a part was opened.
    private(set) var texts: [AIToolsPluginIdentity: AIToolsPreviewTextState] = [:]
    @ObservationIgnored private(set) var textReads: [AIToolsPluginIdentity: Task<Void, Never>] = [:]
    private var openParts: [AIToolsPluginIdentity: Set<AIToolsPreviewPart>] = [:]
    /// Ticked in the list for „Aktualizuj wybrane”.
    private(set) var selection: Set<AIToolsPluginIdentity> = []
    /// The preparation or the run in progress.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    private let dependencies: Dependencies

    init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var isOpen: Bool { phase != .idle }

    func select(_ plugin: AIToolsPluginIdentity, _ isSelected: Bool) {
        if isSelected { selection.insert(plugin) } else { selection.remove(plugin) }
    }

    // MARK: - Preview

    /// Reads the plugins anew and opens the preview. Several plugins make a batch, which takes none
    /// whose changes could not all be compared.
    func prepare(_ plugins: [AIToolsPluginIdentity]) {
        guard phase == .idle, !plugins.isEmpty else { return }
        phase = .preparing
        work = Task { [weak self, dependencies] in
            var entries: [AIToolsUpdatePreview.Entry] = []
            for plugin in plugins {
                guard !Task.isCancelled else { return }
                let finding = await Self.finding(for: plugin, isAlone: plugins.count == 1, dependencies)
                entries.append(.init(plugin: plugin, finding: finding))
            }
            guard !Task.isCancelled else { return }
            self?.phase = .preview(AIToolsUpdatePreview(entries: entries))
        }
    }

    /// From the preview of several plugins to the preview of the one it left out.
    func previewAlone(_ plugin: AIToolsPluginIdentity) {
        guard case .preview = phase else { return }
        close()
        prepare([plugin])
    }

    func set(_ point: AIToolsConsentPoint, for plan: AIToolsOperationPlan, given: Bool) {
        guard case .preview(var preview) = phase else { return }
        preview.set(point, for: plan, given: given)
        phase = .preview(preview)
    }

    /// Closes the preview or the result. A run stays open until it ends; `stop()` ends it.
    func close() {
        if case .running = phase { return }
        work?.cancel()
        work = nil
        phase = .idle
    }

    /// The section was turned off: a preview would go on reading plugins. A run and its result stay.
    func sectionSwitchedOff() {
        switch phase {
        case .preparing, .preview: close()
        case .idle, .running, .ended: break
        }
    }

    private static func finding(
        for plugin: AIToolsPluginIdentity, isAlone: Bool, _ dependencies: Dependencies
    ) async -> AIToolsUpdatePreview.Finding {
        do {
            guard let plan = try await dependencies.planning.plan(for: plugin) else { return .nothingToUpdate }
            let admission = await dependencies.admission.admission(of: plan, consent: nil)
            return .init(plan, admission: admission, isAlone: isAlone)
        } catch {
            // The text of an error can hold a path.
            let nsError = error as NSError
            WegaLog.warning(.app, "Claude Code plugin update could not be planned: \(nsError.domain), code \(nsError.code)")
            return .unreadable
        }
    }

    // MARK: - Texts

    func isOpen(_ part: AIToolsPreviewPart, of plugin: AIToolsPluginIdentity) -> Bool {
        openParts[plugin]?.contains(part) == true
    }

    /// Opening a part of a plan the preview shows reads its text, once. Neither the preview nor the
    /// consents depend on the answer.
    func show(_ part: AIToolsPreviewPart, of plan: AIToolsOperationPlan, isOpen: Bool) {
        guard case .preview(let preview) = phase, preview.plans.contains(plan) else { return }
        let plugin = plan.identity
        guard isOpen else {
            openParts[plugin]?.remove(part)
            return
        }
        openParts[plugin, default: []].insert(part)
        guard texts[plugin] == nil else { return }
        texts[plugin] = .reading
        textReads[plugin] = Task { [weak self, dependencies] in
            let text = await dependencies.readText(plan)
            // Cancelled when the preview closed; the answer belongs to nothing shown now.
            guard !Task.isCancelled else { return }
            self?.texts[plugin] = text.map(AIToolsPreviewTextState.read) ?? .unavailable
        }
    }

    private func dropTexts() {
        textReads.values.forEach { $0.cancel() }
        textReads = [:]
        texts = [:]
        openParts = [:]
    }

    // MARK: - Run

    func confirm() {
        guard case .preview(let preview) = phase, preview.isAgreed else { return }
        let plans = preview.plans
        let consents = preview.consents
        selection.subtract(plans.map(\.identity))
        phase = .running(plans.map { AIToolsQueueItem(plan: $0, state: .waiting) }, isStopping: false)
        work = Task { [weak self, dependencies] in
            let (updates, continuation) = AsyncStream.makeStream(
                of: [AIToolsQueueItem].self, bufferingPolicy: .bufferingNewest(1)
            )
            // A task of its own, so stopping the run does not end what the screen hears.
            let shown = Task { for await items in updates { self?.show(items) } }
            let items = await dependencies.queue.run(plans, consents: consents) { continuation.yield($0) }
            continuation.finish()
            await shown.value
            self?.end(with: items)
        }
    }

    /// Stops the running update and starts no further one. The run ends once the queue has answered.
    func stop() {
        guard case .running(let items, isStopping: false) = phase else { return }
        phase = .running(items, isStopping: true)
        work?.cancel()
    }

    private func show(_ items: [AIToolsQueueItem]) {
        guard case .running(_, let isStopping) = phase else { return }
        phase = .running(items, isStopping: isStopping)
    }

    private func end(with items: [AIToolsQueueItem]) {
        guard case .running(_, let isStopping) = phase else { return }
        phase = .ended(items, wasStopped: isStopping)
        work = nil
        dependencies.readPluginsAgain()
    }
}
