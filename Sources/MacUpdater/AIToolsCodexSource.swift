import Foundation
import MacUpdaterCore

/// The plugins of Codex, read from its files; nothing of Codex is started or changed.
struct AIToolsCodexSource: AIToolsSourceProviding {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser

    var source: AIToolsSource { .codexPlugins }

    func read() async -> AIToolsSourceReading {
        // The reader throws only on cancellation, which the page tells apart from a damaged file.
        let outcome = try? await CodexPluginReader(home: home).read()
        return AIToolsSourceReading { AIToolsCodexText.page(outcome) }
    }
}
