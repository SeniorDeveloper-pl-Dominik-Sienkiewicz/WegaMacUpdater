import Foundation

/// One update of an AI tool, as saved. It holds no path, argument, address or command output.
public struct AIToolsOperationRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// ``AIToolsItem/key``.
    public let item: String
    /// `nil` when not known, or when the text did not have the form of a version.
    public let previousVersion: String?
    public let previousRevision: String?
    public let candidateVersion: String?
    public let candidateRevision: String?
    public let startedAt: Date
    public fileprivate(set) var finishedAt: Date?
    /// `nil` while nobody has told how the operation ended.
    public fileprivate(set) var outcome: AIToolsOperationOutcome?
    /// Whether nobody could tell in advance what comes, so that any other state counts as updated.
    public let takesAnyChange: Bool?
    /// How far the operation got; `nil` in a file from before phases were saved.
    public fileprivate(set) var phase: AIToolsOperationPhase?
    /// The operation this one takes back. It may already be gone from the file.
    public let undoes: UUID?

    fileprivate init(id: UUID, item: AIToolsItem, plan: AIToolsOperationPlan, startedAt: Date) {
        self.id = id
        self.item = item.key
        previousVersion = Self.versionLabel(plan.installed.version)
        previousRevision = plan.installed.revision
        switch plan.candidate {
        case .version(let version):
            candidateVersion = Self.versionLabel(version)
            candidateRevision = nil
        case .revision(let revision):
            candidateVersion = nil
            candidateRevision = AIToolsRevision.hasForm(revision) ? revision : nil
        }
        self.startedAt = startedAt
        takesAnyChange = nil
        phase = .running
        undoes = nil
    }

    fileprivate init(id: UUID, change plan: AIToolsChangePlan, startedAt: Date) {
        self.id = id
        item = plan.item.key
        previousVersion = plan.installed.version
        previousRevision = plan.installed.revision
        candidateVersion = plan.candidate?.version
        candidateRevision = plan.candidate?.revision
        self.startedAt = startedAt
        takesAnyChange = plan.candidate == nil ? true : nil
        phase = .planned
        undoes = if case .undo(let operation) = plan.target { operation } else { nil }
    }

    /// What a read made after the operation proves; `nil` stands for a read that failed. A command's
    /// exit code and the catalog's offer play no part.
    public func outcome(after now: AIToolsInstalledFacts?) -> AIToolsOperationOutcome {
        .proven(
            by: now,
            previous: .init(version: previousVersion, revision: previousRevision),
            candidate: .init(version: candidateVersion, revision: candidateRevision)
        )
    }

    /// The same for a change of a skill, a uv tool or a model.
    public func outcome(after now: AIToolsChangeState?) -> AIToolsOperationOutcome {
        let previous = AIToolsChangeState(version: previousVersion, revision: previousRevision)
        let candidate = takesAnyChange == true
            ? nil : AIToolsChangeState(version: candidateVersion, revision: candidateRevision)
        return undoes == nil
            ? .proven(by: now, previous: previous, candidate: candidate)
            : .provenUndo(by: now, previous: previous, candidate: candidate)
    }

    /// Whether the command may have been started. A file from before phases were saved does not tell.
    var mayHaveStarted: Bool { phase != .planned && phase != .copyMade }

    /// How a change that nobody saw end is settled by what is installed now.
    func outcome(settledBy now: AIToolsChangeState?) -> AIToolsOperationOutcome {
        guard mayHaveStarted else { return .unchanged }
        let outcome = outcome(after: now)
        guard outcome == .unchanged else { return outcome }
        return switch changedItem {
        // Only the state of a skill covers its whole content. uv may have replaced dependencies alone,
        // and the Ollama server may finish later.
        case .skill: .unchanged
        default: .unconfirmed
        }
    }

    /// Another program wrote the text, so an address, a path or a sentence in it is not saved.
    static func versionLabel(_ text: String?) -> String? {
        guard let text, text.utf8.count <= 96, text.wholeMatch(of: /[0-9A-Za-z][0-9A-Za-z.,+_~-]*/) != nil else { return nil }
        return text
    }
}

