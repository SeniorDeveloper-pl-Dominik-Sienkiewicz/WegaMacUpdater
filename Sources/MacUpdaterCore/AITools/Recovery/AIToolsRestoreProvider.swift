import Darwin
import Foundation

/// Whether an update of a skill can be taken back right now.
public struct AIToolsUndoOffer: Equatable, Sendable {
    public let operation: UUID
    /// `nil` when undo is offered, otherwise why it is not.
    public let block: AIToolsChangeBlock?
}

/// Takes the update of a skill back by its private copy. It never overwrites what was edited later.
///
/// An installed skill is told by the hash of its folder in the lock, as for the update it takes back.
public struct AIToolsRestoreProvider: AIToolsChangeProviding {
    private let copies: AIToolsRecoveryCopies
    private let history: any AIToolsOperationHistoryReading
    private let home: URL
    private let swap: AIToolsRestoreSwap

    public init(copies: AIToolsRecoveryCopies, history: any AIToolsOperationHistoryReading, home: URL) {
        self.init(copies: copies, history: history, home: home, exchange: AIToolsRestoreSwap.system)
    }

    init(
        copies: AIToolsRecoveryCopies, history: any AIToolsOperationHistoryReading, home: URL,
        exchange: @escaping AIToolsRestoreSwap.Exchange
    ) {
        self.copies = copies
        self.history = history
        self.home = home
        swap = AIToolsRestoreSwap(exchange: exchange)
    }

    public func finding(for target: AIToolsChangeTarget) async throws -> AIToolsChangeFinding {
        guard case .undo(let operation) = target else { return .blocked(.notSupported) }
        guard case .loaded(let entries) = await history.history() else { return .blocked(.unreadable) }
        let finding = await finding(for: operation, among: entries.map(\.record))
        try Task.checkCancellation()
        return finding
    }

    /// One for each update of the item that may have changed it and was not taken back yet, oldest first.
    /// For the screens; it reads only.
    public func undoOffers(for item: AIToolsItem) async -> [AIToolsUndoOffer] {
        guard case .loaded(let entries) = await history.history() else { return [] }
        let records = entries.map(\.record)
        var offers: [AIToolsUndoOffer] = []
        for record in records where record.item == item.key && Self.isUndoable(record) {
            let block: AIToolsChangeBlock? = switch await finding(for: record.id, among: records) {
            case .ready: nil
            case .blocked(let block): block
            case .nothingToUpdate: .copyGone
            }
            offers.append(AIToolsUndoOffer(operation: record.id, block: block))
        }
        return offers
    }

    /// The skills with an update that may be taken back, also those that are no longer in their folder.
    public func undoableSkills() async -> [AIToolsItem] {
        guard case .loaded(let entries) = await history.history() else { return [] }
        var items: [AIToolsItem] = []
        for record in entries.map(\.record) where Self.isUndoable(record) {
            if let item = record.changedItem, !items.contains(item) { items.append(item) }
        }
        return items
    }

    public func perform(
        _ plan: AIToolsChangePlan, operation: UUID, progress: @escaping @Sendable (AIToolsTransferProgress) -> Void
    ) async -> AIToolsChangeCommandEnd {
        guard case .undo(let earlier) = plan.target, plan.method == .restore else { return .couldNotStart }
        do {
            let found = try await examine(earlier)
            guard found.evidence == plan.evidence else { throw AIToolsChangeBlock.editedLater }
            guard !Task.isCancelled else { return .stopped }
            try swap.putBack(found.copy, over: found.installed)
            return .done
        } catch {
            guard !Task.isCancelled else { return .stopped }
            AIToolsRecoveryCopies.logFailure("undo did not go through", error, operation: operation)
            return .failed
        }
    }

    public func state(after plan: AIToolsChangePlan) async throws -> AIToolsChangeState? {
        guard case .undo(let earlier) = plan.target else { return nil }
        let copy = try await copies.record(of: earlier)
        let installed = try AIToolsRecoveryInstall(copy.manifest.material, upTo: .max)
        guard installed.lock.restFingerprint == plan.evidence.last else { return nil }
        if installed.holds(copy.manifest) { return plan.candidate }
        return installed.holds(copy.result.fingerprint, copy.result.entry) ? plan.installed : nil
    }

