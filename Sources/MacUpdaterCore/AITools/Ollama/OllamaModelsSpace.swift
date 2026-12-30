import CryptoKit
import Foundation

/// The free space where Ollama keeps its models. The server does not say where that is, so a folder
/// counts only when the models it lists are found there, written at the times the server gives. A copy
/// made with its times kept passes too, when the server alone knows of the real folder.
public enum OllamaModelsSpace: Equatable, Sendable {
    case folderUnknown
    /// `nil` when the volume does not tell.
    case found(freeBytes: Int64?)

    /// Zero is what some volumes report instead of an answer.
    public var freeBytes: Int64? {
        guard case .found(let bytes?) = self, bytes > 0 else { return nil }
        return bytes
    }

    /// Two folders with the same models are as good as none: one of them is an old copy.
    public static func measured(
        for models: [OllamaModel], among folders: [URL],
        probe: (URL) -> Int64? = { DiskResourceProbe.availableBytes(at: $0) }
    ) -> OllamaModelsSpace {
        let onThisMac = models.filter { $0.kind != .cloudReference }
        guard !onThisMac.isEmpty else { return .folderUnknown }
        let holding = Set(folders.filter { holds(onThisMac, in: $0) }.map { $0.resolvingSymlinksInPath() })
        guard holding.count == 1, let folder = holding.first else { return .folderUnknown }
        // A download is written here, and this folder alone can be a link to another disk.
        let downloads = folder.appending(path: "blobs", directoryHint: .isDirectory)
        return .found(freeBytes: OllamaTransferCost.availableBytes(modelsFolder: downloads, probe: probe))
    }

    // MARK: - Private

    private static func holds(_ models: [OllamaModel], in folder: URL) -> Bool {
        let files = ClaudeProfileFiles(root: folder)
        guard let root = try? files.folder(at: folder.path) else { return false }
        return models.allSatisfy { model in
            guard let time = model.manifestTime, let digest = model.digest?.replacing("sha256:", with: "", maxReplacements: 1).lowercased(),
                  let (path, content) = manifest(of: model.name, files: files, root: root) else { return false }
            // The server gives the time of the link when the manifest is one.
            return OllamaFileTime(ofFileAt: "\(root.path)/\(path)") == time
                && SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined() == digest
        }
    }

    /// The first place that has the file decides, as it does for Ollama.
    private static func manifest(
        of name: String, files: ClaudeProfileFiles, root: ClaudeProfileFiles.Folder
    ) -> (path: String, content: Data)? {
        for path in manifestPaths(of: name) {
            do throws(ClaudeProfileFiles.Refusal) {
                return (path, try files.read(path, in: root))
            } catch {
                guard error == .missing else { return nil }
            }
        }
        return nil
    }

    /// Ollama 0.40 keeps the manifests in `manifests-v2` and still reads those of older versions from
    /// `manifests`. The list leaves out the default registry and its default namespace.
    private static func manifestPaths(of name: String) -> [String] {
        let form = /(?:(?:([A-Za-z0-9_][A-Za-z0-9_.:-]*)\/)?([A-Za-z0-9_][A-Za-z0-9_-]*)\/)?([A-Za-z0-9_][A-Za-z0-9._-]*):([A-Za-z0-9_][A-Za-z0-9._-]*)/
        guard let parts = name.wholeMatch(of: form) else { return [] }
        let publicHosts = ["registry.ollama.ai", "ollama.com"]
        let host = parts.1.map(String.init) ?? publicHosts[0]
        let isPublic = publicHosts.contains(host.lowercased())
        let rest = "\(parts.2 ?? "library")/\(parts.3)/\(parts.4)"
        let current = isPublic ? publicHosts[1] : host.replacing(":", with: "%3A")
        return ["manifests-v2/\(current)/\(rest)"] + (isPublic ? publicHosts : [host]).map { "manifests/\($0)/\(rest)" }
    }
}
