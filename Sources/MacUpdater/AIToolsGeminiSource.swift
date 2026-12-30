import Foundation
import MacUpdaterCore

/// The extensions of Gemini CLI, read from its files; Gemini CLI is never started.
struct AIToolsGeminiSource: AIToolsSourceProviding {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser

    var source: AIToolsSource { .geminiExtensions }

    func read() async -> AIToolsSourceReading {
        let outcome = await GeminiExtensionReader(home: home).read()
        return AIToolsSourceReading { AIToolsGeminiText.page(outcome) }
    }
}
