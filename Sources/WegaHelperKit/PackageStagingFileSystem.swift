import Foundation

extension PackageStaging {

    /// The largest package the helper stages, in bytes (512 MiB).
    public static let maximumPackageSize: Int64 = 512 * 1024 * 1024

    /// A package copied into a staging slot, with the identity of the copy taken when it was made.
    public struct StagedPackage: Equatable, Sendable {
        public var url: URL
        public var identity: ArtifactIdentity

        public init(url: URL, identity: ArtifactIdentity) {
            self.url = url
            self.identity = identity
        }
    }

    /// What `fstat` on the opened source reports, which is all the source gate decides on.
    public struct SourceFacts: Equatable, Sendable {
        public var isRegularFile: Bool
        public var linkCount: UInt64
        public var ownerUID: UInt32
        public var size: Int64

        public init(isRegularFile: Bool, linkCount: UInt64, ownerUID: UInt32, size: Int64) {
            self.isRegularFile = isRegularFile
            self.linkCount = linkCount
            self.ownerUID = ownerUID
            self.size = size
        }
    }

    /// The first gate the source fails, in the order type, links, owner, size.
    public static func rejection(
        source: SourceFacts, requiredOwnerUID: UInt32, maximumSize: Int64
    ) -> Rejection? {
        guard source.isRegularFile else { return .notRegularFile }
        guard source.linkCount == 1 else { return .hardLinked }
        guard source.ownerUID == requiredOwnerUID else { return .notOwnedByCaller }
        guard source.size <= maximumSize else { return .tooLarge }
        return nil
    }

    /// A package name is one component ending in `.pkg`, in any letter case, as
    /// `CodeSignatureVerifier.artifact(for:)` reads it, so the gate never refuses a name
    /// that verification accepts.
    public static func rejectionForPackageName(_ name: String) -> Rejection? {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.unicodeScalars.contains("\u{0}"),
              name.lowercased().hasSuffix(".pkg") else {
            return .invalidPackageName
        }
        return nil
    }

    /// Copies the package at `clientPath` into `slot` and returns the copy with its identity.
    ///
    /// The parent is resolved with `realpath` and opened with no link allowed in any component;
    /// the package itself is opened through that descriptor without following a link and without
    /// waiting on a FIFO, and every gate runs on the opened descriptor, never on the name. The copy
    /// is created exclusively in the slot, so an existing name is never overwritten, and a copy
    /// that fails after its creation is removed before the error is rethrown.
    ///
    /// - Throws: `Rejection` when the package is refused, `POSIXError` when a system call fails.
    public static func copyPackage(
        fromPath clientPath: String, intoSlot slot: URL, requiredOwnerUID: uid_t,
        maximumSize: Int64 = maximumPackageSize
    ) throws -> StagedPackage {
        let (parent, name) = try splitPackagePath(clientPath)
        let source = try openSource(named: name, inDirectory: parent)
        defer { close(source) }
        if let rejection = rejection(
            source: try sourceFacts(of: source), requiredOwnerUID: requiredOwnerUID, maximumSize: maximumSize
        ) {
            throw rejection
        }
        let identity = try writeCopy(from: source, named: name, intoSlot: slot, maximumSize: maximumSize)
        return StagedPackage(url: slot.appendingPathComponent(name), identity: identity)
    }

    /// Copies `source` to `destination` in fixed-size chunks, refusing as soon as more than `limit`
    /// bytes have been read, so a source that grew after its size was checked is never staged.
    static func copyBytes(from source: Int32, to destination: Int32, limit: Int64) throws {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var total: Int64 = 0
        while true {
            let count = buffer.withUnsafeMutableBytes { read(source, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw lastStagingError() }
            if count == 0 { return }
            total += Int64(count)
            guard total <= limit else { throw Rejection.tooLarge }
            try writeAll(buffer[..<count], to: destination)
        }
    }

    // MARK: - Private

    /// The resolved parent and the package name of an absolute `clientPath`.
    private static func splitPackagePath(_ clientPath: String) throws -> (parent: String, name: String) {
        guard clientPath.hasPrefix("/"), let slash = clientPath.lastIndex(of: "/") else {
            throw Rejection.invalidPackageName
        }
        let name = String(clientPath[clientPath.index(after: slash)...])
        if let rejection = rejectionForPackageName(name) { throw rejection }
        let parent = slash == clientPath.startIndex ? "/" : String(clientPath[..<slash])
        guard let resolved = realpath(parent, nil) else { throw lastStagingError() }
        defer { free(resolved) }
        return (String(cString: resolved), name)
    }

    /// The package opened through its parent, with no link followed anywhere on the way.
    private static func openSource(named name: String, inDirectory parent: String) throws -> Int32 {
        let directory = open(parent, O_RDONLY | O_NOCTTY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard directory >= 0 else { throw openFailure() }
        defer { close(directory) }
        let source = openat(directory, name, O_RDONLY | O_NOCTTY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw openFailure() }
        return source
    }

    private static func openFailure() -> Error {
        errno == ELOOP ? Rejection.symbolicLink : lastStagingError()
    }

    private static func sourceFacts(of source: Int32) throws -> SourceFacts {
        let status = try stagingStatus(of: source)
        return SourceFacts(
            isRegularFile: status.st_mode & S_IFMT == S_IFREG, linkCount: UInt64(status.st_nlink),
            ownerUID: status.st_uid, size: Int64(status.st_size)
        )
    }

    /// Creates `name` in the slot with `O_CREAT | O_EXCL | O_NOFOLLOW` at `0600`, copies, flushes
    /// and returns the identity of the copy; the copy is unlinked if any step after its creation fails.
    private static func writeCopy(
        from source: Int32, named name: String, intoSlot slot: URL, maximumSize: Int64
    ) throws -> ArtifactIdentity {
        let directory = open(slot.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard directory >= 0 else { throw lastStagingError() }
        defer { close(directory) }
        let destination = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard destination >= 0 else { throw lastStagingError() }
        defer { close(destination) }
        do {
            try copyBytes(from: source, to: destination, limit: maximumSize)
            try flush(destination)
            let status = try stagingStatus(of: destination)
            return ArtifactIdentity(device: UInt64(UInt32(bitPattern: status.st_dev)), inode: UInt64(status.st_ino))
        } catch {
            unlinkat(directory, name, 0)
            throw error
        }
    }

    private static func writeAll(_ bytes: ArraySlice<UInt8>, to descriptor: Int32) throws {
        try bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let written = write(descriptor, base + offset, raw.count - offset)
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { throw written == 0 ? POSIXError(.EIO) : lastStagingError() }
                offset += written
            }
        }
    }

    /// `F_FULLFSYNC`, falling back to `fsync` only where the file system does not support it.
    private static func flush(_ descriptor: Int32) throws {
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        guard errno == ENOTSUP || errno == EINVAL else { throw lastStagingError() }
        guard fsync(descriptor) == 0 else { throw lastStagingError() }
    }

    private static func stagingStatus(of descriptor: Int32) throws -> stat {
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw lastStagingError() }
        return status
    }

    private static func lastStagingError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
