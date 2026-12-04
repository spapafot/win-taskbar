import Foundation
import Testing
@testable import Taskbar

struct CalendarMonthTests {
  private func calendar(firstWeekday: Int, timeZone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.timeZone = TimeZone(identifier: timeZone)!
    calendar.firstWeekday = firstWeekday
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }

  @Test func alwaysShowsSixWeeks() {
    let calendar = calendar(firstWeekday: 2)
    // February 2026 starts on a Sunday and fits in fewer weeks; it still gets six rows.
    for month in 1...12 {
      let days = CalendarMonth.days(
        inMonthContaining: date(2026, month, 15, in: calendar),
        calendar: calendar
      )
      #expect(days.count == 42)
    }
  }

  @Test func startsOnTheLocalesFirstWeekday() {
    // December 1, 2026 is a Tuesday.
    let mondayFirst = calendar(firstWeekday: 2)
    let sundayFirst = calendar(firstWeekday: 1)
    let december = date(2026, 12, 4, in: mondayFirst)

    let fromMonday = CalendarMonth.days(inMonthContaining: december, calendar: mondayFirst)
    let fromSunday = CalendarMonth.days(inMonthContaining: december, calendar: sundayFirst)

    #expect(fromMonday.prefix(2).map(\.dayNumber) == [30, 1])
    #expect(fromSunday.prefix(3).map(\.dayNumber) == [29, 30, 1])
  }

  @Test func marksOnlyTheDisplayedMonthsDays() {
    let calendar = calendar(firstWeekday: 2)

    let days = CalendarMonth.days(
      inMonthContaining: date(2026, 12, 4, in: calendar),
      calendar: calendar
    )

    let inMonth = days.filter(\.isInDisplayedMonth)
    #expect(inMonth.map(\.dayNumber) == Array(1...31))
    #expect(days.first?.isInDisplayedMonth == false)
    // The grid runs on into January of the next year.
    #expect(days.last?.dayNumber == 10)
    #expect(days.last?.isInDisplayedMonth == false)
  }

  @Test func daylightSavingChangeNeitherSkipsNorRepeatsADay() {
    // Europe/Athens moves its clocks on March 29, 2026.
    let calendar = calendar(firstWeekday: 2, timeZone: "Europe/Athens")

    let days = CalendarMonth.days(
      inMonthContaining: date(2026, 3, 10, in: calendar),
      calendar: calendar
    )

    #expect(days.filter(\.isInDisplayedMonth).map(\.dayNumber) == Array(1...31))
  }

  @Test func weekdaySymbolsFollowTheFirstWeekday() {
    #expect(CalendarMonth.weekdaySymbols(calendar: calendar(firstWeekday: 2)).first == "Mon")
    #expect(CalendarMonth.weekdaySymbols(calendar: calendar(firstWeekday: 1)).first == "Sun")
    #expect(CalendarMonth.weekdaySymbols(calendar: calendar(firstWeekday: 2)).last == "Sun")
  }

  @Test func stepsWholeMonthsFromAnyDay() {
    let calendar = calendar(firstWeekday: 2)
    // January 31 plus one month must land in February, not March.
    let next = CalendarMonth.month(1, from: date(2026, 1, 31, in: calendar), calendar: calendar)
    let previous = CalendarMonth.month(-1, from: date(2026, 1, 31, in: calendar), calendar: calendar)

    #expect(calendar.component(.month, from: next) == 2)
    #expect(calendar.component(.month, from: previous) == 12)
    #expect(calendar.component(.year, from: previous) == 2025)
  }
}
