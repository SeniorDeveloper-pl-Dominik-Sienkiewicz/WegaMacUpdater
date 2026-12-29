import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The catalog card: what the button and the text at a catalog say in each situation, what the
/// confirmation promises before a refresh, and when there is a card at all.
@Suite("AI tools catalogs")
struct AIToolsCatalogTests {
    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Calendar.current.timeZone
        let components = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? .distantPast
    }

    private static let now = date(29, 14, 20)
    private static let copied = date(11, 12)

    struct Situation: CustomTestStringConvertible {
        let testDescription: String
        var copiedAt: Date? = AIToolsCatalogTests.copied
        var isReadable = true
        var block: AIToolsRefreshBlock?
        var commandFound = true
        var isCurrent = true
        var own: AIToolsRefreshState?
        var other = false
        var resultDate: Date?

        var catalog: AIToolsCatalog {
            AIToolsSamples.catalog(name: "example-tools", copiedAt: copiedAt, isReadable: isReadable, refreshBlock: block)
        }

        var context: AIToolsRefreshContext {
            var refreshes: [String: AIToolsRefreshState] = [:]
            refreshes["example-tools"] = own
            if other { refreshes["maister-plugins"] = .running }
            return AIToolsRefreshContext(commandFound: commandFound, isCurrent: isCurrent, refreshes: refreshes,
                                         resultDate: resultDate)
        }

        var control: AIToolsRefreshControl {
            AIToolsCatalogText.control(for: catalog, in: context, now: AIToolsCatalogTests.now)
        }

        func reason(resultFrom date: Date?) -> String? {
            var copy = self
            copy.resultDate = date
            return copy.control.disabledReason
        }

        func without(date: Bool) -> Situation {
            var copy = self
            if date { copy.copiedAt = nil }
            return copy
        }
    }

    struct Row: CustomTestStringConvertible {
        let situation: Situation
        let action: AIToolsRefreshControl.Action
        let isEnabled: Bool
        let dated: String
        let undated: String
        let isProblem: Bool
        var testDescription: String { situation.testDescription }
    }

    private static let age = "Katalog z 11 gru 2026, 18 dni temu"
    private static let noDate = "Data katalogu: Nie ustalono"
    private static let stays = " Zostaje katalog z 11 gru 2026."
    private static let noCommand = "Nie znalazłam polecenia claude, więc nie odświeżę katalogu."
    private static let unreachable = "Nie udało się odświeżyć katalogu. Sprawdź sieć i dostęp do źródła."
    private static let tooLong = "Odświeżanie trwało za długo, więc je przerwałam."
    private static let unexpected = "Claude Code odpowiedział inaczej, niż się spodziewałam."
    private static let folder = "Ten katalog to folder na tym Macu, więc nie ma czego pobierać."
    private static let badName = "Nazwa tego katalogu ma znaki, których nie przekażę do polecenia."
    private static let unknown = "Claude Code nie zna tego katalogu."
    private static let damaged = "Nie umiem odczytać tego katalogu"

    /// The thirteen situations of the specification, in its order.
    static let rows: [Row] = [
        Row(situation: Situation(testDescription: "running", own: .running),
            action: .stop, isEnabled: true, dated: "Odświeżam katalog…", undated: "Odświeżam katalog…", isProblem: false),
        Row(situation: Situation(testDescription: "folder", block: .folderOnThisMac),
            action: .refresh, isEnabled: false, dated: folder, undated: folder, isProblem: false),
        Row(situation: Situation(testDescription: "name", block: .nameNotAccepted),
            action: .refresh, isEnabled: false, dated: badName, undated: badName, isProblem: false),
        Row(situation: Situation(testDescription: "no command", commandFound: false),
            action: .refresh, isEnabled: false, dated: noCommand + stays, undated: noCommand, isProblem: true),
        Row(situation: Situation(testDescription: "previous result", isCurrent: false),
            action: .refresh, isEnabled: false, dated: age, undated: noDate, isProblem: false),
        Row(situation: Situation(testDescription: "another running", other: true),
            action: .refresh, isEnabled: false, dated: age, undated: noDate, isProblem: false),
        Row(situation: Situation(testDescription: "unreachable", own: .ended(.unreachable)),
            action: .tryAgain, isEnabled: true, dated: unreachable + stays, undated: unreachable, isProblem: true),
        Row(situation: Situation(testDescription: "too long", own: .ended(.tooLong)),
            action: .tryAgain, isEnabled: true, dated: tooLong + stays, undated: tooLong, isProblem: true),
        Row(situation: Situation(testDescription: "not known", own: .ended(.unknownCatalog)),
            action: .tryAgain, isEnabled: true, dated: unknown, undated: unknown, isProblem: true),
        Row(situation: Situation(testDescription: "unexpected answer", own: .ended(.unexpectedAnswer)),
            action: .tryAgain, isEnabled: true, dated: unexpected + stays, undated: unexpected, isProblem: true),
        Row(situation: Situation(testDescription: "command found again", own: .ended(.noCommand)),
            action: .tryAgain, isEnabled: true, dated: noCommand + stays, undated: noCommand, isProblem: true),
        Row(situation: Situation(testDescription: "damaged", isReadable: false),
            action: .refresh, isEnabled: true, dated: damaged, undated: damaged, isProblem: true),
        Row(situation: Situation(testDescription: "ready"),
            action: .refresh, isEnabled: true, dated: age, undated: noDate, isProblem: false),
    ]

    @Test("The button takes the first situation that holds", arguments: rows)
    func button(row: Row) {
        let control = row.situation.control
        #expect(control.action == row.action)
        #expect(control.isEnabled == row.isEnabled)
    }

    @Test("The text at the catalog, with and without a readable date", arguments: rows)
    func text(row: Row) {
        withLanguage(.pl) {
            #expect(row.situation.control.text == row.dated)
            #expect(row.situation.without(date: true).control.text == row.undated)
            #expect(row.situation.control.isProblem == row.isProblem)
        }
    }

    struct Pair {
        let situation: Situation
        let action: AIToolsRefreshControl.Action
        let isEnabled: Bool
        let text: String

        init(_ situation: Situation, _ action: AIToolsRefreshControl.Action, _ isEnabled: Bool, _ text: String) {
            self.situation = situation
            self.action = action
            self.isEnabled = isEnabled
            self.text = text
        }
    }

    @Test("Situations that hold together: the button and the text follow their own orders")
    func pairs() {
        let failed = AIToolsRefreshState.ended(.unreachable)
        let failure = Self.unreachable + Self.stays
        let cases = [
            Pair(Situation(testDescription: "failed, another running", own: failed, other: true), .refresh, false, failure),
            Pair(Situation(testDescription: "failed, previous result", isCurrent: false, own: failed), .refresh, false, failure),
            Pair(Situation(testDescription: "damaged, refresh failed", isReadable: false, own: failed),
             .tryAgain, true, Self.unreachable),
            Pair(Situation(testDescription: "missing copy, no command", isReadable: false, commandFound: false),
             .refresh, false, Self.noCommand),
            Pair(Situation(testDescription: "damaged folder", isReadable: false, block: .folderOnThisMac),
             .refresh, false, Self.folder),
            Pair(Situation(testDescription: "running, previous result, no command",
                       commandFound: false, isCurrent: false, own: .running), .stop, true, "Odświeżam katalog…"),
            Pair(Situation(testDescription: "no command, previous result, another running",
                       commandFound: false, isCurrent: false, other: true), .refresh, false, Self.noCommand + Self.stays),
            Pair(Situation(testDescription: "done", own: .ended(.done)), .refresh, true, Self.age),
            Pair(Situation(testDescription: "stopped", own: .ended(.stopped)), .refresh, true, Self.age),
            Pair(Situation(testDescription: "done, damaged copy", isReadable: false, own: .ended(.done)),
             .refresh, true, Self.damaged),
        ]
        withLanguage(.pl) {
            for pair in cases {
                let control = pair.situation.control
                #expect(control.action == pair.action, "\(pair.situation)")
                #expect(control.isEnabled == pair.isEnabled, "\(pair.situation)")
                #expect(control.text == pair.text, "\(pair.situation)")
            }
        }
    }

    @Test("A disabled button gives its reason, and while waiting names the catalog being refreshed")
    func reasons() {
        let checkedAt = Self.date(28, 21, 14)
        func reason(_ situation: Situation) -> String? {
            situation.reason(resultFrom: checkedAt)
        }
        withLanguage(.pl) {
            let waiting = Situation(testDescription: "another running", other: true)
            let wait = "Poczekaj, aż skończę odświeżać katalog maister-plugins."
            #expect(waiting.control.disabledReason == wait)
            #expect(reason(waiting) == wait)
            #expect(Situation(testDescription: "ready").control.disabledReason == nil)
            #expect(reason(Situation(testDescription: "ready")) == nil)
            #expect(reason(Situation(testDescription: "running", own: .running)) == nil)
            #expect(reason(Situation(testDescription: "folder", block: .folderOnThisMac)) == Self.folder)
            #expect(reason(Situation(testDescription: "no command", commandFound: false, isCurrent: false))
                    == Self.noCommand + Self.stays)
            #expect(reason(Situation(testDescription: "previous result", isCurrent: false, other: true))
                    == "Wynik z wczoraj, 21:14.")
        }
    }

    @Test("An old result is the reason only when nothing earlier disables the button and its date is known")
    func oldResultReason() {
        let checkedAt = Self.date(28, 21, 14)
        withLanguage(.pl) {
            let old = Situation(testDescription: "previous result", isCurrent: false)
            #expect(old.reason(resultFrom: checkedAt) == "Wynik z wczoraj, 21:14.")
            #expect(old.reason(resultFrom: nil) == Self.age)
            let folder = Situation(testDescription: "folder", block: .folderOnThisMac, isCurrent: false)
            #expect(folder.reason(resultFrom: checkedAt) == Self.folder)
            let badName = Situation(testDescription: "name", block: .nameNotAccepted, isCurrent: false)
            #expect(badName.reason(resultFrom: checkedAt) == Self.badName)
            let running = Situation(testDescription: "running", isCurrent: false, own: .running)
            #expect(running.reason(resultFrom: checkedAt) == nil)
            let failed = Situation(testDescription: "failed", own: .ended(.unreachable))
            #expect(failed.reason(resultFrom: checkedAt) == nil)
        }
    }

    @Test("The confirmation names the source when it is known, and all three effects")
    func confirmation() {
        withLanguage(.pl) {
            let known = AIToolsCatalogText.confirmation(for: AIToolsSamples.catalog(
                name: "maister-plugins", source: "github.com/example/maister-plugins"))
            #expect(known.title == "Odświeżyć katalog maister-plugins?")
            #expect(known.explanation
                    == "Uruchomię Claude Code, a on pobierze katalog z github.com/example/maister-plugins.")
            #expect(known.rows == [
                "Zmieni się zapisana kopia tego katalogu. Ja nie zmienię żadnego zainstalowanego pluginu.",
                "Później Claude Code może sam pobrać pliki nowszych wersji, a przy włączonej auto-aktualizacji także je zainstalować.",
            ])
            #expect(known.confirmTitle == "Odśwież katalog")
            let unsourced = AIToolsCatalogText.confirmation(for: AIToolsSamples.catalog(source: nil))
            #expect(unsourced.explanation == "Uruchomię Claude Code, a on pobierze ten katalog z jego źródła.")
            let notCloned = AIToolsCatalogText.confirmation(for: AIToolsSamples.catalog(isCopyGitClone: false))
            #expect(notCloned.explanation == "Uruchomię Claude Code, a on pobierze ten katalog z jego źródła.")
        }
    }

    @Test("The date line says today, the age of an older copy, or that there is no date")
    func dateLine() {
        func line(_ copiedAt: Date?) -> String {
            Situation(testDescription: "ready", copiedAt: copiedAt).control.text
        }
        withLanguage(.pl) {
            #expect(line(Self.date(29, 9, 40)) == "Katalog z dziś, 9:40")
            #expect(line(Self.date(28, 21, 14)) == "Katalog z wczoraj, 21:14")
            #expect(line(Self.copied) == Self.age)
            #expect(line(nil) == Self.noDate)
        }
    }

    @Test("The line under the name is the folder, the address, or that the source is unknown")
    func sourceLine() {
        let folder = AIToolsSamples.catalog(source: nil, kind: .folder)
        let known = AIToolsSamples.catalog(source: "github.com/example/sample-tools")
        let unknown = AIToolsSamples.catalog(source: nil, kind: .other)
        withLanguage(.pl) {
            #expect(AIToolsCatalogText.sourceLine(for: folder) == "Folder na tym Macu")
            #expect(AIToolsCatalogText.sourceLine(for: known) == "github.com/example/sample-tools")
            #expect(AIToolsCatalogText.sourceLine(for: unknown) == "Źródło: Nie ustalono")
        }
        withLanguage(.en) {
            #expect(AIToolsCatalogText.sourceLine(for: folder) == "Folder on this Mac")
            #expect(AIToolsCatalogText.sourceLine(for: known) == "github.com/example/sample-tools")
            #expect(AIToolsCatalogText.sourceLine(for: unknown) == "Source: Not determined")
        }
    }

    @Test("A damaged list gives one sentence, no known catalog gives no card, and catalogs are ordered by name")
    func cardContent() {
        let catalogs = ["sample-tools", "example-10", "Example-2"].map { AIToolsSamples.catalog(name: $0) }
        let listed = AIToolsCatalogText.content(of: AIToolsSamples.result(catalogs: catalogs))
        #expect(listed == .catalogs([catalogs[2], catalogs[1], catalogs[0]]))
        #expect(AIToolsCatalogText.content(of: AIToolsSamples.result(catalogs: [])) == .hidden)
        #expect(AIToolsCatalogText.content(of: AIToolsSamples.result(catalogs: [], isCatalogListReadable: false))
                == .unreadableList)
        withLanguage(.pl) {
            #expect(AIToolsCatalogText.unreadableList == "Nie umiem odczytać listy katalogów Claude Code.")
        }
    }

    @Test("The same situations read in English")
    func english() {
        let checkedAt = Self.date(28, 21, 14)
        withLanguage(.en) {
            #expect(Situation(testDescription: "ready").control.text == "Catalog from Dec 11, 2026, 18 days ago")
            #expect(Situation(testDescription: "unreachable", own: .ended(.unreachable)).control.text
                    == "The catalog couldn't be refreshed. Check the network and your access to the source. "
                    + "The catalog from Dec 11, 2026 stays.")
            #expect(Situation(testDescription: "folder", block: .folderOnThisMac).control.text
                    == "This catalog is a folder on this Mac, so there is nothing to download.")
            #expect(Situation(testDescription: "waiting", other: true).control.disabledReason
                    == "Wait until I finish refreshing the maister-plugins catalog.")
            let stale = Situation(testDescription: "previous result", isCurrent: false)
            #expect(stale.reason(resultFrom: checkedAt)
                    == "Result from yesterday, 9:14\u{202F}PM.")
            #expect(AIToolsCatalogText.confirmation(for: AIToolsSamples.catalog()).title
                    == "Refresh the sample-tools catalog?")
            #expect(AIToolsCatalogText.unreadableList == "I can't read Claude Code's list of catalogs.")
        }
    }
}
