import Foundation
import Testing
import WegaTestSupport
@testable import MacUpdaterCore

@Suite("The project folders of AI Tools")
struct AIToolsProjectFoldersTests {
    private let locations = ProtectedLocationGuard(
        home: URL(filePath: "/Users/wega", directoryHint: .isDirectory), mounts: FixedMountTable(["/"])
    )

    private func folder(_ path: String) -> URL {
        URL(filePath: path, directoryHint: .isDirectory)
    }

    @Test func onlyPickedFoldersAreListedAndTheListOfCleanupIsAnotherOne() {
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders")
        defer { teardown() }
        #expect(AIToolsProjectFolders.folders(from: defaults) == [], "no folder is assumed")

        #expect(AIToolsProjectFolders.add(folder("/Users/wega/code/gone"), to: defaults, protectedLocations: locations) == nil)
        #expect(AIToolsProjectFolders.add(folder("/Users/wega/Dev/app"), to: defaults, protectedLocations: locations) == nil)
        #expect(AIToolsProjectFolders.folders(from: defaults).map(\.path) == ["/Users/wega/code/gone", "/Users/wega/Dev/app"],
                "a folder that does not exist stays listed")
        #expect(defaults.object(forKey: CleanupProjectRoots.defaultsKey) == nil)

        AIToolsProjectFolders.remove(folder("/Users/wega/code/gone/"), from: defaults)
        #expect(AIToolsProjectFolders.folders(from: defaults).map(\.path) == ["/Users/wega/Dev/app"])
    }

    @Test(arguments: ["/Users/wega", "/Users/wega/Documents/app", "/Users/wega/Library", "/Volumes/x", "/"])
    func aProtectedLocationIsRefused(_ path: String) {
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders-protected")
        defer { teardown() }

        #expect(AIToolsProjectFolders.add(folder(path), to: defaults, protectedLocations: locations) == .protectedLocation)
        #expect(defaults.object(forKey: AIToolsProjectFolders.defaultsKey) == nil, "a refused folder stores nothing")
    }

    @Test func aFolderReachedThroughALinkIntoAProtectedPlaceIsRefused() throws {
        let home = try CleanupTempHome()
        try home.directory("Documents/work")
        try home.symlink("work", to: home.url("Documents/work").path)
        try home.directory("code/app")
        try home.symlink("app", to: home.url("code/app").path)
        let locations = ProtectedLocationGuard(home: home.home, mounts: LiveMountTable())
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders-link")
        defer { teardown() }

        #expect(AIToolsProjectFolders.add(home.url("work"), to: defaults, protectedLocations: locations) == .protectedLocation)
        #expect(locations.readablePlace(of: home.url("work")) == nil)
        #expect(locations.readablePlace(of: home.url("app"))?.path
                == home.url("code/app").path)
        #expect(locations.readablePlace(of: home.url("gone")) != nil)
    }

    @Test func theSameFolderIsNotListedTwice() {
        let (defaults, teardown) = TestDefaults.isolated("ai-tools-project-folders-twice")
        defer { teardown() }

        #expect(AIToolsProjectFolders.add(folder("/Users/wega/app"), to: defaults, protectedLocations: locations) == nil)
        #expect(AIToolsProjectFolders.add(folder("/Users/wega/app/"), to: defaults, protectedLocations: locations) == .alreadyListed)
        #expect(AIToolsProjectFolders.add(folder("/Users/wega/app2"), to: defaults, protectedLocations: locations) == nil)
        #expect(AIToolsProjectFolders.folders(from: defaults).map(\.path) == ["/Users/wega/app", "/Users/wega/app2"])
    }
}
