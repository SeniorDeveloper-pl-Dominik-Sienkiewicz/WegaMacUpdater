import Foundation

/// Gives each self-update download a private folder of its own, so no other process can
/// plant or swap a file at a path the app and the helper both know in advance.
enum SelfUpdateDownloadFolder {
    static let prefix = "wega-selfupdate-"

    static func place(_ downloaded: URL, named name: String, under base: URL) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let folder = base.appendingPathComponent("\(prefix)\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        do {
            let destination = folder.appendingPathComponent(name)
            try FileManager.default.moveItem(at: downloaded, to: destination)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func discard(_ package: URL, under base: URL, removingBareFile: Bool) {
        let folder = package.deletingLastPathComponent()
        if folder.lastPathComponent.hasPrefix(prefix),
           folder.deletingLastPathComponent().standardizedFileURL == base.standardizedFileURL {
            try? FileManager.default.removeItem(at: folder)
        } else if removingBareFile {
            try? FileManager.default.removeItem(at: package)
        }
    }
}
