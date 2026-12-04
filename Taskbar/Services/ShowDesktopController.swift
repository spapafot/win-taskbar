import AppKit

/// Show desktop, the strip at the bar's right end: hides every app that shows a window, and
/// the next click brings them back. Apps are hidden rather than their windows minimized, which
/// is instant and works for every app; an app's button brings it back on its own too.
@MainActor
final class ShowDesktopController {
  /// Activation from a background agent goes through Launch Services, as the app buttons do.
  private let bringForward: (pid_t) -> Void
  private let ownPID = ProcessInfo.processInfo.processIdentifier
  private var state = ShowDesktopState()

  init(bringForward: @escaping (pid_t) -> Void) {
    self.bringForward = bringForward
  }

  func toggle() {
    let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
    switch state.click(visibleApps: visibleApps(), frontmostApp: frontmost) {
    case .hide(let pids):
      // The app in front goes last, so macOS does not activate each of the others in turn.
      let ordered = pids.filter { $0 != frontmost } + pids.filter { $0 == frontmost }
      for pid in ordered {
        // The result is not checked: it was false for apps that did hide (macOS 26).
        _ = NSRunningApplication(processIdentifier: pid)?.hide()
      }
    case .restore(let pids, let frontApp):
      for pid in pids {
        _ = NSRunningApplication(processIdentifier: pid)?.unhide()
      }
      if let frontApp {
        bringForward(frontApp)
      }
    case .nothing:
      break
    }
  }

  /// Regular apps other than Taskbar, not hidden, with a window on the visible Spaces.
  private func visibleApps() -> [pid_t] {
    let pidsWithWindows = Set(FullScreenDetector.onScreenWindows().map(\.pid))
    return NSWorkspace.shared.runningApplications
      .filter { application in
        application.activationPolicy == .regular
          && !application.isHidden
          && !application.isTerminated
          && application.processIdentifier != ownPID
          && pidsWithWindows.contains(application.processIdentifier)
      }
      .map(\.processIdentifier)
  }
}
