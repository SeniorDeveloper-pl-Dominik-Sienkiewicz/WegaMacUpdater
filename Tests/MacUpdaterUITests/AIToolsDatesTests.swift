import Foundation
import MacUpdaterCore
import Testing
@testable import WegaMacUpdater

/// The dates of the AI Tools section follow the language of Wega, not the locale of the Mac.
@Suite("AI tools dates")
struct AIToolsDatesTests {
    /// A Mac set to English, in Warsaw.
    private static func calendar(timeZone: String = "Europe/Warsaw") throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        return calendar
    }

    private static func date(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        let components = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return try #require(try calendar().date(from: components))
    }

    private func moments(_ language: AppLanguage) throws -> [String] {
        let calendar = try Self.calendar()
        let now = try Self.date(29, 14, 20)
        let dates = [try Self.date(29, 14, 14), try Self.date(28, 21, 14), try Self.date(11, 9, 40)]
        return withLanguage(language) {
            dates.map { AIToolsDates.moment($0, now: now, calendar: calendar) }
        }
    }

    @Test("Today, yesterday and an older day in Polish on a Mac set to English")
    func polishMoments() throws {
        #expect(try moments(.pl) == ["dziś, 14:14", "wczoraj, 21:14", "11 gru 2026"])
    }

    @Test("Today, yesterday and an older day in English")
    func englishMoments() throws {
        #expect(try moments(.en) == ["today, 2:14\u{202F}PM", "yesterday, 9:14\u{202F}PM", "Dec 11, 2026"])
    }

    @Test("An older day has no time, and the day is counted in the given time zone")
    func olderDayHasNoTime() throws {
        let date = try Self.date(27, 23, 59)
        let now = try Self.date(29, 0, 1)
        let warsaw = try Self.calendar()
        let utc = try Self.calendar(timeZone: "UTC")
        withLanguage(.pl) {
            #expect(AIToolsDates.moment(date, now: now, calendar: warsaw) == "27 gru 2026")
            #expect(AIToolsDates.moment(date, now: now, calendar: utc) == "wczoraj, 22:59")
        }
    }

    @Test("The age is added only when asked for, and only to an older day")
    func age() throws {
        let calendar = try Self.calendar()
        let now = try Self.date(29, 14, 20)
        let today = try Self.date(29, 9, 40)
        let yesterday = try Self.date(28, 23, 59)
        let twoDays = try Self.date(27, 23, 59)
        let fiveDays = try Self.date(24, 0, 1)
        let eighteenDays = try Self.date(11, 9, 40)
        withLanguage(.pl) {
            func aged(_ date: Date) -> String { AIToolsDates.withAge(date, now: now, calendar: calendar) }
            #expect(aged(today) == "dziś, 9:40")
            #expect(aged(yesterday) == "wczoraj, 23:59")
            #expect(aged(twoDays) == "27 gru 2026, 2 dni temu")
            #expect(aged(fiveDays) == "24 gru 2026, 5 dni temu")
            #expect(aged(eighteenDays) == "11 gru 2026, 18 dni temu")
            #expect(AIToolsDates.moment(eighteenDays, now: now, calendar: calendar) == "11 gru 2026")
        }
    }
}
