import Foundation

/// One cell of the calendar flyout's month grid.
nonisolated struct CalendarDay: Identifiable, Equatable, Sendable {
  /// The start of the day.
  let date: Date
  let dayNumber: Int
  /// False for the days of the previous and next month that fill the first and last weeks.
  let isInDisplayedMonth: Bool

  var id: Date { date }
}

nonisolated enum CalendarMonth {
  /// Six weeks, as Windows shows, so the grid keeps its height from month to month.
  static let dayCount = 42

  /// The grid for the month containing `date`. It starts on the locale's first weekday on or
  /// before the 1st. Days are counted by the calendar, never by adding 24 hours, so a
  /// daylight-saving change cannot skip or repeat one.
  static func days(inMonthContaining date: Date, calendar: Calendar) -> [CalendarDay] {
    guard let firstOfMonth = calendar.dateInterval(of: .month, for: date)?.start else {
      return []
    }
    let weekday = calendar.component(.weekday, from: firstOfMonth)
    let leadingDays = (weekday - calendar.firstWeekday + 7) % 7
    guard let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: firstOfMonth)
    else { return [] }
    let displayedMonth = calendar.component(.month, from: firstOfMonth)

    return (0..<dayCount).compactMap { offset in
      guard let day = calendar.date(byAdding: .day, value: offset, to: gridStart) else {
        return nil
      }
      return CalendarDay(
        date: day,
        dayNumber: calendar.component(.day, from: day),
        isInDisplayedMonth: calendar.component(.month, from: day) == displayedMonth
      )
    }
  }

  /// Short weekday names, starting at the locale's first weekday.
  static func weekdaySymbols(calendar: Calendar) -> [String] {
    // Always Sunday first, whatever the locale.
    let symbols = calendar.shortStandaloneWeekdaySymbols
    let first = calendar.firstWeekday - 1
    return Array(symbols[first...] + symbols[..<first])
  }

  /// A date in the month `offset` months away from the one containing `date`.
  static func month(_ offset: Int, from date: Date, calendar: Calendar) -> Date {
    let firstOfMonth = calendar.dateInterval(of: .month, for: date)?.start ?? date
    return calendar.date(byAdding: .month, value: offset, to: firstOfMonth) ?? date
  }
}
