import SwiftUI

/// The bar: Start on the left, then the app buttons, the tray on the right.
/// Right-clicking anywhere but an app button opens the Taskbar menu, the same one Start opens.
struct TaskbarView: View {
  let appState: AppState
  let settings: TaskbarSettings
  let apps: TaskbarAppsModel
  let actions: TaskbarActions

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let metrics = TaskbarMetrics(iconSize: settings.iconSize, barHeight: settings.barHeight)
    HStack(spacing: 4) {
      StartButtonView(metrics: metrics, isPaused: settings.isPaused, actions: actions)
      TaskbarAppsView(apps: apps, metrics: metrics)
      SystemTrayView(appState: appState, actions: actions)
    }
    .padding(.horizontal, 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(colorScheme == .dark ? Color.windowsBackgroundDark : .windowsBackgroundLight)
    // Makes the empty parts of the bar respond to right-clicks too.
    .contentShape(Rectangle())
    .contextMenu { TaskbarMenu(isPaused: settings.isPaused, actions: actions) }
    .overlay(alignment: .top) {
      Rectangle()
        .fill(Color(nsColor: .separatorColor))
        .frame(height: 1)
    }
  }
}
