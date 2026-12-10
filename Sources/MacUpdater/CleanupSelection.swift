import Foundation
import MacUpdaterCore

/// The three Porządki pages the pills switch between.
enum CleanupPill: CaseIterable, Hashable {
    case tools, installers, xcode

    var title: String {
        switch self {
        case .tools: tr("Narzędzia")
        case .installers: tr("Stare instalatory")
        case .xcode: tr("Po Xcode")
        }
    }
}

/// What is ticked on the active Porządki pill. Only items that can be moved to the Trash or cleaned up by
/// brew are selectable; the ticks live in one pill and are dropped when another pill is shown.
struct CleanupSelection: Equatable {
    struct Item: Equatable, Identifiable {
        let id: String
        let bytes: Int64?
    }

    /// What the selected items add up to; an unknown size never counts as zero.
    enum Total: Equatable {
        case unknown
        case exact(Int64)
        case atLeast(Int64)
    }

    private(set) var pill: CleanupPill
    private var selectedIDs: Set<String> = []

    init(pill: CleanupPill = .tools) {
        self.pill = pill
    }

    /// A finding is selectable when its current action moves it to the Trash or runs brew.
    static func item(for finding: CleanupFinding) -> Item? {
        switch finding.action {
        case .trash, .trashBatch, .brew: Item(id: finding.id, bytes: finding.size ?? finding.candidate?.removalSize)
        case .command, .instruction, .uninstallApp, .none: nil
        }
    }

    static func item(id: URL, bytes: Int64?, canTrash: Bool) -> Item? {
        canTrash ? Item(id: id.path, bytes: bytes) : nil
    }

    func isSelected(_ id: String) -> Bool { selectedIDs.contains(id) }

    mutating func toggle(_ id: String) {
        if !selectedIDs.insert(id).inserted { selectedIDs.remove(id) }
    }

    mutating func show(_ newPill: CleanupPill) {
        guard newPill != pill else { return }
        pill = newPill
        selectedIDs = []
    }

    mutating func clear() { selectedIDs = [] }

    /// The selected items in the page's own order, including any that search hides; a tick whose item
    /// is gone from `selectable` (after a rescan) is dropped.
    func selectedItems(in selectable: [Item]) -> [Item] {
        selectable.filter { selectedIDs.contains($0.id) }
    }

    func total(in selectable: [Item]) -> Total {
        let chosen = selectedItems(in: selectable)
        let known = chosen.compactMap(\.bytes)
        guard !known.isEmpty else { return .unknown }
        let sum = known.reduce(0, +)
        return known.count == chosen.count ? .exact(sum) : .atLeast(sum)
    }

    /// "N zaznaczone z M · X do odzyskania", with M the selectable items of the active pill.
    func summary(selectable: [Item]) -> String {
        let count = selectedItems(in: selectable).count
        let counts = trf("%@ z %@", trp("%@ zaznaczone", count), "\(selectable.count)")
        switch total(in: selectable) {
        case .unknown:
            return counts
        case .exact(let bytes):
            return trf("%@ · %@ do odzyskania", counts, Self.sizeText(bytes))
        case .atLeast(let bytes):
            return trf("%@ · %@ do odzyskania", counts, trf("co najmniej %@", Self.sizeText(bytes)))
        }
    }

    /// The calm sentence for a batch that stopped: the item's name wrapped around the existing message.
    static func stoppedLine(item: String, message: String) -> String {
        trf("Zatrzymałam się na „%@”: %@", item, message)
    }

    /// The line above the refreshed list once a batch has completed.
    static func removedLine(count: Int) -> String {
        trp("Posprzątane: %@ pozycji", count)
    }

    private static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
