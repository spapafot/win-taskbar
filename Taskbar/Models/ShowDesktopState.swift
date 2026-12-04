import Foundation

/// What Show desktop does on each click, kept free of AppKit so it can be tested.
///
/// A click hides every app that shows a window. When nothing shows a window, a click brings
/// back the apps hidden before and the app that was in front. An app the user brings back by
/// hand in between is hidden again by the next click and restored with the others after.
nonisolated struct ShowDesktopState: Equatable {
  nonisolated enum Step: Equatable {
    case hide([pid_t])
    case restore(apps: [pid_t], frontApp: pid_t?)
    case nothing
  }

  /// Hidden by Show desktop and not brought back yet, in the order they were hidden.
  private(set) var hiddenApps: [pid_t] = []
  /// The app in front when its windows were last hidden; it comes forward again on restore.
  private(set) var frontApp: pid_t?

  /// `visibleApps`: apps showing a window now. `frontmostApp`: the active app.
  mutating func click(visibleApps: [pid_t], frontmostApp: pid_t?) -> Step {
    if !visibleApps.isEmpty {
      if let frontmostApp, visibleApps.contains(frontmostApp) {
        frontApp = frontmostApp
      }
      hiddenApps += visibleApps.filter { !hiddenApps.contains($0) }
      return .hide(visibleApps)
    }
    guard !hiddenApps.isEmpty else { return .nothing }
    let step = Step.restore(apps: hiddenApps, frontApp: frontApp)
    self = ShowDesktopState()
    return step
  }
}
