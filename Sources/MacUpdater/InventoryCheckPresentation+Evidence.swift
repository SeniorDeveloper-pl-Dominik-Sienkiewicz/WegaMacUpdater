import MacUpdaterCore

extension InventoryCheckPresentation {
    var evidenceSummary: String {
        switch evidence.confidence {
        case .unknown: tr("Nie mam danych, żeby ocenić dopasowanie źródła do tej kopii.")
        case .limited: tr("Ograniczona pewność dopasowania. Sprawdź identyfikację kopii i wyniki źródeł.")
        case .strong: tr("Wysoka pewność dopasowania. Rozpoznałam kopię i mam spójne wyniki źródeł.")
        }
    }

    var conflictNote: String? {
        switch evidence.conflict {
        case .status: tr("Źródła różnie oceniają aktualność tej kopii. Porównaj ich wyniki przed instalacją.")
        case .versions: tr("Źródła podają różne oznaczenia wersji tej kopii. Przed instalacją porównaj je z wersją w planie.")
        case nil: nil
        }
    }
}
