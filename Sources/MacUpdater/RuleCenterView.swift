import SwiftUI
import MacUpdaterCore

extension EnvironmentValues {
    @Entry var selectedRule: Binding<RuleSubject?>?
}

extension ScanStore {
    func restoreVisibleUpdates(_ entry: UpdatePolicyEntry) {
        removeRule(entry, message: trf("Usunięto regułę dla %@.", entry.displayName))
    }

    func applyPin(_ request: PinRequest, version: String) {
        pinRule(key: request.key, name: request.name, version: version,
                message: trf("Przypięto %@ do wersji %@.", request.name, version))
    }
}

struct RuleCenterView: View {
    @EnvironmentObject private var scan: ScanStore
    @EnvironmentObject private var policies: UpdatePolicyStore
    @Binding var context: RuleSubject?
    var consents: BackgroundUpdateOptInStore = .shared
    var consentReader = BackgroundUpdateConsentMetadataReader()
    @State var showingConsents = false
    @State private var collapsed = false
    @State private var pin: PinRequest?

    private var catalog: RuleCatalog {
        RuleCatalog(packages: scan.itemCandidates, manual: scan.manualCandidates)
    }

    var body: some View {
        VStack(spacing: WegaLayout.sectionSpacing) {
            ToolMiniBand(title: tr("Reguły aktualizacji"),
                         summary: trf("Reguły: %@ · ukrywają aktualizacje: %@", "\(policies.entries.count)", "\(scan.rulesHidingResults.count)"),
                         action: nil, state: .calm, isCollapsed: collapsed)
            Picker(tr("Widoczność i zgody"), selection: $showingConsents) {
                Text(tr("Wstrzymane aktualizacje")).tag(false)
                Text(tr("Zgody na aktualizacje w tle")).tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            if let notice = scan.ruleUndo {
                RuleUndoToast(notice: notice, onUndo: { scan.undoRuleChange(id: notice.id) },
                              onClose: { scan.dismissRuleUndo(id: notice.id) })
                    .disabled(scan.updating)
            }
            ScrollView {
                if showingConsents {
                    BackgroundUpdateConsentSettingsCard(store: consents, metadataReader: consentReader)
                } else {
                    visibility
                }
            }
        }
        .padding(WegaLayout.listGutter)
        .onGeometryChange(for: Bool.self) { ToolMiniBandLayout.isCollapsed(availableHeight: $0.size.height) } action: { collapsed = $0 }
        .sheet(item: $pin) { request in
            PinVersionSheet(request: request) { scan.applyPin(request, version: $0) }
        }
        .wegaAttention(pin != nil)
    }

    private var visibility: some View {
        let catalog = catalog
        let live = context.flatMap { catalog.current($0.key) }
        let entries = policies.sortedEntries.filter { entry in
            guard let context else { return true }
            return entry.key == context.key || live?.alias == entry.key
        }
        return VStack(alignment: .leading, spacing: 12) {
            if let context {
                HStack {
                    Text(context.name).font(.wega(.headline))
                    Spacer()
                    Button(tr("Wszystkie reguły")) { self.context = nil }.buttonStyle(.link)
                }
                if let live { editor(live, catalog: catalog) }
            }
            WegaCard(padded: false) {
                WegaCardHeader(icon: "eye.slash", title: tr("Wstrzymane aktualizacje"), count: entries.count,
                               caption: tr("Reguły zmieniają widoczność aktualizacji. Nie udzielają zgody na instalację w tle."))
                if entries.isEmpty {
                    Text(context == nil ? tr("Brak reguł. Na liście aktualizacji otwórz „Więcej działań” przy aplikacji.")
                        : tr("Brak reguł dla tej instalacji")).padding(14).foregroundStyle(.secondary)
                } else {
                    PolicyRulesList(entries: entries, onRestore: scan.restoreVisibleUpdates, catalog: catalog)
                        .disabled(scan.updating)
                }
            }
        }
    }

    private func editor(_ subject: RuleSubject, catalog: RuleCatalog) -> some View {
        let ignore = UpdatePolicyEntry(key: subject.key, displayName: subject.name, policy: .ignored)
        return WegaCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(RuleSubject.source(subject.key)).font(.wega(.subheadline)).foregroundStyle(.secondary)
                VersionArrow(from: subject.installed ?? "—", to: subject.offered ?? "—")
                Text(trf("Po wybraniu „Nie aktualizuj” ukryjesz: %@", catalog.affected(by: ignore).joined(separator: ", ")))
                    .font(.wega(.callout))
                HStack {
                    Button(tr("Nie aktualizuj")) { change(subject, skip: false) }
                    if let version = subject.offered, !version.isEmpty {
                        Button(trf("Pomiń wydanie %@", version)) { change(subject, skip: true) }
                    }
                    Button(tr("Przypnij wersję…")) {
                        pin = PinRequest(key: subject.key, name: subject.name, suggestedVersion: subject.installed ?? "")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .disabled(scan.updating || scan.isRefreshing)
    }

    private func change(_ subject: RuleSubject, skip: Bool) {
        guard !scan.updating, !scan.isRefreshing, catalog.current(subject.key) == subject else { return }
        if let item = catalog.packages.first(where: { $0.policyKey == subject.key }) {
            if skip { scan.skipItem(item) } else { scan.ignoreItem(item) }
        } else if let app = catalog.manual.first(where: { $0.policyKey == subject.key }) {
            if skip { scan.skipManual(app) } else { scan.ignoreManual(app) }
        }
    }
}
