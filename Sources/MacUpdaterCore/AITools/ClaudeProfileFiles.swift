import Foundation

/// The only way Wega opens a file of Claude Code's profile, `~/.claude`, or of another AI tool's
/// folder. Nothing here creates, changes or locks a file.
///
/// The profile's own files name the folders to read next, and anyone could have written them. Such
/// a path is followed to its end without opening anything, judged, and only then opened, with no
/// link allowed in any component: a link put there after the check is refused, not followed.
struct ClaudeProfileFiles: Sendable {
    /// The files Claude Code keeps at a fixed place. A link there is the user's own choice, so it
    /// may lead anywhere.
    enum Fixed: String {
        case pluginList = "plugins/installed_plugins.json"
        case catalogList = "plugins/known_marketplaces.json"
        case settings = "settings.json"
    }

    enum Refusal: Error, Equatable {
        /// There is no such file, or no such folder.
        case missing
        case noPermission
        /// The path leads out of the folder it has to stay in.
        case outside
        /// A folder, a device, a socket or a pipe in the place of a file.
        case notRegular
        case tooLarge
        /// Any other failure, such as a disk error.
        case unreadable
    }

    /// A folder already resolved and inside its limits; only this file can make one.
    struct Folder: Equatable, Sendable {
        /// Absolute, with every link followed.
        let path: String

        fileprivate init(path: String) {
            self.path = path
        }
    }

    private static let sizeLimit = 16 * 1024 * 1024

    private let profile: String

    init(home: URL) {
        profile = home.appending(path: ".claude", directoryHint: .isDirectory).path
    }

    /// For the folder of another tool: `folder(at:)` stays inside `root`. The `Fixed` files are
    /// Claude Code's and are not read through it.
    init(root: URL) {
        profile = root.path
    }

    /// Whether the file is there. Only "no such file or folder" says no: a place Wega may not look
    /// at counts as present. Opens nothing.
    func exists(_ file: Fixed) -> Bool {
        do throws(Refusal) {
            _ = try Self.resolve(place(of: file))
            return true
        } catch {
            return error != .missing
        }
    }

    func read(_ file: Fixed) throws(Refusal) -> Data {
        try Self.contents(at: Self.resolve(place(of: file)))
    }

    /// The folder an absolute path from the data leads to, inside the resolved profile.
    func folder(at path: String) throws(Refusal) -> Folder {
        guard CleanupPathText.isAbsolute(path) else { throw .outside }
        return try Self.folder(at: path, inside: Self.resolve(profile))
    }

    /// The folder a relative path from the data leads to, inside `folder` or `folder` itself.
    func folder(_ relative: String, in folder: Folder) throws(Refusal) -> Folder {
        try Self.folder(at: Self.path(relative, in: folder), inside: folder.path)
    }

    func read(_ relative: String, in folder: Folder) throws(Refusal) -> Data {
        try Self.contents(at: Self.resolve(Self.path(relative, in: folder), inside: folder.path))
    }

    /// The names directly in `folder`, hidden ones included, in no particular order.
    func names(in folder: Folder) throws(Refusal) -> [String] {
        let descriptor = try Self.open(folder.path, O_DIRECTORY)
        guard let stream = fdopendir(descriptor) else {
            let refusal = Refusal(code: errno)
            close(descriptor)
            throw refusal
        }
        defer { closedir(stream) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw Refusal(code: errno) }
                return names
            }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
        }
    }

    /// What `file` holds, without reading more than `limit` bytes: a file that has grown past the
    /// limit since its size was checked is refused, not cut.
    static func bytes(of file: FileHandle, upTo limit: Int) throws(Refusal) -> Data {
        guard let data = try? file.read(upToCount: limit) ?? Data() else { throw .unreadable }
        guard try status(of: file).st_size <= limit else { throw .tooLarge }
        return data
    }

    // MARK: - Private

    private func place(of file: Fixed) -> String {
        profile + "/" + file.rawValue
    }

    private static func path(_ relative: String, in folder: Folder) throws(Refusal) -> String {
        guard !CleanupPathText.isAbsolute(relative) else { throw .outside }
        return folder.path + "/" + relative
    }

    private static func folder(at path: String, inside limit: String) throws(Refusal) -> Folder {
        let resolved = try resolve(path, inside: limit)
        var status = stat()
        guard lstat(resolved, &status) == 0 else { throw Refusal(code: errno) }
        guard status.st_mode & S_IFMT == S_IFDIR else { throw .missing }
        return Folder(path: resolved)
    }

    /// Follows every link of `path` with `lstat` and `readlink`; `realpath` would open the file to
    /// learn its path. Where the way ends early, the place it reached is judged all the same, so a
    /// path that leads outside says so whether or not anything is there.
    private static func resolve(_ path: String, inside limit: String = "") throws(Refusal) -> String {
        guard !CleanupPathText.containsNUL(path) else { throw .missing }
        let judged = { (refusal: Refusal, place: String) in lies(place, inside: limit) ? refusal : .outside }
        let disk = LiveCleanupFileSystem()
        let resolver = CleanupPathResolver(
            check: { _ in },
            entry: { url in
                var status = stat() // `disk` tells a refused permission from a disk error only in its text
                guard lstat(url.path, &status) == 0 else { throw judged(Refusal(code: errno), url.path) }
                return try disk.entry(at: url)
            },
            destination: disk.symlinkDestination(of:)
        )
        let resolved: String
        do {
            resolved = try resolver.resolve(URL(filePath: path, directoryHint: .notDirectory)).path
        } catch let refusal as Refusal {
            throw refusal
        } catch CleanupFileSystemError.notFound(let place) {
            throw judged(.missing, place)
        } catch {
            throw .unreadable
        }
        guard lies(resolved, inside: limit) else { throw .outside }
        return resolved
    }

    /// Compares whole components, byte by byte: `~/.claude-other` does not lie in `~/.claude`.
    private static func lies(_ place: String, inside limit: String) -> Bool {
        (place + "/").utf8.starts(with: (limit + "/").utf8)
    }

    /// Opens a resolved path without following a link and without waiting for the other end of a
    /// pipe or a device.
    private static func open(_ path: String, _ kind: Int32 = 0) throws(Refusal) -> Int32 {
        let descriptor = Darwin.open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC | kind)
        guard descriptor >= 0 else { throw Refusal(code: errno) }
        return descriptor
    }

    private static func contents(at path: String) throws(Refusal) -> Data {
        let file = FileHandle(fileDescriptor: try open(path), closeOnDealloc: true)
        let opened = try status(of: file)
        guard opened.st_mode & S_IFMT == S_IFREG else { throw .notRegular }
        guard opened.st_size <= sizeLimit else { throw .tooLarge }
        return try bytes(of: file, upTo: sizeLimit)
    }

    private static func status(of file: FileHandle) throws(Refusal) -> stat {
        var status = stat()
        guard fstat(file.fileDescriptor, &status) == 0 else { throw Refusal(code: errno) }
        return status
    }
}

private extension ClaudeProfileFiles.Refusal {
    init(code: Int32) {
        switch code {
        case ENOENT, ENOTDIR: self = .missing
        case EACCES, EPERM: self = .noPermission
        case EOPNOTSUPP: self = .notRegular // what `open` says of a socket
        default: self = .unreadable
        }
    }
}
