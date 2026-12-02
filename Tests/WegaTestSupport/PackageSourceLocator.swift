import Foundation

/// Locates the repository root (`Package.swift`) regardless of how deeply nested
/// the calling test file is under `Tests/`.
public enum PackageSourceLocator {
    public static func packageRoot(from filePath: String = #filePath) -> URL {
        var dir = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        let fileManager = FileManager.default
        while !fileManager.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
            let parent = dir.deletingLastPathComponent()
            precondition(parent.path != dir.path, "Package.swift not found above \(filePath)")
            dir = parent
        }
        return dir
    }

    public static func read(_ relativePath: String, from filePath: String = #filePath) throws -> String {
        let url = packageRoot(from: filePath).appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
