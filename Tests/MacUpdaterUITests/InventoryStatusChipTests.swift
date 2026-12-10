import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

@Suite("Inventory status chip")
struct InventoryStatusChipTests {
    private func app(caskToken: String? = nil, masAppID: String? = nil) -> ApplicationInfo {
        ApplicationInfo(path: URL(fileURLWithPath: "/Applications/Example.app"), name: "Example", bundleIdentifier: "com.example.app",
                        version: "1", installDate: nil, updateDate: nil, isManagedByBrew: caskToken != nil, caskToken: caskToken,
                        isManagedByMas: masAppID != nil, masAppID: masAppID)
    }

    private func presentation(_ app: ApplicationInfo, _ outcome: InstallationSourceCheck.Outcome? = nil) -> InventoryCheckPresentation {
        let now = Date()
        let check = outcome.map {
            InstallationCheck(app: app, sources: [.init(source: "Sparkle", outcome: $0, availableVersion: $0 == .outdated ? "2" : nil)], checkedAt: now)
        }
        return InventoryCheckPresentation(app: app, check: check, policies: [:], now: now)
    }

    @Test("Update available, failed and current are drawn, with today's title")
    func drawnStatuses() {
        let example = app()
        let update = InventoryStatusChip(presentation: presentation(example, .outdated), board: .idle)
        let failed = InventoryStatusChip(presentation: presentation(example, .failed), board: .idle)
        let current = InventoryStatusChip(presentation: presentation(example, .current), board: .idle)
        #expect(update.tone == .info && update.label == presentation(example, .outdated).title)
        #expect(failed.tone == .danger && failed.label == presentation(example, .failed).title)
        #expect(current.tone == .success && current.label == presentation(example, .current).title)
    }

    @Test("Not checked, no source, excluded and stale are neutral with today's title")
    func neutralStatuses() {
        let example = app()
        let notChecked = presentation(example)
        let chip = InventoryStatusChip(presentation: notChecked, board: .idle)
        #expect(notChecked.status == .notChecked)
        #expect(chip.tone == .neutral && chip.label == notChecked.title && chip.badgeVariant == nil)
    }

    @Test("The status mapping covers all seven statuses")
    func everyStatusMaps() {
        let expected: [InstallationCheckStatus: InventoryStatusChip.Tone] = [
            .updateAvailable: .info, .failed: .danger, .current: .success,
            .stale: .neutral, .notChecked: .neutral, .noSource: .neutral, .excluded: .neutral
        ]
        for (status, tone) in expected { #expect(InventoryStatusChip.tone(for: status) == tone) }
        #expect(expected.count == 7)
    }

    @Test("A cask app whose row is installing shows w toku")
    func caskInstalling() {
        let cask = app(caskToken: "example")
        var board = UpdateRunBoard()
        board.rows[UpdatePlanner.key(name: "example", kind: .cask)] = .installing
        let chip = InventoryStatusChip(presentation: presentation(cask, .current), board: board)
        #expect(chip.tone == .inProgress && chip.label == "w toku" && chip.badgeVariant == .inProgress)
    }

    @Test("A cask row in any other state, or another cask's row, never shows it")
    func caskNotInstalling() {
        let cask = app(caskToken: "example")
        for status: UpdateRunRowStatus in [.waiting, .installedChecking, .failed, .notStarted, .heldForPassword] {
            var board = UpdateRunBoard()
            board.rows[UpdatePlanner.key(name: "example", kind: .cask)] = status
            #expect(InventoryStatusChip(presentation: presentation(cask, .current), board: board).tone == .success)
        }
        var other = UpdateRunBoard()
        other.rows[UpdatePlanner.key(name: "another", kind: .cask)] = .installing
        #expect(InventoryStatusChip(presentation: presentation(cask, .current), board: other).tone == .success)
    }

    @Test("A planned App Store app shows w toku only while the App Store lane installs")
    func appStoreInstalling() {
        let store = app(masAppID: "123")
        var board = UpdateRunBoard()
        board.planned = [UpdatePlanner.key(name: "123", kind: .appStore)]
        board.lanes[.appStore] = .installing
        #expect(InventoryStatusChip(presentation: presentation(store, .current), board: board).tone == .inProgress)
        board.lanes[.appStore] = .waiting
        #expect(InventoryStatusChip(presentation: presentation(store, .current), board: board).tone == .success)
    }

    @Test("An unplanned App Store app, one with no id, and manual or vendor apps never show it")
    func neverShown() {
        var board = UpdateRunBoard()
        board.lanes[.appStore] = .installing
        board.lanes[.formulae] = .installing
        board.planned = [UpdatePlanner.key(name: "123", kind: .appStore), UpdatePlanner.key(name: "", kind: .appStore)]
        board.rows = [UpdatePlanner.key(name: "example", kind: .cask): .installing]
        let unplanned = app(masAppID: "999")
        let noID = app(masAppID: nil)
        let emptyID = app(masAppID: "")
        let manual = app()
        for candidate in [unplanned, noID, emptyID, manual] {
            #expect(InventoryStatusChip(presentation: presentation(candidate, .current), board: board).tone == .success)
        }
    }
}
