import Foundation

extension ProtectedLocationGuard {
    /// Why a folder is not to be read.
    public enum Refusal: Error, Equatable, Sendable {
        case protectedLocation
        case noPermission
        /// Links that never end, or any other failure to follow the way to it.
        case unreadable
    }

    /// Where the folder really lies with every link followed. Reading it must not reach a protected
    /// location; nothing in such a place is touched on the way. A folder that is not there is judged by
    /// its path.
    public func readablePlace(of url: URL) throws(Refusal) -> URL {
        do {
            let place = try GuardedCleanupFileSystem(base: LiveCleanupFileSystem(), guard: self).realpath(url)
            try checkSubtree(place)
            return place
        } catch CleanupFileSystemError.notFound {
            guard (try? checkSubtree(url)) != nil else { throw .protectedLocation }
            return url
        } catch CleanupFileSystemError.protectedLocation {
            throw .protectedLocation
        } catch {
            throw Self.isDenied(url) ? .noPermission : .unreadable
        }
    }

    /// The file system reports the failure as text only, so the system is asked for the number.
    private static func isDenied(_ url: URL) -> Bool {
        var status = stat()
        return stat(url.path, &status) != 0 && (errno == EACCES || errno == EPERM)
    }
}
