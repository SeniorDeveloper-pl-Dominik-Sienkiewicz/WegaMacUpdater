import SwiftUI
import MacUpdaterCore

struct InventoryCheckPresentation {
    let app: ApplicationInfo
    let status: InstallationCheckStatus
    let evidence: InstallationEvidence
    private let policies: [String: UpdatePolicy]
    let check: InstallationCheck?
    var serviceVendor: ServiceVendorUpdateProfile? { ServiceVendorUpdateProfile.profile(for: app) }
    var vendorAppURL: URL? { serviceVendor != nil && app.path.isFileURL ? app.path : nil }

    init(app: ApplicationInfo, check: InstallationCheck?, policies: [String: UpdatePolicy], now: Date = Date()) {
        self.app = app
        self.policies = policies
        let matches = check.map { InstallationIdentity(path: $0.path) == app.installation && $0.bundleIdentifier == app.bundleIdentifier } ?? false
        self.check = matches ? check : nil
        status = self.check?.status(for: app, policies: policies, now: now) ?? .notChecked
        evidence = InstallationEvidence(app: app, check: self.check, status: status)
    }

    var title: String {
        if status == .updateAvailable, check?.sources.contains(where: { $0.outcome == .failed }) == true {
            return tr("Aktualizacja; skan niepełny")
        }
        if status == .notChecked, check?.unconfirmedCaskToken != nil {
            return tr("Powiązanie z Homebrew niepotwierdzone")
        }
        if serviceVendor != nil, status == .notChecked || status == .noSource {
            return tr("Aktualizator producenta — brak potwierdzenia")
        }
        switch status {
        case .notChecked: return tr("Brak potwierdzenia")
        case .current: return tr("Sprawdzona — aktualna")
        case .updateAvailable: return tr("Dostępna aktualizacja")
        case .failed: return tr("Skan niepełny")
        case .noSource: return tr("Brak rozpoznanego źródła")
        case .excluded:
            let reasons = check?.sources.compactMap(ruleLabel) ?? []
            return Set(reasons).count == 1 ? reasons[0] : tr("Ukryte przez Twoją regułę")
        case .stale: return tr("Wynik nieaktualny")
        }
    }

    private func ruleLabel(_ source: InstallationSourceCheck) -> String? {
        guard status != .stale, let policy = check?.suppressingPolicy(for: source, policies: policies) else { return nil }
        switch policy {
        case .ignored: return tr("Ignorowane")
        case .skipped(let version): return trf("Pominięta wersja %@", version)
        case .pinned(let version): return trf("Przypięte do %@", version)
        }
    }

    var explanation: String? {
        switch status {
        case .updateAvailable: return nil
        case .excluded: return tr("Sprawdź reguły aktualizacji tej instalacji.")
        case .stale: return tr("Wynik ma ponad dobę, pochodzi z przyszłości lub dotyczy innej wersji. Uruchom skan aktualizacji.")
        case .current: return tr("Sprawdzone źródła nie zgłosiły nowszej wersji.")
        case .failed: return tr("Nie uzyskałam pełnej odpowiedzi. Ponów skan aktualizacji.")
        case .noSource: return tr("Nie znalazłam źródła. Sprawdź aktualizacje w aplikacji lub na stronie producenta.")
        case .notChecked:
            if serviceVendor != nil { return tr("Sprawdź wersję w aktualizatorze producenta.") }
            if check?.unconfirmedCaskToken != nil {
                return tr("Brak jednoznacznego potwierdzenia tej instalacji. Wynik casku nie potwierdza aktualności tej kopii.")
            }
            return tr("Uruchom skan aktualizacji. Samo odświeżenie spisu nie sprawdza wersji.")
        }
    }

    func sourceDetail(_ source: InstallationSourceCheck) -> String {
        let version = source.outcome == .outdated ? source.availableVersion : nil
        return [tr(source.source), sourceLabel(source.outcome), version, ruleLabel(source)].compactMap { $0 }.joined(separator: " · ")
    }

    private func sourceLabel(_ outcome: InstallationSourceCheck.Outcome) -> String {
        switch outcome {
        case .current: tr("aktualna")
        case .outdated: tr("dostępna aktualizacja")
        case .failed: tr("źródło nie odpowiedziało poprawnie")
        case .notChecked: tr("brak wyniku dla tej instalacji")
        }
    }

