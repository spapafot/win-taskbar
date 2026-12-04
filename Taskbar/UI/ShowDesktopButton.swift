import SwiftUI

/// The thin strip at the bar's right end, as on Windows. It reaches the screen's corner, so
/// pushing the pointer into the corner and clicking always hits it.
struct ShowDesktopButton: View {
  private static let width: Double = 10
  private static let separatorHeight: Double = 20

  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      Rectangle()
        .fill(isHovered ? Color.primary.opacity(0.07) : Color.clear)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) {
          Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1, height: Self.separatorHeight)
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .help("Show desktop")
    .accessibilityLabel("Show desktop")
  }
}
