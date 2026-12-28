import MacUpdaterCore

enum UpdateHealthCopy {
    static func risk(_ risk: UpdateRisk) -> String {
        switch risk {
        case .high: tr("Podwyższone ryzyko. Sprawdź wydawcę, podpis i źródło przed instalacją.")
        case .limited: tr("Ograniczona ochrona. Nie cofnę tej instalacji automatycznie.")
        case .unknown: tr("Ryzyko nieustalone. Brakuje danych o zaufaniu lub możliwości cofnięcia.")
        case .lower: tr("Niższe ryzyko. Podpis zainstalowanej kopii i wydawca są zgodne. Kopia jest planowana.")
        }
    }

    static func impact(_ kind: OutdatedItem.Kind, protection: RollbackProtection.Verdict?) -> String {
        switch kind {
        case .formula: tr("Homebrew może też zmienić współdzielone zależności.")
        case .npm: tr("Zmiana globalna npm może wpłynąć na inne projekty.")
        case .appStore: tr("Dla rozszerzeń Safari oraz gdy macOS blokuje instalację przez mas, otworzę App Store. Po aktualizacji sprawdź wynik ponownie.")
        case .cask where protection == .protected:
            tr("Aplikacja może wymagać ponownego otwarcia. Ochrona dotyczy pakietu aplikacji.")
        case .cask: tr("Po instalacji sprawdź stan na dysku. Możliwość cofnięcia nie jest potwierdzona.")
        }
    }

    static func advice(_ hint: UpdateGuidance) -> String {
        switch hint {
        case .inspectLog: tr("Sprawdź log tej pozycji i usuń przyczynę błędu przed ponowieniem.")
        case .rescan: tr("Ponów skan i porównaj wersję na dysku z wersją docelową.")
        case .manualRestore: tr("Nie otwieraj aplikacji. Sprawdź kopię lub odtwórz ją z zaufanego źródła.")
        case .verifyPublisher: tr("Potwierdź zmianę wydawcy niezależnie u producenta przed zaufaniem.")
        case .keepPrevious: tr("Zachowaj poprzednią wersję. Sprawdź informacje o wydaniu przed kolejną próbą.")
        }
    }
}
