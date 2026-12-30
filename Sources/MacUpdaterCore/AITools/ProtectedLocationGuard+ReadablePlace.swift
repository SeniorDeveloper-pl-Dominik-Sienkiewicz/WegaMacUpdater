import Foundation

extension ProtectedLocationGuard {
    /// Where the folder really lies with every link followed, or `nil` when reading it would reach a
    /// protected location; nothing in such a place is touched on the way. A folder that is not there is
    /// judged by its path.
    public func readablePlace(of url: URL) -> URL? {
        do {
            let place = try GuardedCleanupFileSystem(base: LiveCleanupFileSystem(), guard: self).realpath(url)
            try checkSubtree(place)
            return place
        } catch CleanupFileSystemError.notFound {
            return (try? checkSubtree(url)) == nil ? nil : url
        } catch {
            return nil
        }
    }
}
