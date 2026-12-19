import SwiftUI

struct WegaGuideView: View {
    let isScanning: Bool
    let canScan: Bool
    let scanProgress: ScanBusyPresentation
    let onSkip: () -> Void
    let onFinish: () -> Void
    let onScan: () -> Void
    @State private var demo: WegaGuideDemo
    @AccessibilityFocusState private var titleFocused: Bool

    init(
        isScanning: Bool,
        canScan: Bool,
        scanProgress: ScanBusyPresentation = .init(progress: nil),
        onSkip: @escaping () -> Void,
        onFinish: @escaping () -> Void,
        onScan: @escaping () -> Void,
        demo: WegaGuideDemo = WegaGuideDemo()
    ) {
        self.isScanning = isScanning
        self.canScan = canScan
        self.scanProgress = scanProgress
        self.onSkip = onSkip
        self.onFinish = onFinish
        self.onScan = onScan
        _demo = State(initialValue: demo)
    }

    private var progress: String {
        trf("Krok %d z %d", demo.step.rawValue + 1, WegaGuideDemo.Step.allCases.count)
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Text(progress).font(.wega(.headline))
                ProgressView(value: Double(demo.step.rawValue + 1), total: Double(WegaGuideDemo.Step.allCases.count))
                    .accessibilityHidden(true)
                Button(action: demo.step == .start ? onFinish : onSkip) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Zamknij"))
                .help(tr("Zamknij"))
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(spacing: 16) {
                    Text(demo.step.title)
                        .font(.wega(.largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityLabel(progress + ". " + demo.step.title)
                        .accessibilityFocused($titleFocused)
                    page
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(8)
            }
            .id(demo.step)
            .onChange(of: demo.step) { titleFocused = true }
            Divider()
            navigation
        }
        .padding(24)
        .frame(width: 620, height: 470)
        .font(.wega(.body))
    }

    @ViewBuilder private var page: some View {
        switch demo.step {
        case .welcome:
            WegaHead(pose: .happy, size: 148)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Portret uśmiechniętej Wegi"))
            Text(tr("Skan z tego przewodnika wyszukuje aktualizacje. Niczego nie instaluje."))
                .font(.wega(.title3))
            Text(tr("Przed instalacją możesz przejrzeć plan i potwierdzić wybór."))
        case .sources:
            Text(tr("Sposób aktualizacji zależy od źródła aplikacji."))
            WegaCard {
                source("shippingbox", tr("Homebrew"), tr("Wega może zaktualizować pakiet przez Homebrew."))
                Divider()
                source("bag", tr("Mac App Store"), tr("Sklep może poprosić o autoryzację."))
                Divider()
                source("safari", tr("Strona producenta"), tr("Czasem trzeba pobrać i zainstalować nową wersję ręcznie."))
            }
        case .selection:
            selection
        case .backup:
            backup
        case .start:
            WegaFull(pose: .happy, size: 155, showBall: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Wega z piłką"))
            if isScanning {
                ProgressView(value: scanProgress.fraction) {
                    Text(tr("Trwa sprawdzanie aktualizacji…"))
                }
                .progressViewStyle(.linear)
                .frame(maxWidth: 360)
                .accessibilityValue(scanProgress.accessibilityValue)
            } else if canScan {
                Text(tr("Sprawdź aktualizacje teraz lub wróć do okna i zrób to później."))
            } else {
                Text(tr("Sprawdzanie jest teraz niedostępne. Wróć do okna Wegi."))
            }
        }
    }

    private func source(_ symbol: String, _ name: String, _ description: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.wega(.title))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.wega(.headline))
                Text(description).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    private var selection: some View {
        VStack(spacing: 18) {
            Text(tr("Kliknij nazwę, żeby zobaczyć szczegóły. Zaznacz pole, żeby dodać aplikację do próbnej kolejki."))
            WegaCard {
                HStack(spacing: 12) {
                    Toggle(tr("Dodaj Firefox do próbnej kolejki"), isOn: $demo.selected)
                        .toggleStyle(.checkbox)
                        .keyboardShortcut(.space, modifiers: [])
                        .labelsHidden()
                        .accessibilityLabel(tr("Dodaj Firefox do próbnej kolejki"))
                    Button { demo.showDetails.toggle() } label: {
                        Label("Firefox", systemImage: demo.showDetails ? "chevron.down" : "chevron.right")
                            .font(.wega(.headline))
                    }
                    .buttonStyle(.link)
                    .keyboardShortcut("i", modifiers: .command)
                    .accessibilityValue(demo.showDetails ? tr("Szczegóły widoczne") : tr("Szczegóły ukryte"))
                    Spacer()
                    Text(trf("W próbnej kolejce: %d", demo.queueCount))
                        .monospacedDigit()
                }
                .padding(16)
                if demo.showDetails {
                    Divider()
                    source("globe", tr("Homebrew"), tr("Przykładowa aktualizacja przeglądarki z wersji 128 do 129."))
                }
            }
            Text(tr("Podgląd nie zmienia wyboru. To ćwiczenie nie wpływa na prawdziwą kolejkę."))
                .foregroundStyle(.secondary)
        }
    }

    private var backup: some View {
        VStack(spacing: 18) {
            Picker(tr("Przykład kopii aplikacji"), selection: $demo.hasBackup) {
                Text(tr("Z kopią")).tag(true)
                Text(tr("Bez kopii")).tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)
            WegaCard {
                if demo.hasBackup {
                    source("clock.arrow.circlepath", tr("Kopia dostępna jeszcze przez 2 dni"),
                           tr("W tym przykładzie można przywrócić poprzednią wersję aplikacji, zanim kopia wygaśnie."))
                } else {
                    source("clock.badge.xmark", tr("Brak kopii dla tej aplikacji"),
                           tr("Bez odpowiedniej kopii Wega nie może cofnąć tej aktualizacji."))
                }
            }
            Text(tr("Kopia obejmuje pakiet aplikacji. Dokumenty wymagają osobnej kopii zapasowej."))
        }
    }

    private var navigation: some View {
        HStack(spacing: 12) {
            if demo.step != .welcome {
                Button(tr("Wstecz"), action: demo.back)
                    .keyboardShortcut(.leftArrow, modifiers: .command)
            }
            Spacer()
            if demo.step == .start {
                Button(tr("Wróć do okna"), action: onFinish)
                    .keyboardShortcut(.defaultAction)
                if !isScanning {
                    Button(tr("Sprawdź aktualizacje"), action: onScan)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!canScan)
                }
            } else {
                Button(tr("Pomiń"), action: onSkip)
                Button(tr("Dalej"), action: demo.next)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }
}
