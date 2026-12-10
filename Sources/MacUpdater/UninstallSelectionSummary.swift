import Foundation
import MacUpdaterCore

/// The Odinstaluj mini-band's line: how many apps are selected and what their footprints add up to.
struct UninstallSelectionSummary: Equatable {
    let count: Int
    let total: CleanupSelection.Total

    /// `footprints` is `nil` until the Inventory has measured them; an unknown size never counts as zero.
    init(selected: [ApplicationInfo], footprints: [InstallationIdentity: InventoryFootprint]?) {
        count = selected.count
        let known = selected.compactMap { footprints?[$0.installation]?.totalBytes }
        if known.isEmpty {
            total = .unknown
        } else {
            let sum = known.reduce(0, +)
            total = known.count == selected.count ? .exact(sum) : .atLeast(sum)
        }
    }

    /// "Zaznaczone N aplikacji · razem X"; the total is left out when no selected size is known.
    var text: String {
        let counted = trp("Zaznaczone %@ aplikacji", count)
        switch total {
        case .unknown: return counted
        case .exact(let bytes): return trf("%@ · razem %@", counted, Self.sizeText(bytes))
        case .atLeast(let bytes): return trf("%@ · razem %@", counted, trf("co najmniej %@", Self.sizeText(bytes)))
        }
    }

    private static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
