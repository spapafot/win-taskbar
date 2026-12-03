import CoreGraphics
import Foundation

/// A window that AX reports as full screen (`AXFullScreen`).
nonisolated struct FullScreenWindow: Sendable, Equatable {
  let pid: pid_t
  let frameAX: CGRect
  let displayID: CGDirectDisplayID
}

/// A normal-layer window that the window server reports as on screen. Its bounds use the same
/// top-left origin as AX.
nonisolated struct OnScreenWindow: Sendable, Equatable {
  let pid: pid_t
  let bounds: CGRect
}

/// Finds the displays that currently show a full-screen window, so the bar can step aside there.
///
/// Neither public API is enough on its own. AX says which windows are full screen, but may also
/// list windows on Spaces that are not visible. The window server lists only windows on the
/// visible Spaces, but cannot tell a full-screen window from a large normal one. A window that
/// passes both checks is a full-screen window the user is looking at.
///
/// The panel's collection behavior alone does not keep it out of full-screen Spaces: without
/// `.fullScreenAuxiliary` it was still on screen over a full-screen window on macOS 26.
nonisolated enum FullScreenDetector {
  static func displaysShowingFullScreen(
    fullScreenWindows: [FullScreenWindow],
    onScreenWindows: [OnScreenWindow]
  ) -> Set<CGDirectDisplayID> {
    var displayIDs = Set<CGDirectDisplayID>()
    for window in fullScreenWindows {
      let isOnScreen = onScreenWindows.contains { candidate in
        candidate.pid == window.pid
          && WindowFrameAdjuster.framesMatch(candidate.bounds, window.frameAX)
      }
      if isOnScreen {
        displayIDs.insert(window.displayID)
      }
    }
    return displayIDs
  }

  /// Normal-layer windows on the visible Spaces. Owner and bounds are readable without Screen
  /// Recording access; only window titles would need it.
  static func onScreenWindows() -> [OnScreenWindow] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let entries = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return entries.compactMap { entry in
      guard (entry[kCGWindowLayer as String] as? Int) == 0,
        let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
        let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
        let bounds = CGRect(dictionaryRepresentation: boundsDictionary)
      else { return nil }
      return OnScreenWindow(pid: pid, bounds: bounds)
    }
  }
}
