import SwiftUI

/// Opens and closes the Start menu. Its right-click menu is the bar's Taskbar menu.
struct StartButtonView: View {
  let metrics: TaskbarMetrics
  let actions: TaskbarActions

  @State private var isHovered = false

  var body: some View {
    Button(action: actions.toggleStartMenu) {
      // The glyph follows the icon size, and the label fills the button so every click on it
      // counts.
      Image(systemName: "square.grid.2x2.fill")
        .font(.system(size: metrics.iconSize * 0.75))
        .foregroundStyle(Color.windowsBlue)
        .frame(width: metrics.buttonWidth, height: metrics.buttonHeight)
        .background(
          RoundedRectangle(cornerRadius: 4)
            .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .help("Start")
    // Otherwise VoiceOver reads the symbol name ("Grid 2x2").
    .accessibilityLabel("Start")
  }
}
