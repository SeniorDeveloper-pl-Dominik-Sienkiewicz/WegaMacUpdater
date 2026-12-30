import Darwin
import Foundation

/// Puts a copied skill and its lock entry back. Both are made ready beside the originals and then
/// change places with them, so what was installed stays whole until the end and returns on a failure.
struct AIToolsRestoreSwap {
    /// The names used beside the originals. They begin with a dot, so no client takes them for a skill.
    struct Places {
        let staging: String
        let lock: String

        var content: String { staging + "/content" }

        init(_ manifest: AIToolsRecoveryManifest) {
            let name = "/.wega-restore-" + manifest.operation.uuidString
            staging = Self.parent(of: manifest.folder) + name
            lock = Self.parent(of: manifest.lockFile) + name + ".json"
        }

        static func parent(of path: String) -> String {
            URL(filePath: path, directoryHint: .notDirectory).deletingLastPathComponent().path
        }
    }

    typealias Exchange = @Sendable (_ first: String, _ second: String) throws -> Void

    private struct Changed: Error {}
    /// What was installed could not go back to its place and lies under a name made ready, so that
    /// name must stay.
    private struct NotPutBack: Error {}

    /// Lets two names change places at once, and refuses a link anywhere on the way.
    static let system: Exchange = { first, second in
        try AIToolsRecoveryTree.check(renamex_np(first, second, UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)))
    }

    let exchange: Exchange

    /// `installed` is what was just read and may be replaced. When this throws, it is
    /// in its place again, or lies whole under the names made ready if even that failed.
    ///
    /// Everything slow comes before the folder changes places or after the lock did, so that a crash
    /// has almost no chance to leave the content of one version with the record of the other.
    func putBack(_ copy: AIToolsRecoveryCopies.Copy, over installed: AIToolsRecoveryInstall) throws {
        let manifest = copy.manifest
        let places = Places(manifest)
        guard let lock = installed.lock.settingEntry(manifest.entry) else { throw Changed() }
        Leftovers(copy).remove()

        try AIToolsRecoveryTree.check(mkdir(places.staging, 0o700))
        do {
            try prepareContent(of: copy, at: places)
            try prepareLock(lock, of: manifest, at: places)
            guard try AIToolsRecoveryTree.readIfPresent(manifest.folder, upTo: .max) == installed.tree else { throw Changed() }
            let hadFolder = installed.tree != nil
            try enter(places, manifest, over: hadFolder)
            do {
                try replaceLock(manifest.lockFile, with: places.lock, expecting: installed.lock.data)
                guard try AIToolsRecoveryTree.readIfPresent(places.content, upTo: .max) == installed.tree else {
                    returnLock(manifest.lockFile, from: places.lock, written: lock, operation: manifest.operation)
                    throw Changed()
                }
            } catch {
                try leave(places, manifest, to: hadFolder)
                throw error
            }
        } catch {
            if !(error is NotPutBack) { Leftovers(copy).remove() }
            throw error
        }
        discard(places, operation: manifest.operation)
    }

    /// Goes on with an undo that was cut after the folder changed places and before the lock did:
    /// `lock` still has the entry of the update. When this throws, the folder is back as well.
    func finish(_ copy: AIToolsRecoveryCopies.Copy, lock: AIToolsRecoveryLock) throws {
        let manifest = copy.manifest
        let places = Places(manifest)
        let replaced = try AIToolsRecoveryTree.readIfPresent(places.content, upTo: .max)
        guard (replaced == nil) == (copy.result.fingerprint == nil) else { throw Changed() }
        do {
            guard replaced?.fingerprint == copy.result.fingerprint,
                  let data = lock.settingEntry(manifest.entry) else { throw Changed() }
            Leftovers(copy).removeLock()
            try prepareLock(data, of: manifest, at: places)
            try replaceLock(manifest.lockFile, with: places.lock, expecting: lock.data)
        } catch {
            try leave(places, manifest, to: replaced != nil)
            throw error
        }
        discard(places, operation: manifest.operation)
    }

    // MARK: - Steps

    private func prepareContent(of copy: AIToolsRecoveryCopies.Copy, at places: Places) throws {
        let tree = copy.manifest.tree
        try tree.copy(from: copy.content, to: places.content, .recorded)
        guard try AIToolsRecoveryTree.read(places.content, upTo: tree.size).fingerprint == tree.fingerprint else {
            throw Changed()
        }
    }

    private func prepareLock(_ lock: Data, of manifest: AIToolsRecoveryManifest, at places: Places) throws {
        let permissions = try AIToolsRecoveryTree.status(of: manifest.lockFile).st_mode & 0o777
        try AIToolsRecoveryTree.write(places.lock, mode: permissions) { try $0.write(contentsOf: lock) }
        try AIToolsRecoveryTree.check(
            copyfile(manifest.lockFile, places.lock, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR | COPYFILE_NOFOLLOW))
        )
        guard AIToolsRecoveryLock.contents(of: places.lock) == lock else { throw Changed() }
    }

    private func enter(_ places: Places, _ manifest: AIToolsRecoveryManifest, over hadFolder: Bool) throws {
        if hadFolder {
            try exchange(places.content, manifest.folder)
        } else {
            try Self.move(places.content, to: manifest.folder)
        }
    }

    private func leave(_ places: Places, _ manifest: AIToolsRecoveryManifest, to hadFolder: Bool) throws {
        do {
            if hadFolder {
                try exchange(places.content, manifest.folder)
            } else {
                try Self.move(manifest.folder, to: places.content)
            }
        } catch {
            AIToolsRecoveryCopies.logFailure("skill could not be put back", error, operation: manifest.operation)
            throw NotPutBack()
        }
    }

    /// Only to a name nothing has taken meanwhile.
    private static func move(_ path: String, to free: String) throws {
        try AIToolsRecoveryTree.check(renamex_np(path, free, UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)))
    }

    /// A client may write the lock at any time. It is compared right before the exchange, and once more
    /// after it by what came out: a version nobody has judged goes back.
    private func replaceLock(_ lock: String, with ready: String, expecting expected: Data) throws {
        guard AIToolsRecoveryLock.contents(of: lock) == expected else { throw Changed() }
        try exchange(ready, lock)
        guard AIToolsRecoveryLock.contents(of: ready) == expected else {
            do { try exchange(ready, lock) } catch { throw NotPutBack() }
            throw Changed()
        }
    }

    /// Takes the exchange of the lock back, unless another program has written it since.
    private func returnLock(_ lock: String, from ready: String, written: Data, operation: UUID) {
        do {
            guard AIToolsRecoveryLock.contents(of: lock) == written else { throw Changed() }
            try exchange(ready, lock)
            if AIToolsRecoveryLock.contents(of: ready) != written { try exchange(ready, lock) }
        } catch {
            AIToolsRecoveryCopies.logFailure("lock could not be put back", error, operation: operation)
        }
    }

    private func discard(_ places: Places, operation: UUID) {
        for place in [places.staging, places.lock] { Self.remove(place, operation: operation) }
    }

    private static func remove(_ place: String, operation: UUID) {
        guard (try? AIToolsRecoveryTree.status(of: place)) != nil else { return }
        do {
            try FileManager.default.removeItem(atPath: place)
        } catch {
            AIToolsRecoveryCopies.logFailure("leftover could not be removed", error, operation: operation)
        }
    }

    // MARK: - Leftovers

    /// What an undo that broke off may have left beside the originals. Only what is provably its own is
    /// removed: content that is in the private copy or was replaced, and a lock whose removal loses nothing.
    /// Call it only while what is installed is whole.
    struct Leftovers {
        private let copy: AIToolsRecoveryCopies.Copy
        private let places: Places

        init(_ copy: AIToolsRecoveryCopies.Copy) {
            self.copy = copy
            places = Places(copy.manifest)
        }

        func remove() {
            if isOwnStaging { AIToolsRestoreSwap.remove(places.staging, operation: copy.manifest.operation) }
            removeLock()
        }

        func removeLock() {
            if isOwnLock { AIToolsRestoreSwap.remove(places.lock, operation: copy.manifest.operation) }
        }

        private var isOwnStaging: Bool {
            guard let status = try? AIToolsRecoveryTree.status(of: places.staging),
                  status.st_mode & S_IFMT == S_IFDIR, status.st_uid == geteuid(),
                  let names = try? FileManager.default.contentsOfDirectory(atPath: places.staging),
                  names.allSatisfy({ places.staging + "/" + $0 == places.content }) else { return false }
            if names.isEmpty { return true }
            guard let content = try? AIToolsRecoveryTree.read(places.content, upTo: .max) else { return false }
            return content.fingerprint == copy.result.fingerprint || isPartOfCopy(content)
        }

        /// Copying may have been cut in the middle of a file.
        private func isPartOfCopy(_ content: AIToolsRecoveryTree) -> Bool {
            let known = Dictionary(copy.manifest.tree.entries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            return content.entries.allSatisfy { entry in
                guard let original = known[entry.path], original.kind == entry.kind else { return false }
                if entry.digest == original.digest { return true }
                guard entry.kind == .file,
                      let part = try? Data(contentsOf: URL(filePath: places.content + "/" + entry.path)),
                      let whole = try? Data(contentsOf: URL(filePath: copy.content + "/" + entry.path)) else { return false }
                return part.count < whole.count && whole.prefix(part.count) == part
            }
        }

        /// Another program's lock can lie under this name when its exchange could not be taken back.
        private var isOwnLock: Bool {
            let manifest = copy.manifest
            guard let data = AIToolsRecoveryLock.contents(of: places.lock) else { return false }
            guard let installed = try? AIToolsRecoveryLock.read(manifest.lockFile, key: manifest.lockKey),
                  let wanted = installed.settingEntry(manifest.entry) else { return false }
            if wanted.prefix(data.count) == data { return true }
            guard let lock = AIToolsRecoveryLock(data, key: manifest.lockKey) else { return false }
            // The entry of the copy tells a lock made ready, unless the update had left that entry too.
            if lock.holds(manifest.entry) { return copy.result.entry?.fingerprint != manifest.entry.fingerprint }
            return lock.holds(copy.result.entry) && lock.settingEntry(manifest.entry) == wanted
        }
    }
}
