import MacUpdaterCore

/// Why the last press of „Otwórz w…” opened nothing, for the text under that button.
struct AIToolsEditorRefusal {
    private var refused: (action: AIToolsSourceAction, reason: String)?

    /// Gives the reason to say aloud. A missing editor is not kept: the panel asks for it anew on every
    /// draw, so its text leaves once the editor is installed.
    mutating func press(_ action: AIToolsSourceAction, with editors: AIToolsEditorOpener = AIToolsEditorOpener()) -> String? {
        guard case .openInEditor(let editor, let extensionID) = action else { return nil }
        let reason = editors.open(editor, extensionID: extensionID)
        refused = editors.missingEditorReason(for: action) == nil ? reason.map { (action, $0) } : nil
        return reason
    }

    func reason(for action: AIToolsSourceAction) -> String? {
        refused?.action == action ? refused?.reason : nil
    }

    mutating func clear() { refused = nil }
}
