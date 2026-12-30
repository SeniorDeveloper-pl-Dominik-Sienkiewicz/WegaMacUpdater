import Foundation
import Darwin

extension AIToolsSkillLocalChanges {
    enum FileMode: String {
        case file = "100644"
        case executable = "100755"
        case link = "120000"
    }

    struct File {
        let path: String
        let mode: FileMode
        /// For a link, the path it names.
        let content: Data
    }

    struct Snapshot {
        let files: [File]
        /// Git's own data is never read.
        let holdsGitData: Bool
    }

    private static let fileCountLimit = 5000
    private static let totalSizeLimit = 64 * 1024 * 1024

    /// Every file and link under `path`. No link is followed.
    static func snapshot(of path: String) throws(AIToolsSkillNoBasis) -> Snapshot {
        let reader = ClaudeProfileFiles(root: URL(filePath: path, directoryHint: .isDirectory))
        var files: [File] = []
        var size = 0
        var holdsGitData = false
        var pending = [""]
        do {
            let root = try reader.folder(at: path)
            while let directory = pending.popLast() {
                let folder = directory.isEmpty ? root : try reader.folder(directory, in: root)
                for name in try reader.names(in: folder) {
                    guard name != ".git" else {
                        holdsGitData = true
                        continue
                    }
                    let relative = directory.isEmpty ? name : directory + "/" + name
                    var status = stat()
                    guard lstat(root.path + "/" + relative, &status) == 0 else { throw AIToolsSkillNoBasis.unreadable }
                    let file: File
                    switch status.st_mode & S_IFMT {
                    case S_IFDIR:
                        pending.append(relative)
                        continue
                    case S_IFREG:
                        let mode: FileMode = status.st_mode & S_IXUSR == 0 ? .file : .executable
                        file = File(path: relative, mode: mode, content: try reader.read(relative, in: root))
                    case S_IFLNK:
                        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: root.path + "/" + relative)
                        file = File(path: relative, mode: .link, content: Data(destination.utf8))
                    default:
                        throw AIToolsSkillNoBasis.unsupportedContent
                    }
                    files.append(file)
                    size += file.content.count
                    guard files.count <= fileCountLimit, size <= totalSizeLimit else {
                        throw AIToolsSkillNoBasis.unsupportedContent
                    }
                }
            }
        } catch {
            throw error as? AIToolsSkillNoBasis ?? .unreadable
        }
        return Snapshot(files: files, holdsGitData: holdsGitData)
    }
}
