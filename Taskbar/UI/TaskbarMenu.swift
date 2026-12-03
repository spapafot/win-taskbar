import SwiftUI

/// Taskbar's own menu, opened by right-clicking the bar anywhere except an app button.
struct TaskbarMenu: View {
  let isPaused: Bool
  let actions: TaskbarActions

  var body: some View {
    Button("Diagnostics…", action: actions.openDiagnostics)
    Button("Settings…", action: actions.openSettings)
    Divider()
    Button(
      isPaused ? "Resume Window Adjustment" : "Pause Window Adjustment",
      action: actions.togglePause
    )
    Divider()
    Button("Quit Taskbar", action: actions.quit)
  }
}
