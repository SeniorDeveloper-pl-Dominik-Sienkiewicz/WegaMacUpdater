import AppKit
import Foundation
import MacUpdaterCore
import SwiftUI
import Testing
@testable import WegaMacUpdater

/// Requirements 41 and 52: the Settings card holds one switch and names the state in one sentence.
/// The switch and the sentence read the store, so each test builds the store from doubles.
@Suite("Plugin checks in Settings") @MainActor
struct AIToolsSettingsCardTests {
    private struct Situation {
        let name: String
        let setting: Bool?
        let probe: AIToolsProbe
        let switchOn: Bool
        let sentence: String
    }

    private static let found = "Znalazłam Claude Code. Sprawdzam pluginy przy każdym sprawdzaniu aktualizacji, także w tle. Katalogi odświeżam tylko wtedy, gdy o to poprosisz."
    private static let turnedOff = "Nie sprawdzam pluginów Claude Code i nie wliczam ich do liczników."
    private static let notFound = "Nie znalazłam Claude Code na tym Macu. Gdy się pojawi, zacznę sprawdzać jego pluginy."

    private static let situations = [
        Situation(name: "found and on", setting: nil, probe: .commandAndList, switchOn: true, sentence: found),
        Situation(name: "turned off", setting: false, probe: .commandAndList, switchOn: false, sentence: turnedOff),
        Situation(name: "not found and untouched", setting: nil, probe: .nothing, switchOn: false, sentence: notFound),
        Situation(name: "not found and turned on by hand", setting: true, probe: .nothing, switchOn: true, sentence: notFound),
        Situation(name: "not found and turned off", setting: false, probe: .nothing, switchOn: false, sentence: turnedOff),
    ]

    @Test func theSwitchAndTheSentenceFollowTheSituation() {
        withLanguage(.pl) {
            for situation in Self.situations {
                let wega = AIToolsStoreFixture(setting: situation.setting, probe: situation.probe)
                defer { wega.tearDown() }
                #expect(wega.store.isSwitchOn == situation.switchOn, "\(situation.name): the switch")
                #expect(AIToolsSettingsCard.sentence(for: wega.store) == situation.sentence, "\(situation.name): the sentence")
            }
        }
    }

    @Test func theSentenceReadsInEnglishWhenWegaIsInEnglish() {
        withLanguage(.en) {
            let wega = AIToolsStoreFixture(setting: false, probe: .commandAndList)
            defer { wega.tearDown() }
            #expect(AIToolsSettingsCard.sentence(for: wega.store) == "I don't check Claude Code plugins and don't count them.")
        }
    }

    /// The switch stores the choice through the store and nothing else: off also empties the result.
    @Test func movingTheSwitchStoresTheChoiceAndOffEmptiesTheResult() async {
        let wega = AIToolsStoreFixture()
        defer { wega.tearDown() }
        await wega.check(.result(AIToolsSamples.result(plugins: [AIToolsSamples.plugin()])))
        #expect(wega.store.result != nil)

        AIToolsSettingsCard.switchBinding(for: wega.store).wrappedValue = false

        #expect(wega.storedSetting == false)
        #expect(wega.store.result == nil)
        #expect(wega.results.saved == nil)
        #expect(!wega.store.isSwitchOn)
    }

    /// The card looks for Claude Code once it is on the screen, and starts no check.
    @Test func theCardLooksForClaudeCodeWhenItAppears() {
        let wega = AIToolsStoreFixture(probe: .commandAndList)
        defer { wega.tearDown() }
        wega.prober.answer = .nothing
        #expect(wega.store.isClaudeCodeFound, "the store has not looked again yet")

        let window = host(AIToolsSettingsCard().environment(wega.store))
        defer { window.close() }
        pump(window) { !wega.store.isClaudeCodeFound }

        #expect(!wega.store.isClaudeCodeFound, "appearing asks the store to probe again")
        #expect(wega.reader.started == 0, "no check starts")
    }

    // MARK: - Helpers

    private func host<Content: View>(_ view: Content) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 480, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 480, height: 400))
        window.orderFrontRegardless()
        return window
    }

    /// Runs the run loop, at most 200 turns of 10 ms, until `done` holds. Synchronous on purpose,
    /// as `RunLoop.run(until:)` is unavailable from async contexts.
    private func pump(_ window: NSWindow, until done: () -> Bool) {
        for _ in 0..<200 where !done() {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}
