import Observation

/// What the tray shield shows.
enum TrayStatus: Equatable {
  case ok
  case problems(Int)
  case notTrusted
  case paused
  case disabled
  case stopped
}

/// UI state shared by the bar, Diagnostics and Settings.
@MainActor
@Observable
final class AppState {
  var snapshot: WorkAreaSnapshot = .empty
  var isAccessibilityTrusted = false
  /// False when AppKit-to-AX conversion disagrees with CGDisplayBounds on some display.
  var isCoordinateConversionVerified = true

  var problemWindows: [WindowDiagnostic] { snapshot.problemWindows }

  var trayStatus: TrayStatus {
    guard isAccessibilityTrusted else { return .notTrusted }
    switch snapshot.engineState {
    case .stopped: return .stopped
    case .paused: return .paused
    case .disabled: return .disabled
    case .active:
      let count = problemWindows.count
      return count > 0 ? .problems(count) : .ok
    }
  }
}

/// Actions the UI can trigger. Implemented by AppDelegate.
struct TaskbarActions {
  let toggleStartMenu: () -> Void
  let showDesktop: () -> Void
  let toggleCalendar: () -> Void
  let openDiagnostics: () -> Void
  let openSettings: () -> Void
  let togglePause: () -> Void
  let quit: () -> Void
  /// Retry one window, or all windows when nil.
  let retry: (WindowID?) -> Void
  let excludeApp: (String) -> Void
  let requestAccessibility: () -> Void
  let openAccessibilitySettings: () -> Void
}
