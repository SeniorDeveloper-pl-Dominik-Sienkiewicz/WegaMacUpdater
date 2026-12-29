import Foundation
import MacUpdaterCore

/// The extensions of VS Code and Cursor, read from the files the editors keep.
struct AIToolsEditorSource: AIToolsSourceProviding {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser

    var source: AIToolsSource { .editorExtensions }

    func read() async -> AIToolsSourceReading {
        let reports = await EditorExtensionReader(home: home).read()
        return AIToolsSourceReading { AIToolsEditorText.page(reports) }
    }
}
