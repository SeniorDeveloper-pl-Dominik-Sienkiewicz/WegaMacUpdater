import Darwin
import Foundation

/// The private copies of skills made before a change, one folder for each operation. Only the user can
/// read them, and no log, export or diagnostics bundle takes anything from here.
public actor AIToolsRecoveryCopies: AIToolsRecoveryCopying {
    public struct Limits: Equatable, Sendable {
        /// A copy of exactly this age is still kept.
        public let age: TimeInterval
        /// The bytes of the files in all copies together.
        public let totalBytes: Int64
        /// What has to stay free on the disk beside the copy, because the change itself needs room too.
        public let freeBytes: Int64

        public static let standard = Limits(age: 7 * 24 * 60 * 60, totalBytes: 200_000_000, freeBytes: 200_000_000)
    }

    public static let folderName = "ai-tools-copies"

    public static var defaultRoot: URL {
        UpdateRunJournal.defaultFileURL.deletingLastPathComponent()
            .appendingPathComponent(folderName, isDirectory: true)
    }

    private static let contentName = "content"
    private static let unfinishedSuffix = ".unfinished"

    private let root: URL
    private let history: any AIToolsOperationHistoryReading
    private let limits: Limits
    private let freeBytes: @Sendable (URL) -> Int64?
    private let now: @Sendable () -> Date

    /// `history` tells which operations have no outcome yet; what they need is never removed.
    public init(
        root: URL = AIToolsRecoveryCopies.defaultRoot, history: any AIToolsOperationHistoryReading,
        limits: Limits = .standard,
        freeBytes: @escaping @Sendable (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.root = root
        self.history = history
        self.limits = limits
        self.freeBytes = freeBytes
        self.now = now
    }

    // MARK: - Making

    public func makeCopy(
        of material: AIToolsRecoveryMaterial, for operation: UUID
    ) async throws(AIToolsChangeBlock) {
        guard let needed = await neededCopies() else { throw .copyNotVerified }
        let original = try AIToolsRecoveryInstall(material, upTo: limits.totalBytes)
        guard let tree = original.tree else { throw .itemMissing }
        guard let entry = original.lock.entry else { throw .noBasis(.noRecord) }
        let manifest = AIToolsRecoveryManifest(
            operation: operation, createdAt: now(),
            folder: material.folder, lockFile: material.lockFile, lockKey: material.lockKey,
            folderOwner: try AIToolsRecoveryTree.status(of: material.folder).st_uid,
            lockOwner: try AIToolsRecoveryTree.status(of: material.lockFile).st_uid,
            tree: tree, entry: entry
        )

        let root: String
        do {
            root = try preparedRoot()
        } catch {
            Self.logFailure("folder could not be made", error, operation: operation)
            throw .copyNotVerified
        }
        let keeping = needed.union([operation])
        removeExpired(in: root, keeping: keeping)
        guard let free = freeBytes(URL(filePath: root, directoryHint: .isDirectory)),
              free - limits.freeBytes >= tree.size,
              makeRoom(for: tree.size, in: root, keeping: keeping) else { throw .noSpaceForCopy }

        let unfinished = root + "/" + operation.uuidString + Self.unfinishedSuffix
        do {
            try write(manifest, to: unfinished)
            // The original is read again, so a change made meanwhile leaves no mixed copy.
            let after = try AIToolsRecoveryInstall(material, upTo: limits.totalBytes)
            guard after.tree == tree, after.lock.entry == entry,
                  let copy = Self.manifest(in: unfinished), copy == manifest,
                  Self.isIntact(copy, in: unfinished) else { throw AIToolsChangeBlock.copyNotVerified }
            try AIToolsRecoveryTree.check(
                renamex_np(unfinished, root + "/" + operation.uuidString, UInt32(RENAME_EXCL))
            )
        } catch {
            Self.logFailure("copy could not be made", error, operation: operation)
            remove(unfinished)
            throw .copyNotVerified
        }
    }

    public func rememberResult(
        of material: AIToolsRecoveryMaterial, for operation: UUID, verified: AIToolsChangeState?
    ) async {
        guard let manifest = Self.manifest(in: path(of: operation)), manifest.material == material else { return }
        rememberResult(of: operation, verified: verified)
    }

    /// A result noted before stays: anything found later may be an edit. An operation without a copy
    /// has nothing to remember.
    func rememberResult(of operation: UUID, verified: AIToolsChangeState?) {
        let folder = path(of: operation)
        let place = folder + "/" + AIToolsRecoveryResult.fileName
        guard let manifest = Self.manifest(in: folder), !FileManager.default.fileExists(atPath: place) else { return }
        do {
            let data = try AIToolsRecoverySealed.encode(try Self.result(of: manifest, verified: verified))
            try AIToolsRecoveryTree.write(place, mode: 0o600) { try $0.write(contentsOf: data) }
        } catch {
            // Without a result the change cannot be taken back, and the screen says so.
            Self.logFailure("result could not be remembered", error, operation: operation)
        }
    }

    private static func result(
        of manifest: AIToolsRecoveryManifest, verified: AIToolsChangeState?
    ) throws -> AIToolsRecoveryResult {
        let installed = try AIToolsRecoveryInstall(manifest.material, upTo: .max)
        var result = AIToolsRecoveryResult(fingerprint: installed.tree?.fingerprint, entry: installed.lock.entry)
        guard let verified else {
            result.isUnproven = true
            return result
        }
        // The hash of the lock is taken from the very tree that is remembered: one read before, one after.
        let isVerified = try verified.revision != nil
            && installed.lock.entry?.revision(key: manifest.lockKey, folder: manifest.folderName) == verified.revision
            && (try? AIToolsSkillLocalChanges.match(folder: manifest.folder, record: verified.revision)) != nil
            && AIToolsRecoveryTree.readIfPresent(manifest.folder, upTo: .max) == installed.tree
        if !isVerified { result.isEdited = true }
        return result
    }

    // MARK: - Reading

    struct Copy: Sendable {
        let manifest: AIToolsRecoveryManifest
        let result: AIToolsRecoveryResult
        /// The path of the copied folder.
        let content: String
    }

    /// The copy of an operation once it is proved whole and not too old.
    func copy(of operation: UUID) throws(AIToolsChangeBlock) -> Copy {
        let folder = path(of: operation)
        guard FileManager.default.fileExists(atPath: folder) else { throw .copyGone }
        let copy = try record(of: operation)
        guard !isExpired(copy.manifest) else { throw .copyGone }
        guard Self.isIntact(copy.manifest, in: folder) else { throw .copyDamaged }
        return copy
    }

    /// The same without a look at the copied files or at the age.
    func record(of operation: UUID) throws(AIToolsChangeBlock) -> Copy {
        let folder = path(of: operation)
        let place = folder + "/" + AIToolsRecoveryResult.fileName
        guard let manifest = Self.manifest(in: folder), manifest.operation == operation else { throw .copyDamaged }
        guard FileManager.default.fileExists(atPath: place) else { throw .resultUnknown }
        guard let data = AIToolsRecoveryLock.contents(of: place),
              let result = AIToolsRecoverySealed.decode(AIToolsRecoveryResult.self, from: data)
        else { throw .copyDamaged }
        return Copy(manifest: manifest, result: result, content: folder + "/" + Self.contentName)
    }

    // MARK: - Removing

    /// For the launch: removes what is too old, what a crash left half made, and the oldest copies above
    /// the limit. Nothing is removed that an operation in `open`, or one the history shows as open, needs.
    public func cleanUp(keeping open: Set<UUID>) async {
        guard let needed = await neededCopies(), let root = resolvedRoot() else { return }
        let keeping = needed.union(open)
        for name in names(in: root) where Self.operation(of: name).map(keeping.contains) != true {
            if name.hasSuffix(Self.unfinishedSuffix) || Self.manifest(in: root + "/" + name) == nil {
                remove(root + "/" + name)
            }
        }
        removeExpired(in: root, keeping: keeping)
        _ = makeRoom(for: 0, in: root, keeping: keeping)
    }

    /// The open operations and the ones they take back; `nil` when that cannot be told.
    private func neededCopies() async -> Set<UUID>? {
        guard case .loaded(let entries) = await history.history() else { return nil }
        let open = entries.map(\.record).filter { $0.outcome == nil }
        return Set(open.map(\.id) + open.compactMap(\.undoes))
    }

    private func removeExpired(in root: String, keeping: Set<UUID>) {
        for name in names(in: root) {
            guard let manifest = Self.manifest(in: root + "/" + name), !keeping.contains(manifest.operation),
                  isExpired(manifest) else { continue }
            remove(root + "/" + name, manifest)
        }
    }

    private struct Removable {
        let path: String
        let manifest: AIToolsRecoveryManifest
        let size: Int64
    }

    /// Removes nothing unless that is enough.
    private func makeRoom(for size: Int64, in root: String, keeping: Set<UUID>) -> Bool {
        var used: Int64 = 0
        var removable: [Removable] = []
        for name in names(in: root) {
            let path = root + "/" + name
            guard let bytes = AIToolsRecoveryTree.size(of: path + "/" + Self.contentName) else { continue }
            used += bytes
            guard let manifest = Self.manifest(in: path), !name.hasSuffix(Self.unfinishedSuffix),
                  !keeping.contains(manifest.operation) else { continue }
            removable.append(Removable(path: path, manifest: manifest, size: bytes))
        }
        var excess = used + size - limits.totalBytes
        guard excess <= removable.reduce(0, { $0 + $1.size }) else { return false }
        for copy in removable.sorted(by: { $0.manifest.createdAt < $1.manifest.createdAt }) where excess > 0 {
            remove(copy.path, copy.manifest)
            excess -= copy.size
        }
        return true
    }

    private func isExpired(_ manifest: AIToolsRecoveryManifest) -> Bool {
        now().timeIntervalSince(manifest.createdAt) > limits.age
    }

    /// Takes along what an undo of this copy left beside the skill when Wega was closed in the middle.
    private func remove(_ path: String, _ manifest: AIToolsRecoveryManifest? = nil) {
        if let operation = manifest?.operation, let copy = try? record(of: operation) {
            AIToolsRestoreSwap.Leftovers(copy).remove()
        }
        guard (try? AIToolsRecoveryTree.status(of: path)) != nil else { return }
        do {
            try FileManager.default.removeItem(atPath: path)
        } catch {
            Self.logFailure("copy could not be removed", error, operation: manifest?.operation)
        }
    }

    // MARK: - Files

    private func path(of operation: UUID) -> String {
        (resolvedRoot() ?? root.path) + "/" + operation.uuidString
    }

    private func preparedRoot() throws -> String {
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        guard let resolved = resolvedRoot() else { throw AIToolsChangeBlock.copyNotVerified }
        try AIToolsRecoveryTree.check(chmod(resolved, 0o700))
        return resolved
    }

    private func resolvedRoot() -> String? {
        try? ClaudeProfileFiles(root: root).folder(at: root.path).path
    }

    private func names(in root: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
    }

    private func write(_ manifest: AIToolsRecoveryManifest, to folder: String) throws {
        if (try? AIToolsRecoveryTree.status(of: folder)) != nil { try FileManager.default.removeItem(atPath: folder) }
        try AIToolsRecoveryTree.check(mkdir(folder, 0o700))
        try manifest.tree.copy(from: manifest.folder, to: folder + "/" + Self.contentName, .ownerOnly)
        let data = try AIToolsRecoverySealed.encode(manifest)
        try AIToolsRecoveryTree.write(folder + "/" + AIToolsRecoveryManifest.fileName, mode: 0o600) {
            try $0.write(contentsOf: data)
        }
    }

    private static func operation(of name: String) -> UUID? {
        UUID(uuidString: name.replacingOccurrences(of: unfinishedSuffix, with: ""))
    }

    private static func manifest(in folder: String) -> AIToolsRecoveryManifest? {
        AIToolsRecoveryLock.contents(of: folder + "/" + AIToolsRecoveryManifest.fileName)
            .flatMap { AIToolsRecoverySealed.decode(AIToolsRecoveryManifest.self, from: $0) }
    }

    private static func isIntact(_ manifest: AIToolsRecoveryManifest, in folder: String) -> Bool {
        guard let copy = try? AIToolsRecoveryTree.read(folder + "/" + contentName, upTo: manifest.tree.size) else {
            return false
        }
        return copy.withPermissions(of: manifest.tree).fingerprint == manifest.tree.fingerprint
    }

    /// The text of an error can hold a path.
    static func logFailure(_ what: String, _ error: any Error, operation: UUID?) {
        let nsError = error as NSError
        WegaLog.log(
            .warning, .app, "AI tools recovery: \(what): \(nsError.domain), code \(nsError.code)", operationID: operation
        )
    }
}
