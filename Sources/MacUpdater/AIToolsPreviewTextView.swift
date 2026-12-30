import MacUpdaterCore
import SwiftUI

/// The two collapsed parts under the list of changes. Everything from other people is shown with
/// `Text(verbatim:)`, so nothing in it is read as Markdown or becomes a link.
struct AIToolsPreviewTextView: View {
    let plan: AIToolsOperationPlan
    let store: AIToolsUpdateStore

    private static var areaHeight: CGFloat { 200 }
    /// "No linguistic content". Text in a language gets a hyphen where a long word breaks, and here
    /// it would read as a character of the file. The text itself, and what is copied, stays exact.
    private static let noLanguage = TypesettingLanguage.explicit(.init(languageCode: .init("zxx")))

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            part(.author, title: AIToolsPreviewTextWords.title.author) { author($0) }
            part(.files, title: AIToolsPreviewTextWords.title.files) { files($0) }
        }
    }

    private func part(
        _ part: AIToolsPreviewPart, title: String,
        @ViewBuilder content: @escaping (AIToolsPreviewTextState) -> some View
    ) -> some View {
        WegaDisclosure(isExpanded: Binding(
            get: { store.isOpen(part, of: plan.identity) },
            set: { store.show(part, of: plan, isOpen: $0) }
        )) {
            VStack(alignment: .leading, spacing: 6) {
                content(store.texts[plan.identity] ?? .reading)
            }
            .padding(.top, 6)
        } label: {
            Text(title).font(.wega(.callout, weight: .medium))
        }
    }

    @ViewBuilder private func author(_ state: AIToolsPreviewTextState) -> some View {
        notes(AIToolsPreviewTextWords.authorNotes(state))
        if let words = AIToolsPreviewTextWords.authorText(state) {
            area {
                Text(verbatim: words)
                    .font(.wega(.footnote))
                    .typesettingLanguage(Self.noLanguage)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
        }
    }

    @ViewBuilder private func files(_ state: AIToolsPreviewTextState) -> some View {
        notes(AIToolsPreviewTextWords.fileNotes(state))
        if case .read(let text) = state, !text.files.isEmpty {
            notes(AIToolsPreviewTextWords.legends(text.files))
            area {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(text.files.enumerated()), id: \.offset) { _, file in
                        self.file(file)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder private func file(_ file: AIToolsFileText) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: AIToolsUpdateText.visible(file.name))
                .font(.wega(.footnote, weight: .bold, monospaced: true))
                .typesettingLanguage(Self.noLanguage)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(AIToolsPreviewTextWords.kind(file.kind)).font(.wega(.footnote)).foregroundStyle(.secondary)
            if let note = AIToolsPreviewTextWords.note(file.content) { AIToolsUpdateSentence(note) }
            if let note = AIToolsPreviewTextWords.keptLinesNote(file) { AIToolsUpdateSentence(note) }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        if case .lines(let lines, _) = file.content {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in row(line) }
        }
    }

    private func row(_ line: AIToolsTextLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: AIToolsPreviewTextWords.sign(line))
                .font(.wega(.footnote, weight: .bold, monospaced: true))
                .frame(width: 12)
            Text(verbatim: AIToolsPreviewTextWords.shown(line))
                .font(.wega(.footnote, monospaced: true))
                .foregroundStyle(line.kind == .gap ? .secondary : .primary)
                .typesettingLanguage(Self.noLanguage)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .background(tint(line.kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AIToolsPreviewTextWords.spoken(line))
    }

    private func tint(_ kind: AIToolsTextLine.Kind) -> Color {
        switch kind {
        case .added: Color.green.opacity(0.14)
        case .removed: Color.red.opacity(0.14)
        case .same, .gap: Color.clear
        }
    }

    private func notes(_ sentences: [String]) -> some View {
        ForEach(sentences, id: \.self) { AIToolsUpdateSentence($0) }
    }

    private func area(@ViewBuilder content: @escaping () -> some View) -> some View {
        AIToolsUpdateScroll(maxHeight: Self.areaHeight, content: content)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
