import SwiftUI

struct StartButtonView: View {
  let metrics: TaskbarMetrics
  let isPaused: Bool
  let actions: TaskbarActions

  @State private var isHovered = false

  var body: some View {
    Menu {
      TaskbarMenu(isPaused: isPaused, actions: actions)
    } label: {
      // The label fills the whole button so every click on it opens the menu, and the glyph
      // follows the icon size. The borderless menu style shrank both to a small control.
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
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { isHovered = $0 }
    .help("Start")
    // Otherwise VoiceOver reads the symbol name ("Grid 2x2").
    .accessibilityLabel("Start")
  }
}
