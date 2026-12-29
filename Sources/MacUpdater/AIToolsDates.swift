import Foundation

/// The dates of the AI Tools section: the words of `CheckedAtCopy`, formatted in the language of Wega
/// rather than of the Mac, and an older day as a date alone.
enum AIToolsDates {
    /// „dziś, 14:14”, „wczoraj, 21:14” or „11 gru 2026”.
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        switch daysAgo(date, now: now, calendar: calendar) {
        case 0: return trf("dziś, %@", formatted(date, date: .omitted, time: .shortened, calendar: calendar))
        case 1: return trf("wczoraj, %@", formatted(date, date: .omitted, time: .shortened, calendar: calendar))
        default: return formatted(date, date: .abbreviated, time: .omitted, calendar: calendar)
        }
    }

    /// `moment(_:now:calendar:)`, with the age after an older day: „11 gru 2026, 18 dni temu”.
    static func withAge(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let moment = moment(date, now: now, calendar: calendar)
        let age = daysAgo(date, now: now, calendar: calendar)
        return age > 1 ? "\(moment), \(trp("%@ dni temu", age))" : moment
    }

    /// Calendar days between the two, whatever the times of day.
    private static func daysAgo(_ date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }

    private static func formatted(
        _ value: Date,
        date: Date.FormatStyle.DateStyle,
        time: Date.FormatStyle.TimeStyle,
        calendar: Calendar
    ) -> String {
        value.formatted(Date.FormatStyle(date: date, time: time, locale: Locale(identifier: LocalizedStrings.current.rawValue),
                                         calendar: calendar, timeZone: calendar.timeZone))
    }
}
