import SwiftUI

/// Right-hand zone. Kept modular so more public-API indicators can be added later.
struct SystemTrayView: View {
  let appState: AppState
  let trash: TrashModel
  let actions: TaskbarActions

  var body: some View {
    HStack(spacing: 8) {
      TrashButtonView(trash: trash)
      WorkAreaStatusView(status: appState.trayStatus, action: actions.openDiagnostics)
      ClockView(action: actions.toggleCalendar)
    }
    .padding(.trailing, 6)
  }
}
