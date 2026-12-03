import CoreGraphics

/// Facts about a running application, captured on the main thread.
nonisolated struct AppContext: Sendable, Equatable {
  let pid: pid_t
  let bundleIdentifier: String?
  let name: String
  let isHidden: Bool
  /// `.regular` activation policy (shown in the Dock / taskbar). Accessory apps can still own
  /// standard windows, such as a menu bar app's settings window, so they are managed too.
  let isRegular: Bool
}

/// The window attributes the policy and adjuster need, read in one AX round trip.
nonisolated struct WindowAttributes: Sendable, Equatable {
  var role: String?
  var subrole: String?
  var title: String?
  var isMinimized: Bool
  var isFullScreen: Bool
  var isModal: Bool
  /// Frame in Accessibility coordinates; nil when position or size could not be read.
  var frame: CGRect?
  var isPositionSettable: Bool
  var isSizeSettable: Bool
  var hasCloseButton = false
  var hasMinimizeButton = false
}

nonisolated enum EligibilityDecision: Sendable, Equatable {
  case eligible
  case excluded
  case ineligible(IneligibilityReason)
}

nonisolated enum WindowEligibilityPolicy {
  static let windowRole = "AXWindow"
  static let standardWindowSubrole = "AXStandardWindow"

  /// Decides whether the engine may manage a window. Structural checks come first so that only
  /// real standard windows of excluded apps are reported as "excluded".
  static func evaluate(
    window: WindowAttributes,
    app: AppContext,
    ownPID: pid_t,
    excludedBundleIDs: Set<String>,
    hostDisplay: DisplayInfo?
  ) -> EligibilityDecision {
    if app.pid == ownPID { return .ineligible(.ownApp) }
    if app.isHidden { return .ineligible(.appHidden) }
    if window.role != windowRole { return .ineligible(.notAWindow) }
    if window.subrole != standardWindowSubrole { return .ineligible(.nonStandardSubrole) }
    if window.isMinimized { return .ineligible(.minimized) }
    if window.isFullScreen { return .ineligible(.fullScreen) }
    if window.isModal { return .ineligible(.modal) }
    if window.frame == nil { return .ineligible(.noFrame) }
    guard let hostDisplay else { return .ineligible(.offScreen) }
    if hostDisplay.reservedArea == nil { return .ineligible(.noBarOnDisplay) }
    if let bundleID = app.bundleIdentifier, excludedBundleIDs.contains(bundleID) {
      return .excluded
    }
    return .eligible
  }
}