/// The last step an operation is known to have begun. The raw value is saved, so it never changes.
public enum AIToolsOperationPhase: String, CaseIterable, Equatable, Sendable, Codable {
    case planned
    /// What was installed is copied aside; nothing is replaced yet.
    case copyMade
    /// Saved before the command starts, so from here on the plugin may have changed.
    case running
    /// The command ended and a read of what is installed is due.
    case verifying
    /// A later operation brought back what was installed before this one.
    case undone
}

public enum AIToolsOperationJournalError: Error, CaseIterable, Equatable, Sendable {
    /// The file is damaged or of another version. It is left as it is.
    case unreadable
    case notSaved
    /// The plugin's name, catalog or scope is a text that could hold a path or an address.
    case itemNotAccepted
    /// An earlier operation on the same item has no outcome. Read what is installed and call `settle`.
    case earlierAttemptOpen
    /// No such operation waits for this call.
    case notOpen
}

/// Keeps the operations on AI tools in a file of its own, beside `update-history.json`.
///
/// Make one per file: it alone knows which open operations still run and which a crash left behind.
public actor AIToolsOperationJournal: AIToolsOperationJournaling {
    public static let schemaVersion = 1
    public static let fileName = "ai-tools-operations.json"
    /// A batch saves one operation for each plugin, so this holds several rounds over a large profile.
    /// Operations without an outcome are kept above this number.
    public static let capacity = 200

    /// Posted after the journal of the app changed.
    public static let didChange = Notification.Name("Wega.AIToolsOperationJournal.didChange")

    private let storage: any UpdateJournalStorage
    private(set) var running: Set<UUID> = []

    public init(storage: any UpdateJournalStorage) {
        self.storage = storage
    }

    public init(fileURL: URL = AIToolsOperationJournal.defaultFileURL) {
        self.init(storage: FileUpdateJournalStorage(fileURL: fileURL))
    }

    public static var defaultFileURL: URL {
        UpdateRunJournal.defaultFileURL.deletingLastPathComponent().appendingPathComponent(fileName)
    }

    /// Oldest first.
    public func operations() throws -> [AIToolsOperationRecord] {
        try load()
    }

    /// What an earlier run of Wega started and never finished. Each needs a read and `settle`.
    public func interrupted() throws -> [AIToolsOperationRecord] {
        try load().filter { $0.outcome == nil && !running.contains($0.id) }
    }

    public func start(_ plan: AIToolsOperationPlan, at time: Date) throws -> UUID {
        try start(AIToolsOperationRecord(id: UUID(), item: try Self.item(of: plan), plan: plan, startedAt: time))
    }

    /// Saves the change as planned. `advance` has to save `running` before anything is replaced.
    public func start(_ plan: AIToolsChangePlan, at time: Date) throws -> UUID {
        guard Self.isAccepted(plan.item) else { throw AIToolsOperationJournalError.itemNotAccepted }
        return try start(AIToolsOperationRecord(id: UUID(), change: plan, startedAt: time))
    }

    /// Returns only once the phase is saved. When it throws, the next step must not begin.
    public func advance(_ operation: UUID, to phase: AIToolsOperationPhase) throws {
        guard running.contains(operation) else { throw AIToolsOperationJournalError.notOpen }
        try change(operation) { $0.phase = phase }
    }

    /// Records that a later operation brought back what was there before this one.
    public func markUndone(_ operation: UUID) throws {
        try change(operation) { $0.phase = .undone }
    }

    private func start(_ record: AIToolsOperationRecord) throws -> UUID {
        var records = try load()
        guard !records.contains(where: { $0.item == record.item && $0.outcome == nil }) else {
            throw AIToolsOperationJournalError.earlierAttemptOpen
        }
        records.append(record)
        try save(records, operation: record.id)
        running.insert(record.id)
        notifyChange()
        return record.id
    }

    /// When the outcome cannot be saved, the operation counts as interrupted from then on.
    public func finish(_ operation: UUID, as outcome: AIToolsOperationOutcome, at time: Date) throws {
        guard running.remove(operation) != nil else { throw AIToolsOperationJournalError.notOpen }
        try close(operation, at: time) { _ in outcome }
    }

    /// Ends an interrupted operation by what is installed now, `nil` when that read failed.
    @discardableResult
    public func settle(
        _ operation: UUID, reading now: AIToolsInstalledFacts?, at time: Date
    ) throws -> AIToolsOperationOutcome {
        guard !running.contains(operation) else { throw AIToolsOperationJournalError.notOpen }
        return try close(operation, at: time) { $0.outcome(after: now) }
    }

    @discardableResult
    public func settle(
        _ operation: UUID, state now: AIToolsChangeState?, at time: Date
    ) throws -> AIToolsOperationOutcome {
        guard !running.contains(operation) else { throw AIToolsOperationJournalError.notOpen }
        return try close(operation, at: time) { $0.outcome(settledBy: now) }
    }

    private func change(_ operation: UUID, _ edit: (inout AIToolsOperationRecord) -> Void) throws {
        var records = try load()
        guard let index = records.firstIndex(where: { $0.id == operation }) else {
            throw AIToolsOperationJournalError.notOpen
        }
        edit(&records[index])
        try save(records, operation: operation)
        notifyChange()
    }

    @discardableResult
    private func close(
        _ operation: UUID, at time: Date, as outcome: (AIToolsOperationRecord) -> AIToolsOperationOutcome
    ) throws -> AIToolsOperationOutcome {
        // An outcome that could not be saved changes the history too: the operation no longer runs.
        defer { notifyChange() }
        var records = try load()
        guard let index = records.firstIndex(where: { $0.id == operation && $0.outcome == nil }) else {
            throw AIToolsOperationJournalError.notOpen
        }
        let result = outcome(records[index])
        records[index].outcome = result
        records[index].finishedAt = time
        try save(records, operation: operation)
        return result
    }

    private func notifyChange() {
        guard let file = storage as? FileUpdateJournalStorage, file.fileURL == Self.defaultFileURL else { return }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private static func isAccepted(_ item: AIToolsItem) -> Bool {
        switch item {
        case .skill(let name, _), .uvTool(let name), .geminiExtension(let name): AIToolsCatalogName.isAccepted(name)
        case .model(let name):
            name.utf8.count <= 200 && name.wholeMatch(of: /[0-9A-Za-z][0-9A-Za-z._:\/-]*/) != nil && !name.contains("//")
        case .plugin, .agentCLI, .mcpServer, .editorExtension: false
        }
    }

    private static func item(of plan: AIToolsOperationPlan) throws -> AIToolsItem {
        let identity = plan.identity
        if case .other = identity.scope { throw AIToolsOperationJournalError.itemNotAccepted }
        guard AIToolsCatalogName.isAccepted(identity.name), AIToolsCatalogName.isAccepted(identity.catalog) else {
            throw AIToolsOperationJournalError.itemNotAccepted
        }
        return switch plan.method {
        case .claudeCode: .plugin(identity, of: .claudeCode)
        }
    }

    private func load() throws -> [AIToolsOperationRecord] {
        do {
            guard let data = try storage.readHistoryData() else { return [] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let file = try decoder.decode(File.self, from: data)
            guard file.schemaVersion == Self.schemaVersion else { throw AIToolsOperationJournalError.unreadable }
            return file.operations
        } catch {
            WegaLog.error(.app, "AI tools operation journal could not be read: \(Self.kind(of: error))")
            throw AIToolsOperationJournalError.unreadable
        }
    }

    private func save(_ records: [AIToolsOperationRecord], operation: UUID) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try storage.write(encoder.encode(File(schemaVersion: Self.schemaVersion, operations: Self.trimmed(records))))
        } catch {
            WegaLog.error(.app, "AI tools operation \(operation) could not be saved: \(Self.kind(of: error))")
            throw AIToolsOperationJournalError.notSaved
        }
    }

    private static func trimmed(_ records: [AIToolsOperationRecord]) -> [AIToolsOperationRecord] {
        var excess = records.count - capacity
        return records.filter { record in
            guard excess > 0, record.outcome != nil else { return true }
            excess -= 1
            return false
        }
    }

    /// The text of an error can hold a path.
    private static func kind(of error: any Error) -> String {
        let nsError = error as NSError
        return "\(nsError.domain), code \(nsError.code)"
    }

    private struct File: Codable {
        let schemaVersion: Int
        let operations: [AIToolsOperationRecord]
    }
}
