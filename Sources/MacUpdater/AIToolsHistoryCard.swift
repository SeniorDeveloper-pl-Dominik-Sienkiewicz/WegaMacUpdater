import MacUpdaterCore
import SwiftUI

/// One operation on an AI tool in the history, beside the cards of app updates.
struct AIToolsHistoryCard: View {
    @Environment(\.calendar) private var calendar
    let entry: AIToolsHistoryDay.Entry
    let text: AIToolsHistoryText

    var body: some View {
        WegaCard(padded: false) {
            WegaCardHeader(icon: "puzzlepiece", title: text.heading) {
                Text(entry.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened,
                                                           locale: Locale(identifier: LocalizedStrings.current.rawValue),
                                                           calendar: calendar, timeZone: calendar.timeZone)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(text.name).font(.wega(.body, weight: .semibold))
                Text(text.detail).font(.wega(.caption)).foregroundStyle(.secondary)
                Label(text.outcome.status, systemImage: icon).font(.wega(.subheadline)).foregroundStyle(tint)
                if let note = text.outcome.note {
                    Text(note)
                        .font(.wega(.caption))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var icon: String {
        switch text.outcome.tone {
        case .good: "checkmark.circle"
        case .uncertain: "questionmark.circle"
        case .bad: "xmark.circle"
        }
    }

    private var tint: Color {
        switch text.outcome.tone {
        case .good: .wegaSuccess
        case .uncertain: .wegaCaramel
        case .bad: .wegaDanger
        }
    }
}
