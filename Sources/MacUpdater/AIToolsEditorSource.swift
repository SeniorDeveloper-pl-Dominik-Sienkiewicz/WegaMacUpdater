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

/// Opens an extension's page in the extension manager of its editor, and opens nothing else.
struct AIToolsEditorOpener {
    var opener: any URLOpening = WorkspaceURLOpener()

    /// The address VS Code documents (code.visualstudio.com/docs/configure/command-line); Cursor documents
    /// none. The identifier comes from a file, so only a publisher and a name in the characters that
    /// `vsce` accepts for them make one.
    static func address(_ editor: AIToolsAgent, extensionID: String) -> URL? {
        let publisherAndName = /[A-Za-z0-9][A-Za-z0-9\-]*\.[A-Za-z0-9][A-Za-z0-9\-]*/
        guard editor == .vsCode, extensionID.wholeMatch(of: publisherAndName) != nil else { return nil }
        return URL(string: "vscode:extension/\(extensionID)")
    }

    /// Said under the button before anyone presses it.
    func missingEditorReason(for action: AIToolsSourceAction) -> String? {
        guard case .openInEditor(let editor, let extensionID) = action,
              let address = Self.address(editor, extensionID: extensionID),
              !opener.canOpen(address) else { return nil }
        return AIToolsEditorText.missing(editor)
    }

    /// `nil` once the system took the address, otherwise why nothing opened.
    func open(_ editor: AIToolsAgent, extensionID: String) -> String? {
        guard let address = Self.address(editor, extensionID: extensionID) else {
            return AIToolsEditorText.notOpened(editor)
        }
        guard opener.canOpen(address) else { return AIToolsEditorText.missing(editor) }
        return opener.open(address) ? nil : AIToolsEditorText.notOpened(editor)
    }
}
