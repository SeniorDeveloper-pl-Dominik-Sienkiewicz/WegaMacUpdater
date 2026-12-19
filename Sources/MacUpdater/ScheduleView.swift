import SwiftUI
import MacUpdaterCore

extension CheckInterval {
    var scheduleTitle: String {
        switch self {
        case .off: tr("Wyłączone")
        case .hourly: tr("Co godzinę")
        case .every6Hours: tr("Co 6 godzin")
        case .daily: tr("Codziennie")
        }
    }
}

struct ScheduleView: View {
    @ObservedObject var agent: MenuBarAgent = .shared
    @State private var collapsed = false

    var body: some View {
        VStack(spacing: WegaLayout.sectionSpacing) {
            ToolMiniBand(title: tr("Harmonogram"), summary: agent.interval.scheduleTitle,
                         action: nil, state: .calm, isCollapsed: collapsed)
            ScrollView {
                ScheduleSettingsCard(agent: agent)
            }
        }
        .padding(WegaLayout.listGutter)
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { collapsed = $0 }
    }
}

struct ScheduleSettingsCard: View {
    @ObservedObject var agent: MenuBarAgent = .shared
    @ObservedObject private var clock = DayClock.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        WegaCard(padded: false) {
            WegaCardHeader(icon: "calendar.badge.clock", title: tr("Sprawdzaj automatycznie"))
            VStack(alignment: .leading, spacing: 12) {
                Picker(tr("Sprawdzaj automatycznie"), selection: $agent.interval) {
                    ForEach(CheckInterval.allCases) { interval in
                        Text(interval.scheduleTitle).tag(interval)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Divider()
                LabeledContent(tr("Ostatnia kontrola"), value: last)
                LabeledContent(tr("Przewidywana kontrola"), value: next)
                Divider()
                Text(tr("Wega sprawdza aktualizacje, gdy działa, także po zamknięciu okna. Częstotliwość nie zmienia zgód na instalacje ani uruchamiania przy logowaniu."))
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    SettingsRoute.shared.open(.launchAtLogin, with: openSettings)
                } label: {
                    Label(tr("Uruchamiaj przy logowaniu"), systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.link)
            }
            .padding(14)
        }
    }

    private var last: String {
        guard let date = agent.lastCheck else { return tr("Jeszcze nie sprawdzano") }
        return CheckedAtCopy.day(date, now: clock.now)
    }

    private var next: String {
        guard agent.interval.isAutomatic else { return tr("Wyłączone") }
        let now = clock.now
        guard let date = agent.nextScheduledCheck(now: now) else { return tr("Sprawdzam…") }
        return date <= now ? tr("Przy najbliższej próbie") : CheckedAtCopy.day(date, now: now)
    }
}
