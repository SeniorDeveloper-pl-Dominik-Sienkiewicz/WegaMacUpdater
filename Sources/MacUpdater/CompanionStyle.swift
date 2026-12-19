import SwiftUI

enum CompanionStyle: String {
    case friendly, professional

    static let storageKey = "wega.companionStyle"

    var readyTitle: String {
        self == .friendly ? tr("Sprawdźmy, co się zestarzało") : tr("Sprawdź aktualizacje")
    }

    var emptyMessage: String {
        self == .friendly ? tr("Wega się zdrzemnie. Zajrzymy znowu za jakiś czas.") : tr("Brak nowych wersji.")
    }

    /// The card also receives free-form messages from tools. Unknown messages must stay intact.
    func line(_ friendly: String, professional: String? = nil) -> String {
        guard self == .professional else { return friendly }
        if let professional { return professional }
        switch friendly {
        case tr("Hau! Nowe paczki?"): return tr("Dostępne aktualizacje")
        case tr("Wszystko pod kontrolą!"), tr("Wszystko aktualne. Idę się zdrzemnąć."): return tr("Wszystko aktualne")
        case tr("Węszę po Homebrew…"), tr("Wega węszy po Homebrew…"): return tr("Skanowanie Homebrew…")
        case tr("Wega węszy w App Store…"): return tr("Skanowanie App Store…")
        case tr("Wega węszy w npm…"): return tr("Skanowanie npm…")
        case tr("Wega węszy u producentów…"): return tr("Skanowanie u producentów…")
        case tr("Węszę po katalogach z narzędziami…"): return tr("Skanowanie narzędzi…")
        case tr("Obchód wszystkich kątów…"): return tr("Skanowanie aplikacji…")
        case tr("Pójdę zwęszyć /Applications."): return tr("Aplikacje poza Homebrew")
        case tr("Sprawdzimy, co się zestarzało?"): return tr("Sprawdź aktualizacje")
        case tr("Coś poszło nie tak? Przyniosę starą."): return tr("Cofnij aktualizacje")
        case tr("Obejdę wszystkie kąty."): return tr("Spis aplikacji")
        case tr("Zaglądam do notatek…"), tr("Co się ostatnio działo?"): return tr("Logi")
        case tr("Posprzątam po aktualizacjach."), tr("Gotowe. Zobacz, co mogę posprzątać."): return tr("Porządki")
        case tr("Aktualizuję, chwila…"): return tr("Aktualizacja w toku")
        default: return friendly
        }
    }
}

struct CompanionStyleSettingsCard: View {
    @AppStorage(CompanionStyle.storageKey) private var style = CompanionStyle.friendly

    var body: some View {
        WegaCard {
            WegaCardHeader(icon: "text.bubble", title: tr("Styl komunikatów"),
                           caption: tr("Styl zmienia krótkie komentarze Wegi. Ostrzeżenia i potwierdzenia pozostają takie same."))
            Picker(tr("Styl komunikatów"), selection: $style) {
                Text(tr("Przyjazny")).tag(CompanionStyle.friendly)
                Text(tr("Profesjonalny")).tag(CompanionStyle.professional)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(WegaLayout.cardPadding)
        }
    }
}
