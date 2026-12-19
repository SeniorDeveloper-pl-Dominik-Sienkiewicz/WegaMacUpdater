import SwiftUI
import MacUpdaterCore

struct UpdateHistoryCard: View {
    @Environment(\.calendar) private var calendar
    let event: UpdateHistoryTimeline.Event
    let copies: [UndoableUpdate]
    let now: Date
    var onDiagnostics: ((HistoryDiagnostics) -> Void)?
    let onCopies: () -> Void
    let onUndo: (UndoableUpdate) -> Void

    private var heading: (title: String, icon: String) {
        switch event.restoration {
        case .manual: return (tr("Przywrócono ręcznie"), "arrow.uturn.backward")
        case .automatic: return (tr("Przywrócono automatycznie"), "shield")
        case .failed: return (tr("Nie udało się przywrócić kopii"), "exclamationmark.triangle")
        case nil:
            switch event.trigger {
            case .manual: return (tr("Aktualizacja ręczna"), "hand.tap")
            case .background: return (tr("Aktualizacja w tle"), "moon")
            case .external: return (tr("Zmiana poza Wegą"), "arrow.up.right.square")
            }
        }
    }

    var body: some View {
        WegaCard(padded: false) {
            WegaCardHeader(icon: heading.icon, tint: event.restoration == .failed ? .wegaDanger : .wegaHoney,
                           title: heading.title, count: event.restoration == nil ? event.items.count : nil) {
                Text(timestamp(event.date, dateStyle: .omitted))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if event.items.isEmpty {
                Text(tr("Bez zapisanych pozycji")).foregroundStyle(.secondary).padding(12)
            }
            ForEach(event.items.indices, id: \.self) { index in
                if index > 0 { Divider().padding(.horizontal, 12) }
                row(event.items[index])
            }
        }
    }

    private func row(_ item: UpdateJournalItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.wega(.body, weight: .semibold))
                Text([source(item.kind), version(item)].compactMap { $0 }.joined(separator: " · "))
                    .font(.wega(.caption)).foregroundStyle(.secondary)
                if event.restoration == nil {
                    let result = status(item.phase)
                    Label(result.text, systemImage: result.icon)
                        .font(.wega(.subheadline)).foregroundStyle(result.tint)
                }
                if event.restoration == nil, case .undo(let copy) = action(item) {
                    Text(trf("kopia do %@", timestamp(copy.expiresAt, dateStyle: .abbreviated))
                         + " · " + tr("Tylko aplikacja, bez jej danych"))
                        .font(.wega(.caption)).foregroundStyle(.secondary)
                    RollbackScopeNotice(scope: copy.rollbackScope, compact: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if let onDiagnostics, event.restoration == .failed || (event.restoration == nil && item.phase != .succeeded) {
                Button(tr("Logi")) {
                    let identifier = event.ambiguousTokens.contains(item.name) ? nil : item.operationID
                    onDiagnostics(HistoryDiagnostics(operationID: identifier, token: item.name))
                }
                    .buttonStyle(.link)
            }
            if event.restoration == nil {
                switch action(item) {
                case .undo(let copy):
                    Button(tr("Cofnij")) { onUndo(copy) }.buttonStyle(WegaSecondaryButtonStyle())
                case .copies:
                    Button(tr("Dostępne kopie"), action: onCopies).buttonStyle(.link)
                case .unavailable:
                    EmptyView()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func timestamp(_ date: Date, dateStyle: Date.FormatStyle.DateStyle) -> String {
        date.formatted(Date.FormatStyle(date: dateStyle, time: .shortened, locale: Locale(identifier: LocalizedStrings.current.rawValue),
                                        calendar: calendar, timeZone: calendar.timeZone))
    }

    private func action(_ item: UpdateJournalItem) -> UpdateHistoryTimeline.Action {
        event.action(for: item, copies: copies, now: now)
    }

    private func source(_ kind: String) -> String {
        switch kind {
        case "cask", "formula": "Homebrew"
        case "mas", "appStore": "Mac App Store"
        case "manual": tr("U producenta")
        default: kind
        }
    }

    private func version(_ item: UpdateJournalItem) -> String? {
        if event.restoration == .failed { return nil }
        if event.restoration != nil || item.phase == .rolledBack || item.phase == .publisherChangedAndRolledBack {
            return item.previousVersion.map { trf("Przywrócona wersja: %@", $0) }
        }
        switch (item.previousVersion, item.installedVersion) {
        case let (from?, to?): return "\(from) → \(to)"
        case let (from?, nil): return trf("Poprzednia wersja: %@", from)
        case let (nil, to?): return trf("Zainstalowana wersja: %@", to)
        default: return nil
        }
    }

    private struct Status {
        let text: String
        let icon: String
        let tint: Color

        init(_ text: String, _ icon: String, _ tint: Color) {
            self.text = text
            self.icon = icon
            self.tint = tint
        }
    }

    private func status(_ phase: UpdateJournalItem.Phase) -> Status {
        switch phase {
        case .succeeded: .init(tr("Zaktualizowano"), "checkmark.circle", .wegaSuccess)
        case .unconfirmed: .init(tr("Brak potwierdzenia"), "questionmark.circle", .wegaCaramel)
        case .stillOutdated: .init(tr("Nadal nieaktualne"), "exclamationmark.circle", .wegaCaramel)
        case .executionFailed: .init(tr("Nie udało się zainstalować"), "xmark.circle", .wegaDanger)
        case .rolledBack: .init(tr("Przywrócono automatycznie"), "arrow.uturn.backward", .wegaCaramel)
        case .rollbackFailed: .init(tr("Nie udało się przywrócić kopii"), "exclamationmark.triangle", .wegaDanger)
        case .publisherChanged: .init(tr("Sprawdź wydawcę"), "checkmark.shield", .wegaCaramel)
        case .publisherChangedAndRolledBack:
            .init(tr("Przywrócono automatycznie") + " · " + tr("Zmienił się podpis producenta"), "shield", .wegaCaramel)
        case .blockedBeforeUpgrade: .init(tr("Zablokowano przed instalacją"), "lock", .wegaDanger)
        }
    }
}
