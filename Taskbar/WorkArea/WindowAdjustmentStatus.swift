import CoreGraphics
import Foundation

/// Stable identifier the engine assigns to each window it tracks. AX elements never leave the AX
/// thread, so the UI refers to windows through this id.
nonisolated struct WindowID: Hashable, Comparable, Sendable, CustomStringConvertible {
  let rawValue: Int

  static func < (lhs: WindowID, rhs: WindowID) -> Bool { lhs.rawValue < rhs.rawValue }

  var description: String { "#\(rawValue)" }
}

nonisolated enum IneligibilityReason: String, Sendable, Equatable {
  case ownApp = "Taskbar's own window"
  case appHidden = "App is hidden"
  case notAWindow = "Not an AXWindow"
  case nonStandardSubrole = "Not a standard window"
  case minimized = "Minimized"
  case fullScreen = "Full screen"
  case modal = "Modal"
  case noFrame = "No readable frame"
  case offScreen = "Not on any display"
  case noBarOnDisplay = "No bar on this display"
}

nonisolated enum UnsupportedReason: String, Sendable, Equatable {
  case positionNotSettable = "Position not settable"
  case sizeNotSettable = "Too tall and size not settable"
  case usableAreaEmpty = "No usable area above the bar"
}

nonisolated enum FailureReason: Sendable, Equatable {
  /// The app refused to shrink below a height that still overlaps the bar.
  case minimumSizeTooLarge
  /// The write reported success but the read-back frame still overlaps.
  case notApplied
  /// An AX call failed.
  case axError(AXFailure)

  var description: String {
    switch self {
    case .minimumSizeTooLarge: return "Minimum height too large"
    case .notApplied: return "App ignored the new frame"
    case .axError(let failure): return "AX error: \(failure.name)"
    }
  }
}

nonisolated enum AdjustmentKind: String, Sendable, Equatable {
  case moved = "Moved above bar"
  case movedAndResized = "Moved and resized above bar"
}

nonisolated enum OverrideKind: String, Sendable, Equatable {
  /// Something other than the user keeps moving the window back (the app or a window manager).
  case contested = "Contested by app or window manager"
  /// The user keeps placing the window under the bar on purpose.
  case userOverride = "User placed it under the bar"
}

nonisolated enum WindowAdjustmentStatus: Sendable, Equatable {
  case compliant
  case adjusted(AdjustmentKind)
  case ineligible(IneligibilityReason)
  case excluded
  case unsupported(UnsupportedReason)
  case failed(FailureReason)
  case overridden(OverrideKind)
  case appUnresponsive
  case paused

  /// True when the engine is not keeping this window out of the reserved strip.
  var isUnmanaged: Bool {
    switch self {
    case .compliant, .adjusted, .ineligible:
      return false
    case .excluded, .unsupported, .failed, .overridden, .appUnresponsive, .paused:
      return true
    }
  }

  var description: String {
    switch self {
    case .compliant: return "OK"
    case .adjusted(let kind): return kind.rawValue
    case .ineligible(let reason): return "Ignored: \(reason.rawValue)"
    case .excluded: return "App excluded"
    case .unsupported(let reason): return "Unsupported: \(reason.rawValue)"
    case .failed(let reason): return "Failed: \(reason.description)"
    case .overridden(let kind): return "Stopped: \(kind.rawValue)"
    case .appUnresponsive: return "App not responding to AX"
    case .paused: return "Not adjusted (paused or turned off)"
    }
  }
}

/// A read-only description of one window, published to the UI.
nonisolated struct WindowDiagnostic: Identifiable, Sendable, Equatable {
  let id: WindowID
  let pid: pid_t
  let cgWindowID: CGWindowID?
  let appName: String
  let bundleIdentifier: String?
  let title: String
  let role: String?
  let subrole: String?
  let frameAX: CGRect?
  let frameAppKit: CGRect?
  let displayID: CGDirectDisplayID?
  let overlapsReservedStrip: Bool
  let isFullScreen: Bool
  let isMinimized: Bool
  /// The window has a close / minimize button, so the bar can offer Close / Minimize.
  let canClose: Bool
  let canMinimize: Bool
  let isPositionSettable: Bool
  let isSizeSettable: Bool
  let status: WindowAdjustmentStatus
  let lastError: AXFailure?

  /// A window the bar currently covers (or would cover) and that the engine is not fixing.
  var isProblem: Bool { overlapsReservedStrip && status.isUnmanaged }
}

nonisolated enum EngineState: String, Sendable, Equatable {
  case stopped = "Stopped"
  case active = "Active"
  case paused = "Paused"
  case disabled = "Disabled"
}

nonisolated struct WorkAreaSnapshot: Sendable, Equatable {
  var engineState: EngineState
  var windows: [WindowDiagnostic]
  /// Apps whose windows cannot be listed or that are in AX back-off, as readable messages.
  var appIssues: [String]

  static let empty = WorkAreaSnapshot(engineState: .stopped, windows: [], appIssues: [])

  var problemWindows: [WindowDiagnostic] { windows.filter(\.isProblem) }
}