    public func state(of item: AIToolsItem) async throws -> AIToolsChangeState? {
        guard case .skill(let name, let agent) = item else { return nil }
        let skills = try await SkillInventory(home: home).global().skills
            .filter { $0.name == name && $0.agent == agent && !$0.isLink }
        guard skills.count == 1, case .skillsCLI(_, let hash) = skills[0].origin,
              (try? AIToolsSkillLocalChanges.match(folder: skills[0].folder, record: hash)) != nil else { return nil }
        return AIToolsChangeState(revision: hash)
    }

    // MARK: - After a crash

    /// Remembers what an update left behind that ended while Wega was gone.
    func rememberResult(of operation: UUID, verified: AIToolsChangeState?) async {
        await copies.rememberResult(of: operation, verified: verified)
    }

    /// What is installed after an undo of `operation` that nobody saw end. One that was cut after the
    /// folder and before the lock changed places is finished first, or its folder goes back.
    func settledState(ofUndoing operation: UUID) async throws -> AIToolsChangeState? {
        let copy = try await copies.record(of: operation)
        let manifest = copy.manifest
        var installed = try AIToolsRecoveryInstall(manifest.material, upTo: .max)
        if isHalfDone(copy, installed) {
            do {
                try Self.checkPlace(of: manifest, isThere: true)
                try swap.finish(copy, lock: installed.lock)
            } catch {
                AIToolsRecoveryCopies.logFailure("cut undo could not be finished", error, operation: operation)
            }
            installed = try AIToolsRecoveryInstall(manifest.material, upTo: .max)
        }
        let isDone = installed.holds(manifest)
        guard isDone || installed.holds(copy.result.fingerprint, copy.result.entry) else { return nil }
        AIToolsRestoreSwap.Leftovers(copy).remove()
        return isDone ? manifest.state(of: manifest.entry) : Self.state(leftBy: copy)
    }

    private func isHalfDone(_ copy: AIToolsRecoveryCopies.Copy, _ installed: AIToolsRecoveryInstall) -> Bool {
        let manifest = copy.manifest
        let isPresent = { (path: String) in (try? AIToolsRecoveryTree.status(of: path)) != nil }
        return !installed.holds(manifest) && installed.tree?.fingerprint == manifest.tree.fingerprint
            && installed.lock.holds(copy.result.entry)
            && isPresent(AIToolsRestoreSwap.Places(manifest).staging)
            // The Skills CLI holds its record right now.
            && !isPresent(manifest.lockFile + ".lock")
    }

    /// Empty when nobody could tell what the update left.
    private static func state(leftBy copy: AIToolsRecoveryCopies.Copy) -> AIToolsChangeState {
        guard copy.result.isUnproven != true, let entry = copy.result.entry else { return AIToolsChangeState() }
        return copy.manifest.state(of: entry)
    }

    // MARK: - Admission

    private struct Found {
        let copy: AIToolsRecoveryCopies.Copy
        let installed: AIToolsRecoveryInstall
        let previous: AIToolsChangeState
        let current: AIToolsChangeState
        /// The last one covers everything in the lock but the entry.
        let evidence: [String]
    }

    private static func isUndoable(_ record: AIToolsOperationRecord) -> Bool {
        guard case .skill = record.changedItem else { return false }
        return record.outcome?.mayHaveChanged == true && record.phase != .undone && record.undoes == nil
    }

    private func finding(
        for operation: UUID, among records: [AIToolsOperationRecord]
    ) async -> AIToolsChangeFinding {
        guard let index = records.firstIndex(where: { $0.id == operation }) else { return .blocked(.copyGone) }
        let record = records[index]
        guard record.phase != .undone else { return .nothingToUpdate }
        guard Self.isUndoable(record), let item = record.changedItem else { return .blocked(.notSupported) }
        guard !records[(index + 1)...].contains(where: { $0.item == record.item && !$0.leavesUndo(of: operation) }) else {
            return .blocked(.newerOperation)
        }
        do throws(AIToolsChangeBlock) {
            let found = try await examine(operation)
            guard found.previous.revision == record.previousRevision else { throw .copyDamaged }
            return .ready(AIToolsChangePlan(
                target: .undo(operation), item: item, method: .restore,
                installed: found.current, candidate: found.previous, evidence: found.evidence
            ))
        } catch {
            return .blocked(error)
        }
    }

