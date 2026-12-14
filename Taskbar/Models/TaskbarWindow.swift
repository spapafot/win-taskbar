import CoreGraphics
import Foundation

/// A window the bar lists for an app, in hover previews and in the context menu.
nonisolated struct TaskbarWindow: Identifiable, Sendable, Equatable {
  /// Longer titles are cut so menus and preview headers stay a sensible width.
  static let maxTitleLength = 60

  let id: WindowID
  let pid: pid_t
  let cgWindowID: CGWindowID?
  let title: String
  let isMinimized: Bool
  let canMinimize: Bool
  let canClose: Bool

  /// The title as menus show it; untitled windows use the app name.
  func displayTitle(appName: String) -> String {
    guard !title.isEmpty else { return appName }
    guard title.count > Self.maxTitleLength else { return title }
    return String(title.prefix(Self.maxTitleLength - 1)) + "…"
  }
}

/// What a left click on an app button does.
nonisolated enum TaskbarClickAction: Sendable, Equatable {
  /// Launch the app, or reopen one without windows, through Launch Services (like the Dock).
  case open
  /// The app's only window: restore it if minimized and bring it forward.
  case focus(TaskbarWindow)
  /// The app's only window, already in front: minimize it, as Windows does.
  case minimize(TaskbarWindow)
  /// Several windows: let the user pick one.
  case choose([TaskbarWindow])

  /// For logs: window titles can be private (document names, mail subjects), so leave them out.
  var logSummary: String {
    switch self {
    case .open: return "open"
    case .focus(let window): return "focus window \(window.id)"
    case .minimize(let window): return "minimize window \(window.id)"
    case .choose(let windows): return "choose among \(windows.count) windows"
    }
  }
}

nonisolated enum TaskbarWindowList {
  /// User windows from the engine snapshot, grouped by process, in the order the engine found
  /// them. Only windows on the current Space are listed: AX does not report the others.
  static func group(_ diagnostics: [WindowDiagnostic]) -> [pid_t: [TaskbarWindow]] {
    var windowsByPID: [pid_t: [TaskbarWindow]] = [:]
    for window in diagnostics.sorted(by: { $0.id < $1.id }) where isUserWindow(window) {
      windowsByPID[window.pid, default: []].append(
        TaskbarWindow(
          id: window.id,
          pid: window.pid,
          cgWindowID: window.cgWindowID,
          title: window.title,
          isMinimized: window.isMinimized,
          canMinimize: window.canMinimize,
          canClose: window.canClose
        )
      )
    }
    return windowsByPID
  }

  /// Standard windows. Windows that are not on screen lose their subrole: AX reports minimized
  /// Terminal windows and every window of a hidden app as AXDialog. So minimized windows count
  /// whatever their subrole, and so do windows of a hidden app that can be minimized (alerts and
  /// real dialogs cannot). Panels, sheets and dialogs are otherwise left out.
  static func isUserWindow(_ window: WindowDiagnostic) -> Bool {
    guard window.role == WindowEligibilityPolicy.windowRole else { return false }
    if window.subrole == WindowEligibilityPolicy.standardWindowSubrole || window.isMinimized {
      return true
    }
    return window.status == .ineligible(.appHidden) && window.canMinimize
  }

  /// Windows of every running instance of the item, oldest instance first.
  static func windows(
    for item: TaskbarItem,
    in windowsByPID: [pid_t: [TaskbarWindow]]
  ) -> [TaskbarWindow] {
    item.pids.flatMap { windowsByPID[$0] ?? [] }
  }

  /// Without a window list (no Accessibility access) every click behaves like the Dock.
  /// Clicking the button of an app that is in front with its only window showing minimizes that
  /// window, so clicking the same button toggles it like on Windows. A window that cannot be
  /// minimized is just brought forward.
  static func clickAction(
    for item: TaskbarItem,
    windows: [TaskbarWindow],
    isWindowListAvailable: Bool
  ) -> TaskbarClickAction {
    guard isWindowListAvailable, item.isRunning else { return .open }
    switch windows.count {
    case 0: return .open
    case 1:
      let window = windows[0]
      let isInFront = item.isActive && !window.isMinimized
      return isInFront && window.canMinimize ? .minimize(window) : .focus(window)
    default: return .choose(windows)
    }
  }
}
