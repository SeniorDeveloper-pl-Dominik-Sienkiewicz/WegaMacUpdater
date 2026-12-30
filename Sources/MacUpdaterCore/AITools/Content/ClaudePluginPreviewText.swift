import Foundation

/// Reads the words behind a planned update of a Claude Code plugin: from the installed folder and the
/// folder of the catalog copy on this Mac, the same two the plan was compared from.
public struct ClaudePluginPreviewText: Sendable {
    typealias FileTexts = @Sendable (
        ClaudeProfileFiles.Folder, ClaudeProfileFiles.Folder, ClaudeProfileFiles
    ) -> (files: [AIToolsFileText], isComplete: Bool)

    private let planning: AIToolsClaudePlanning
    private let fileTexts: FileTexts

    public init(planning: AIToolsClaudePlanning) {
        self.init(planning: planning, fileTexts: { ContentTextDifference.files(from: $0, to: $1, files: $2) })
    }

    init(planning: AIToolsClaudePlanning, fileTexts: @escaping FileTexts) {
        self.planning = planning
        self.fileTexts = fileTexts
    }

    /// `nil` when the new content is not on this Mac, or the folders no longer give what `plan` says.
    /// A cancelled reading stops at its next step and gives `nil` too.
    public func text(for plan: AIToolsOperationPlan) async -> AIToolsPreviewText? {
        let text = await read(plan)
        guard !Task.isCancelled else { return nil }
        WegaLog.info(.scanner, Self.logLine(for: text))
        return text
    }

    private func read(_ plan: AIToolsOperationPlan) async -> AIToolsPreviewText? {
        let files = planning.reader.files
        let list = try? planning.reader.pluginList(commandFound: false)
        let installs = list?.entries.filter { $0.id == .plugin(plan.identity) } ?? []
        guard let place = planning.catalogPlace(of: plan.identity),
              let target = place.pluginFolder(files: files),
              let installed = installs.agreed.flatMap(planning.folder(of:)),
              !Task.isCancelled else { return nil }
        let texts = fileTexts(installed, target, files)
        guard !Task.isCancelled else { return nil }
        let candidate: String? = if case .version(let version) = plan.candidate { version } else { nil }
        let release = ContentReleaseText.read(
            in: target, files: files, installedVersion: plan.installed.version, candidateVersion: candidate
        )
        guard !Task.isCancelled else { return nil }
        // Asked after the reading, so that what changed meanwhile is not shown as the plan's.
        guard plan.differences(from: try? await planning.plan(for: plan.identity)).isEmpty else { return nil }
        return AIToolsPreviewText(
            release: release, files: texts.files, isComplete: texts.isComplete && !place.entryHoldsContent
        )
    }

    /// No name, path or text.
    private static func logLine(for text: AIToolsPreviewText?) -> String {
        guard let text else { return "Claude Code plugin preview text: not available" }
        let release = switch text.release {
        case .described: "described"
        case .notDescribed: "not described"
        case .unreadable: "unreadable"
        }
        return "Claude Code plugin preview text: release \(release), \(text.files.count) files, "
            + "complete \(text.isComplete ? "yes" : "no")"
    }
}
