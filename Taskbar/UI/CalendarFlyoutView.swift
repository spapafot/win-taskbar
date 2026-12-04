import SwiftUI

/// The clock's flyout, laid out like Windows 11's calendar: today's date, then the month with
/// previous and next buttons, and six weeks of days with today marked.
struct CalendarFlyoutView: View {
  static let preferredSize = CGSize(width: 340, height: 410)
  private static let cellSize: Double = 40
  private static let cellSpacing: Double = 2
  private static let cornerRadius: Double = 8

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.calendar) private var calendar
  /// Any day in the month shown.
  @State private var displayedMonth = Date()

  var body: some View {
    // Keeps "today" right when the flyout stays open past midnight.
    TimelineView(.everyMinute) { context in
      VStack(alignment: .leading, spacing: 0) {
        todayHeader(today: context.date)
        Divider()
        monthHeader
        weekdayRow
        grid(today: context.date)
        Spacer(minLength: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(colorScheme == .dark ? Color.startMenuBackgroundDark : .startMenuBackgroundLight)
    .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
    .overlay(
      RoundedRectangle(cornerRadius: Self.cornerRadius)
        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
    )
  }

  /// Clicking it goes back to the current month, as on Windows.
  private func todayHeader(today: Date) -> some View {
    Button {
      displayedMonth = today
    } label: {
      Text(today, format: .dateTime.weekday(.wide).month(.wide).day())
        .font(.system(size: 14, weight: .semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
  }

  private var monthHeader: some View {
    HStack {
      Text(displayedMonth, format: .dateTime.month(.wide).year())
        .font(.system(size: 13, weight: .semibold))
      Spacer()
      monthButton("chevron.up", label: "Previous month", offset: -1)
      monthButton("chevron.down", label: "Next month", offset: 1)
    }
    .padding(.horizontal, 18)
    .padding(.top, 12)
    .padding(.bottom, 6)
  }

  private func monthButton(_ symbol: String, label: String, offset: Int) -> some View {
    Button {
      displayedMonth = CalendarMonth.month(offset, from: displayedMonth, calendar: calendar)
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .semibold))
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }

  private var columns: [GridItem] {
    Array(
      repeating: GridItem(.fixed(Self.cellSize), spacing: Self.cellSpacing),
      count: 7
    )
  }

  private var weekdayRow: some View {
    LazyVGrid(columns: columns, spacing: Self.cellSpacing) {
      ForEach(Array(CalendarMonth.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) {
        _, symbol in
        Text(symbol)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 4)
  }

  private func grid(today: Date) -> some View {
    LazyVGrid(columns: columns, spacing: Self.cellSpacing) {
      ForEach(CalendarMonth.days(inMonthContaining: displayedMonth, calendar: calendar)) { day in
        dayCell(day, isToday: calendar.isDate(day.date, inSameDayAs: today))
      }
    }
    .frame(maxWidth: .infinity)
  }

  private func dayCell(_ day: CalendarDay, isToday: Bool) -> some View {
    Text("\(day.dayNumber)")
      .font(.system(size: 13, weight: isToday ? .semibold : .regular))
      .monospacedDigit()
      .foregroundStyle(dayColor(day, isToday: isToday))
      .frame(width: Self.cellSize, height: Self.cellSize)
      .background(Circle().fill(isToday ? Color.windowsBlue : Color.clear).padding(3))
      .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month(.wide).day()))
      .accessibilityValue(isToday ? "Today" : "")
  }

  private func dayColor(_ day: CalendarDay, isToday: Bool) -> Color {
    if isToday { return .white }
    return day.isInDisplayedMonth ? .primary : .secondary
  }
}