    var needsAttention: Bool {
        evidence.conflict != nil || status.needsAttention || check?.sources.contains(where: { $0.outcome == .failed || $0.outcome == .notChecked }) == true
    }
}

/// Which installation checks Inventory's statuses read: the background round's when it is newer
/// than the window's scan, the window's otherwise, one per installation.
enum InventoryCheckSource {
    static func checksByPath(
        scan: [InstallationCheck], scanCheckedAt: Date?, background: MenuBarScanResult?
    ) -> [InstallationIdentity: InstallationCheck] {
        let checks = (background?.scannedAt ?? .distantPast) > (scanCheckedAt ?? .distantPast)
            ? background?.installationChecks ?? [] : scan
        return Dictionary(checks.map { (InstallationIdentity(path: $0.path), $0) }, uniquingKeysWith: { _, last in last })
    }
}

/// The row's state chip. Pressing it shows where the state came from and when it was checked.
struct InventoryCheckCell: View {
    let presentation: InventoryCheckPresentation
    let chip: InventoryStatusChip
    @State private var showsDetails = false

    var body: some View {
        Button { showsDetails.toggle() } label: {
            HStack(spacing: 6) {
                if let variant = chip.badgeVariant {
                    WegaBadge(label: chip.label, variant: variant)
                } else {
                    WegaBadge(label: chip.label, color: .secondary)
                }
                if chip.tone == .inProgress {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Color.wegaHoneyFill)
                        .frame(width: 36)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .help(tr("Źródła i czas ostatniego sprawdzenia"))
        .popover(isPresented: $showsDetails) {
            VStack(alignment: .leading, spacing: 10) {
                Text(presentation.title).font(.wega(.headline))
                Text(presentation.evidenceSummary)
                if let note = presentation.conflictNote { Label(note, systemImage: "exclamationmark.triangle") }
                if let explanation = presentation.explanation { Text(explanation) }
                if let check = presentation.check {
                    Text(trf("Ostatnia próba: %@", check.checkedAt.formatted(date: .abbreviated, time: .shortened)))
                    Text(trf("Ostatnie pełne sprawdzenie: %@", check.lastSuccessfulCheck?.formatted(date: .abbreviated, time: .shortened) ?? "—"))
                    ForEach(Array(check.sources.enumerated()), id: \.offset) { _, source in
                        Text(presentation.sourceDetail(source))
                    }
                    if let token = check.unconfirmedCaskToken {
                        Text(trf("Możliwe źródło: Homebrew (%@)", token))
                        if presentation.status != .notChecked {
                            Text(tr("Brak jednoznacznego potwierdzenia tej instalacji. Wynik casku nie potwierdza aktualności tej kopii."))
                                .font(.wega(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    Text((check.path.path as NSString).abbreviatingWithTildeInPath)
                        .font(.wega(.caption)).textSelection(.enabled)
                }
                if let profile = presentation.serviceVendor {
                    Divider()
                    Text(profile.name).font(.wega(.headline))
                    if let product = BitdefenderSupport.status(for: presentation.app) {
                        Text(trf("Wersja produktu: %@", product.installedProductVersion ?? "—"))
                        Text(trf("Build produktu: %@", product.installedProductBuild ?? "—"))
                        Text(tr("Aktualność produktu: niepotwierdzona")).font(.wega(.caption))
                        Text(tr("Aktualność sygnatur: niepotwierdzona")).font(.wega(.caption))
                    }
                    ServiceVendorUpdateControls(profile: profile, appURL: presentation.vendorAppURL)
                }
                if MicrosoftAutoUpdateSupport.applicationID(for: presentation.app) != nil {
                    Divider()
                    MicrosoftAutoUpdateControls(app: presentation.app,
                        evidence: presentation.status == .stale ? nil : presentation.check?.microsoftAutoUpdate)
                }
                Text(tr("Status pochodzi ze sprawdzania aktualizacji. Odświeżenie spisu tylko odczytuje zainstalowane aplikacje."))
                    .font(.wega(.caption)).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(width: 350, alignment: .leading)
        }
    }
}
