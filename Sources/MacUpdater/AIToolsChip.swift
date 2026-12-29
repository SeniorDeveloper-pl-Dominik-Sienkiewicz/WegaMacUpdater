import Foundation

/// The state of a plugin as its chip says it: the words and the badge look of each result.
enum AIToolsChip {
    case newer, cannotTell, damagedCatalog, notDetermined, matches, older

    var text: String {
        switch self {
        case .newer:          return tr("Nowsza w katalogu")
        case .cannotTell:     return tr("Nie wiem, która nowsza")
        case .damagedCatalog: return tr("Uszkodzony katalog")
        case .notDetermined:  return tr("Nie ustalono")
        case .matches:        return tr("Zgodna z katalogiem")
        case .older:          return tr("W katalogu starsza")
        }
    }

    var variant: WegaBadgeVariant {
        switch self {
        case .newer:          return .info
        case .cannotTell:     return .attention
        case .damagedCatalog: return .danger
        case .notDetermined:  return .attention
        case .matches:        return .success
        case .older:          return .neutral
        }
    }
}
