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
        var all: [String] { [staging, lock] }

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
    /// The lock another program wrote lies under the name made ready, so that name must stay.
    private struct LockNotPutBack: Error {}

    /// Lets two names change places at once, and refuses a link anywhere on the way.
    static let system: Exchange = { first, second in
        try AIToolsRecoveryTree.check(renamex_np(first, second, UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)))
    }

    let exchange: Exchange

    /// `installed` is what was just read and may be replaced. When this throws, it is
    /// in its place again, or lies whole under the names made ready if even that failed.
    func putBack(_ copy: AIToolsRecoveryCopies.Copy, over installed: AIToolsRecoveryInstall) throws {
        let manifest = copy.manifest
        let places = Places(manifest)
        guard let lock = installed.lock.replacingEntry(with: manifest.entry) else { throw Changed() }

        try AIToolsRecoveryTree.check(mkdir(places.staging, 0o700))
        var holdsReplaced = false
        defer {
            if !holdsReplaced { discard(places, operation: manifest.operation) }
        }
        try prepare(copy, lock: lock, at: places)
        guard try AIToolsRecoveryTree.read(manifest.folder, upTo: .max) == installed.tree else { throw Changed() }

        try exchange(places.content, manifest.folder)
        do {
            guard try AIToolsRecoveryTree.read(places.content, upTo: .max) == installed.tree else { throw Changed() }
            try replaceLock(manifest.lockFile, with: places.lock, expecting: installed.lock.data)
        } catch {
            holdsReplaced = true
            try exchange(places.content, manifest.folder)
            holdsReplaced = error is LockNotPutBack
            throw error
        }
    }

    private func prepare(_ copy: AIToolsRecoveryCopies.Copy, lock: Data, at places: Places) throws {
        let manifest = copy.manifest
        try manifest.tree.copy(from: copy.content, to: places.content, .recorded)
        guard try AIToolsRecoveryTree.read(places.content, upTo: manifest.tree.size).fingerprint
            == manifest.tree.fingerprint else { throw Changed() }

        let permissions = try AIToolsRecoveryTree.status(of: manifest.lockFile).st_mode & 0o777
        try AIToolsRecoveryTree.write(places.lock, mode: permissions) { try $0.write(contentsOf: lock) }
        try AIToolsRecoveryTree.check(
            copyfile(manifest.lockFile, places.lock, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR | COPYFILE_NOFOLLOW))
        )
        guard AIToolsRecoveryLock.contents(of: places.lock) == lock else { throw Changed() }
    }

    /// A client may write the lock at any time. It is compared right before the exchange, and once more
    /// after it by what came out: a version nobody has judged goes back.
    private func replaceLock(_ lock: String, with ready: String, expecting expected: Data) throws {
        guard AIToolsRecoveryLock.contents(of: lock) == expected else { throw Changed() }
        try exchange(ready, lock)
        guard AIToolsRecoveryLock.contents(of: ready) == expected else {
            do { try exchange(ready, lock) } catch { throw LockNotPutBack() }
            throw Changed()
        }
    }

    private func discard(_ places: Places, operation: UUID) {
        for place in places.all where (try? AIToolsRecoveryTree.status(of: place)) != nil {
            do {
                try FileManager.default.removeItem(atPath: place)
            } catch {
                AIToolsRecoveryCopies.logFailure("leftover could not be removed", error, operation: operation)
            }
        }
    }
}
