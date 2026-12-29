import Foundation

/// The canonical location of a path: every link followed, and the place it ends at judged against
/// the folders it may lie in. Two paths with one canonical location are one thing on disk.
///
/// It reads links and opens no file. `ClaudeProfileFiles` stays the only way to open what it finds.
public struct SkillGroupsCanonicalLocation: Sendable {
    public enum Refusal: Error, Equatable, Sendable {
        /// Nothing is where the path, or a link on its way, leads.
        case broken
        /// The links never end.
        case cycle
        /// The path is not absolute, or leads out of the bounds.
        case outside
        /// A refused permission or a disk error.
        case unreadable
    }

    private let bounds: [String]
    let fileSystem: any CleanupFileSystem

    /// `bounds` are folders of the caller's own choosing, never ones read from data. A link on the
    /// way to one is followed; one that cannot be followed allows nothing.
    public init(bounds: [String], fileSystem: any CleanupFileSystem = LiveCleanupFileSystem()) {
        self.bounds = bounds
        self.fileSystem = fileSystem
    }

    public func resolve(_ path: String) throws(Refusal) -> String {
        guard CleanupPathText.isAbsolute(path), !CleanupPathText.containsNUL(path) else { throw .outside }
        let allowed = bounds.compactMap { try? follow($0).get() }
        // A way that ends early still says where it got to, so a path that leads outside says so
        // whether or not anything is there.
        let isAllowed = { (place: String) in
            allowed.contains { (place + "/").utf8.starts(with: ($0 + "/").utf8) }
        }
        switch follow(path) {
        case .success(let place):
            guard isAllowed(place) else { throw .outside }
            return place
        case .failure(.notFound(let place)):
            throw isAllowed(place) ? .broken : .outside
        case .failure(.symlinkLoop):
            throw .cycle
        case .failure:
            throw .unreadable
        }
    }

    private func follow(_ path: String) -> Result<String, CleanupFileSystemError> {
        let resolver = CleanupPathResolver(
            check: { _ in },
            entry: fileSystem.entry(at:),
            destination: fileSystem.symlinkDestination(of:)
        )
        do {
            return .success(try resolver.resolve(URL(filePath: path, directoryHint: .notDirectory)).path)
        } catch let error as CleanupFileSystemError {
            return .failure(error)
        } catch {
            return .failure(.io(path))
        }
    }
}
