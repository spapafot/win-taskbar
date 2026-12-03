import SwiftUI

/// Time over date, right-aligned, using the user's locale.
struct ClockView: View {
  var body: some View {
    TimelineView(.everyMinute) { context in
      VStack(alignment: .trailing, spacing: 1) {
        Text(context.date, format: .dateTime.hour().minute())
        Text(context.date, format: .dateTime.day().month(.twoDigits).year())
      }
      .font(.system(size: 11))
      .monospacedDigit()
    }
  }
}