    /// The copy and what is there, once both still are what they were right after the change.
    private func examine(_ operation: UUID) async throws(AIToolsChangeBlock) -> Found {
        let copy = try await copies.copy(of: operation)
        let manifest = copy.manifest
        guard copy.result.isEdited != true else { throw .editedLater }
        try Self.checkPlace(of: manifest, isThere: copy.result.fingerprint != nil)
        let installed: AIToolsRecoveryInstall
        do throws(AIToolsChangeBlock) {
            installed = try AIToolsRecoveryInstall(manifest.material, upTo: .max)
        } catch {
            // Git's data, a special file or too many files were put there after the change.
            switch error {
            case .noBasis, .copyTooLarge: throw .editedLater
            default: throw error
            }
        }
        guard installed.holds(copy.result.fingerprint, copy.result.entry) else { throw .editedLater }

        let (previous, current) = (manifest.state(of: manifest.entry), Self.state(leftBy: copy))
        guard previous.revision != nil, current.revision != nil || copy.result.isUnproven == true,
              let previousEntry = manifest.entry.fingerprint else { throw .copyDamaged }
        return Found(copy: copy, installed: installed, previous: previous, current: current, evidence: [
            manifest.tree.fingerprint, previousEntry, copy.result.fingerprint ?? "",
            copy.result.entry?.fingerprint ?? "", installed.lock.restFingerprint,
        ])
    }

    /// Whether this is the same install in the same place, and one Wega may still write. A folder that
    /// was not there after the change has to be missing still.
    private static func checkPlace(of manifest: AIToolsRecoveryManifest, isThere: Bool) throws(AIToolsChangeBlock) {
        let parents = [manifest.folder, manifest.lockFile].map(AIToolsRestoreSwap.Places.parent)
        if isThere {
            let folder = try AIToolsRecoveryTree.status(of: manifest.folder)
            guard folder.st_mode & S_IFMT == S_IFDIR, folder.st_uid == manifest.folderOwner else { throw .permissionsChanged }
        } else if (try? AIToolsRecoveryTree.status(of: manifest.folder)) != nil {
            throw .editedLater
        }
        guard ((isThere ? [manifest.folder] : []) + parents).allSatisfy({ access($0, R_OK | W_OK | X_OK) == 0 }) else {
            throw .permissionsChanged
        }
        let canonical = isThere ? manifest.folder : parents[0]
        let root = URL(filePath: canonical, directoryHint: .isDirectory)
        guard (try? ClaudeProfileFiles(root: root).folder(at: canonical).path) == canonical else {
            throw .permissionsChanged
        }
        guard let lock = try? AIToolsRecoveryTree.status(of: manifest.lockFile) else { throw .recordUnreadable }
        guard lock.st_mode & S_IFMT == S_IFREG, lock.st_uid == manifest.lockOwner,
              access(manifest.lockFile, R_OK | W_OK) == 0 else { throw .permissionsChanged }
    }
}

private extension AIToolsRecoveryManifest {
    /// What an entry of the lock says of this skill.
    func state(of entry: AIToolsRecoveryLock.Entry) -> AIToolsChangeState {
        AIToolsChangeState(revision: entry.revision(key: lockKey, folder: folderName))
    }
}

private extension AIToolsRecoveryInstall {
    func holds(_ manifest: AIToolsRecoveryManifest) -> Bool {
        holds(manifest.tree.fingerprint, manifest.entry)
    }
}

private extension AIToolsOperationRecord {
    /// Whether this later operation is known to have changed nothing: it was halted before the change,
    /// or it is an earlier try to take back the same `operation`, whose copy is kept for another one.
    func leavesUndo(of operation: UUID) -> Bool {
        switch outcome {
        case .unchanged: phase == .planned || phase == .copyMade || undoes == operation
        case .failed: undoes == operation
        case .updated, .otherTarget, .unconfirmed, nil: false
        }
    }
}
