import SwiftUI

/// Time over date, right-aligned, using the user's locale. Clicking it opens the calendar.
struct ClockView: View {
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      TimelineView(.everyMinute) { context in
        VStack(alignment: .trailing, spacing: 1) {
          Text(context.date, format: .dateTime.hour().minute())
          Text(context.date, format: .dateTime.day().month(.twoDigits).year())
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
          RoundedRectangle(cornerRadius: 4)
            .fill(isHovered ? Color.primary.opacity(0.07) : Color.clear)
        )
        .contentShape(Rectangle())
      }
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .accessibilityLabel("Clock")
    .accessibilityHint("Shows the calendar")
  }
}
