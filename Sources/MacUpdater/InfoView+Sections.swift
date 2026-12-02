import SwiftUI
import AppKit
import MacUpdaterCore

extension InfoView {
    // MARK: - Unverified endpoints overlay (SEC-08)

    /// SEC-08 — an endpoints overlay applied without a valid signature reshapes every URI the app
    /// talks to. Its use is logged, but a log line is not visible to the user, so its presence is
    /// surfaced here as a first-class warning. Renders nothing when no unverified overlay is active.
    @ViewBuilder
    var unverifiedOverlayCard: some View {
        if AppEndpoints.overlayStatus.isUnverifiedOverlayActive {
            WegaCard {
                VStack(alignment: .leading, spacing: 0) {
                    WegaCardHeader(icon: "exclamationmark.shield.fill", tint: Color.wegaDanger,
                                   title: tr("Nieweryfikowana konfiguracja endpointów")) {
                        WegaBadge(label: tr("Niezweryfikowany"), variant: .danger)
                    }

                    Text(tr("W Application Support znaleziono plik endpoints.json bez ważnego podpisu. Wega zastosowała go zgodnie z polityką, ale nie mogła zweryfikować jego pochodzenia — sprawdź, czy to Twoja zmiana."))
                        .font(.wega(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            }
        }
    }

    // MARK: - App card

    var appCard: some View {
        WegaCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    WegaIcon(size: 56, radius: 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("WegaMacUpdater")
                            .font(.wega(.title, weight: .bold))
                        HStack(spacing: 16) {
                            LabeledValue(label: tr("Wersja"), value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? AppMetadata.version)
                            LabeledValue(label: tr("Build"), value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—")
                        }
                    }
                    Spacer()
                }
                .padding(14)

                Divider().opacity(0.5)

                selfUpdateRow
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                SettingsCardHint(text: cardHints[.selfUpdate])
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                selfUpdateNotes
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                Divider().opacity(0.5)

                HStack(spacing: 8) {
                    Text(tr("Architected & Developed by"))
                        .font(.wega(.callout))
                        .foregroundStyle(.secondary)
                    Link("Dominik Sienkiewicz", destination: AppEndpoints.shared.authorLinkedInURL)
                        .font(.wega(.callout, weight: .semibold))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 2)

                Text("Principal AI Engineer · Full Stack Architect")
                    .font(.wega(.subheadline))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                Divider().opacity(0.5)

                HStack(spacing: 16) {
                    Link("GitHub", destination: AppEndpoints.shared.projectRepositoryURL)
                        .font(.wega(.body))
                    Button(tr("Zgłoś błąd")) { reportController = BugReportController(entries: []) }
                        .buttonStyle(.link)
                        .font(.wega(.body))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .id(SettingsCard.selfUpdate)
    }

    // MARK: - Diagnostics card

    var diagnosticsCard: some View {
        WegaCard {
            VStack(alignment: .leading, spacing: 0) {
                WegaCardHeader(icon: "stethoscope", title: tr("Diagnostyka systemu"))

                if let d = diagnostics {
                    VStack(alignment: .leading, spacing: 0) {
                        DiagRow(label: "Homebrew", required: true, value: d.brewVersion)
                        Divider().opacity(0.3).padding(.leading, 30)
                        DiagRow(label: "mas-cli", required: false, value: d.masVersion)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                } else {
                    HStack {
                        ProgressView().controlSize(.small)
                        Spacer()
                    }
                    .padding(14)
                }

                Divider().opacity(0.5)
                diagnosticsExportRow
            }
        }
    }

    /// OBS-02 — one action that packages everything a bug report needs, so filing one stops
    /// meaning "copy the log, find the version, remember which managers you have".
    private var diagnosticsExportRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    Task { await diagnosticsExport.export() }
                } label: {
                    Label(tr("Eksportuj diagnostykę"), systemImage: "shippingbox")
                }
                .disabled(diagnosticsExport.isExporting)

                if diagnosticsExport.isExporting {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }

            Text(tr("Zapisuje paczkę zip z oboma plikami logów, wersjami, wykrytymi menedżerami, statusem harmonogramu i historią aktualizacji. Ścieżki, tokeny i nazwy użytkownika są zastąpione znacznikami; nic nie jest nigdzie wysyłane."))
                .font(.wega(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DiagnosticsExportStatusRow(controller: diagnosticsExport)
        }
        .padding(14)
    }

    // MARK: - App catalog

    /// Lets the user pull the latest `AppCatalog` overlay on demand (the app also
    /// refreshes it on launch). The catalog loads once per process, so a fetched
    /// update takes effect on the next launch — the status text says so.
    var catalogCard: some View {
        WegaCard {
            VStack(alignment: .leading, spacing: 0) {
                WegaCardHeader(icon: "books.vertical", title: tr("Katalog aplikacji"))

                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Wega pobiera mapowania aplikacji (repozytoria GitHub, kody IDE JetBrains, feedy Sparkle) z sieci, więc nowe aplikacje są obsługiwane bez aktualizacji Wegi. Zmiany zastosują się po ponownym uruchomieniu."))
                        .font(.wega(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button {
                            Task { await refreshCatalog() }
                        } label: {
                            if catalogRefreshing {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(tr("Odśwież katalog"), systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(catalogRefreshing)
                        .controlSize(.small)

                        if let outcome = catalogOutcome, !catalogRefreshing {
                            catalogStatus(outcome)
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    @ViewBuilder
    private func catalogStatus(_ outcome: CatalogRefresher.Outcome) -> some View {
        switch outcome {
        case .updated:
            catalogStatusLabel(tr("Zaktualizowano — zrestartuj Wegę, aby zastosować."),
                               icon: "checkmark.circle.fill", color: .green)
        case .notModified:
            catalogStatusLabel(tr("Katalog jest aktualny."),
                               icon: "checkmark.circle", color: .secondary)
        case .invalid:
            catalogStatusLabel(tr("Pobrany katalog był nieprawidłowy — pominięto."),
                               icon: "exclamationmark.triangle.fill", color: .orange)
        case .signatureMismatch:
            // F5(d) — the body is a catalog, but its signature does not match it. We cannot
            // tell tampering from a CDN that paired a fresh JSON with a cached `.sig`, so the
            // wording describes what happened, not who to blame, and the old catalog stays.
            catalogStatusLabel(tr("Podpis nie pasuje do katalogu — zachowano poprzedni."),
                               icon: "exclamationmark.shield.fill", color: .orange)
        case .replayRejected:
            // SEC-07 — correctly signed, but older than what this Mac already trusts. That is
            // what a rollback attack looks like from here, and also what a mis-published
            // catalog looks like; the wording states the fact and keeps the newer catalog.
            catalogStatusLabel(tr("Serwer podał starszy katalog niż zainstalowany — odrzucono."),
                               icon: "exclamationmark.shield.fill", color: .orange)
        case .unsupportedSchema:
            catalogStatusLabel(tr("Katalog w nowszym formacie — zaktualizuj Wegę."),
                               icon: "arrow.up.circle.fill", color: .orange)
        case .failed:
            catalogStatusLabel(tr("Nie udało się pobrać katalogu — sprawdź połączenie."),
                               icon: "exclamationmark.triangle.fill", color: .orange)
        }
    }

    private func catalogStatusLabel(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.wega(.subheadline))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func refreshCatalog() async {
        await operations.refreshCatalog()
    }

    // MARK: - Licenses card

    var licensesCard: some View {
        WegaCard {
            VStack(alignment: .leading, spacing: 0) {
                WegaCardHeader(icon: "doc.text", title: tr("Zewnętrzne narzędzia"))

                VStack(alignment: .leading, spacing: 0) {
                    LicenseRow(name: "Homebrew", license: "BSD 2-Clause", url: AppEndpoints.shared.homebrewWebsiteURL)
                    Divider().opacity(0.3)
                    LicenseRow(name: "mas-cli", license: "MIT", url: AppEndpoints.shared.masRepositoryURL)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Environment card

    var environmentCard: some View {
        WegaCard {
            VStack(alignment: .leading, spacing: 0) {
                WegaCardHeader(icon: "cpu", title: tr("Środowisko"))

                HStack(alignment: .top, spacing: 32) {
                    LabeledValue(
                        label: "macOS",
                        value: ProcessInfo.processInfo.operatingSystemVersionString
                    )
                    LabeledValue(
                        label: "CPU",
                        value: "\(ProcessInfo.processInfo.processorCount) rdzenie · \(Self.cpuArch())"
                    )
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Helpers

    /// REL-05 — the preflight is *indicative*: `unknown` says so instead of implying a
    /// clean bill of health nobody checked.
    private static func cpuArch() -> String {
        var info = utsname()
        guard uname(&info) == 0 else { return "unknown" }
        return withUnsafeBytes(of: &info.machine) { rawBytes -> String in
            guard let base = rawBytes.baseAddress else { return "unknown" }
            return String(cString: base.assumingMemoryBound(to: CChar.self))
        }
    }

    func loadDiagnostics() async {
        await operations.loadDiagnostics()
    }
}
