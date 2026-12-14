import ApplicationServices
import CoreGraphics

/// Hashable wrapper so AX elements can key dictionaries. AX elements for the same window compare
/// equal with `CFEqual` even when they are different references.
nonisolated struct AXElementKey: Hashable {
  let element: AXUIElement

  static func == (lhs: AXElementKey, rhs: AXElementKey) -> Bool {
    CFEqual(lhs.element, rhs.element)
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(CFHash(element))
  }
}

/// An application the engine observes. Confined to the AX thread.
nonisolated final class ManagedApp {
  var context: AppContext
  let element: AXUIElement
  var observer: AccessibilityObserver?
  var observerAttempts = 0
  var consecutiveTimeouts = 0
  /// While set and in the future, the app is skipped (it did not answer AX requests).
  var unresponsiveUntil: TimeInterval?
  /// How many backoffs in a row the app stayed silent through; each one doubles the next.
  var backoffLevel = 0
  /// Last failure reading the app's window list; nil after a successful read.
  var lastWindowListError: AXFailure?
  var windows: [AXElementKey: ManagedWindow] = [:]

  init(context: AppContext, element: AXUIElement) {
    self.context = context
    self.element = element
  }
}

/// A window the engine tracks. Confined to the AX thread.
nonisolated final class ManagedWindow {
  let id: WindowID
  let pid: pid_t
  let element: AXUIElement
  /// WindowServer id read once at discovery; immutable for the lifetime of the window.
  let cgWindowID: CGWindowID?
  var attributes: WindowAttributes?
  var displayID: CGDirectDisplayID?
  var overlapsReservedStrip = false
  var status: WindowAdjustmentStatus = .compliant
  var lastError: AXFailure?
  var isObserved = false
  /// Frame before the engine's first adjustment, kept while the engine still owns the change.
  var originalFrame: CGRect?
  /// Frame the engine last wrote and verified. Cleared as soon as anything else changes the frame.
  var appliedFrame: CGRect?
  /// Frame at which an adjustment last failed; no retry until the frame changes or the user
  /// asks for a retry.
  var failedAtFrame: CGRect?

  init(id: WindowID, pid: pid_t, element: AXUIElement, cgWindowID: CGWindowID? = nil) {
    self.id = id
    self.pid = pid
    self.element = element
    self.cgWindowID = cgWindowID
  }
}

/// Lookup tables for apps and windows. Confined to the AX thread.
nonisolated struct WindowRegistry {
  private(set) var apps: [pid_t: ManagedApp] = [:]
  private(set) var windowsByID: [WindowID: ManagedWindow] = [:]
  private var nextWindowID = 1

  var allWindows: Dictionary<WindowID, ManagedWindow>.Values { windowsByID.values }

  func app(_ pid: pid_t) -> ManagedApp? { apps[pid] }

  func window(_ id: WindowID) -> ManagedWindow? { windowsByID[id] }

  mutating func insert(_ app: ManagedApp) {
    apps[app.context.pid] = app
  }

  /// Removes the app and returns it so the caller can tear down its observer and windows.
  mutating func removeApp(_ pid: pid_t) -> ManagedApp? {
    guard let app = apps.removeValue(forKey: pid) else { return nil }
    for window in app.windows.values {
      windowsByID[window.id] = nil
    }
    return app
  }

  mutating func addWindow(_ element: AXUIElement, to app: ManagedApp) -> ManagedWindow {
    let window = ManagedWindow(
      id: WindowID(rawValue: nextWindowID),
      pid: app.context.pid,
      element: element,
      cgWindowID: AXClient.cgWindowID(of: element)
    )
    nextWindowID += 1
    app.windows[AXElementKey(element: element)] = window
    windowsByID[window.id] = window
    return window
  }

  mutating func removeWindow(_ window: ManagedWindow) {
    windowsByID[window.id] = nil
    apps[window.pid]?.windows[AXElementKey(element: window.element)] = nil
  }

  mutating func removeAll() {
    apps.removeAll()
    windowsByID.removeAll()
  }
}
