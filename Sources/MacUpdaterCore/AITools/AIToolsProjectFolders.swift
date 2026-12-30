import Foundation

/// The project folders whose skills Wega lists. Only a folder the user picked is on the list, so without
/// a stored value it is empty. It is not the list of Cleanup, which has another purpose.
public enum AIToolsProjectFolders {
    public static let defaultsKey = "aiTools.projectFolders"

    public static func folders(from defaults: UserDefaults) -> [URL] {
        (defaults.stringArray(forKey: defaultsKey) ?? []).filter(CleanupPathText.isAbsolute).map(directory)
    }

    /// Refuses a folder that is or leads into a protected location or contains one, so the home folder
    /// cannot be listed. A link can be changed later, so whoever reads a folder asks again.
    public static func add(
        _ url: URL, to defaults: UserDefaults, protectedLocations: ProtectedLocationGuard
    ) -> CleanupProjectRootRejection? {
        guard (try? protectedLocations.readablePlace(of: url)) != nil else { return .protectedLocation }
        let current = folders(from: defaults)
        let candidate = CleanupPathText.components(of: url.path)
        guard !current.contains(where: { CleanupPathText.components(of: $0.path) == candidate }) else {
            return .alreadyListed
        }
        store(current + [directory(url.path)], in: defaults)
        return nil
    }

    public static func remove(_ url: URL, from defaults: UserDefaults) {
        let target = CleanupPathText.components(of: url.path)
        store(folders(from: defaults).filter { CleanupPathText.components(of: $0.path) != target }, in: defaults)
    }

    private static func directory(_ path: String) -> URL {
        URL(filePath: "/" + CleanupPathText.components(of: path).joined(separator: "/"), directoryHint: .isDirectory)
    }

    private static func store(_ folders: [URL], in defaults: UserDefaults) {
        defaults.set(folders.map(\.path), forKey: defaultsKey)
    }
}
