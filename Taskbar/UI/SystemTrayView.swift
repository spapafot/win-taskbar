import SwiftUI

/// Right-hand zone. Kept modular so more public-API indicators can be added later.
struct SystemTrayView: View {
  let appState: AppState
  let actions: TaskbarActions

  var body: some View {
    HStack(spacing: 8) {
      WorkAreaStatusView(status: appState.trayStatus, action: actions.openDiagnostics)
      ClockView(action: actions.toggleCalendar)
    }
    .padding(.trailing, 6)
  }
}
