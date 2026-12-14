import SwiftUI

/// The bar: Start on the left, then the app buttons, the tray (Trash, window status, clock), and
/// Show desktop at the right end.
/// Start opens the Start menu. Right-clicking anywhere but an app button or the Trash, Start
/// included, opens the Taskbar menu, as right-clicking Start does on Windows.
struct TaskbarView: View {
  let appState: AppState
  let settings: TaskbarSettings
  let apps: TaskbarAppsModel
  let trash: TrashModel
  let previewController: WindowPreviewController
  let actions: TaskbarActions

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let metrics = TaskbarMetrics(iconSize: settings.iconSize, barHeight: settings.barHeight)
    HStack(spacing: 0) {
      HStack(spacing: 4) {
        StartButtonView(metrics: metrics, actions: actions)
        TaskbarAppsView(
          apps: apps,
          settings: settings,
          metrics: metrics,
          previewController: previewController
        )
        SystemTrayView(appState: appState, trash: trash, actions: actions)
      }
      .padding(.leading, 6)
      // No padding after it: the strip must reach the screen's corner.
      ShowDesktopButton(action: actions.showDesktop)
    }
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
