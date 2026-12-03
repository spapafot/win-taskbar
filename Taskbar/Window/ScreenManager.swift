import AppKit
import os

/// Reports display, wake and Space changes, and maps `NSScreen` to display ids.
@MainActor
final class ScreenManager {
  enum Event {
    /// Displays attached/detached, resolution, arrangement or Dock/menu bar changes.
    case screenParametersChanged
    case didWake
    case activeSpaceChanged
  }

  var onEvent: ((Event) -> Void)?
  private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

  func start() {
    guard tokens.isEmpty else { return }
    let appCenter = NotificationCenter.default
    let workspace = NSWorkspace.shared.notificationCenter
    let screensChanged = NSApplication.didChangeScreenParametersNotification
    observe(appCenter, screensChanged, .screenParametersChanged)
    observe(workspace, NSWorkspace.didWakeNotification, .didWake)
    observe(workspace, NSWorkspace.screensDidWakeNotification, .didWake)
    observe(workspace, NSWorkspace.activeSpaceDidChangeNotification, .activeSpaceChanged)
  }

  func stop() {
    for (center, token) in tokens {
      center.removeObserver(token)
    }
    tokens.removeAll()
  }

  private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ event: Event) {
    let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.onEvent?(event) }
    }
    tokens.append((center, token))
  }

  static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
  }

  /// The display that holds the global coordinate origin (menu bar display).
  static var primaryScreen: NSScreen? { NSScreen.screens.first }

  /// Checks the AppKit-to-AX conversion against CoreGraphics for every display. A mismatch means
  /// window frames would be compared against the wrong strip, so it is logged as an error.
  static func verifyCoordinateConversion() -> Bool {
    guard let primary = primaryScreen else { return true }
    var allMatch = true
    for screen in NSScreen.screens {
      guard let displayID = displayID(of: screen) else { continue }
      let converted = AXCoordinateConverter.axRect(
        fromAppKit: screen.frame,
        primaryScreenHeight: primary.frame.height
      )
      let reported = CGDisplayBounds(displayID)
      if !WindowFrameAdjuster.framesMatch(converted, reported) {
        allMatch = false
        let message = "Display \(displayID): converted \(converted) != CGDisplayBounds \(reported)"
        Log.geometry.error("\(message, privacy: .public)")
      }
    }
    return allMatch
  }
}
