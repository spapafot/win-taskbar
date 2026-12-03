import CoreGraphics

/// Everything the engine needs from the main thread, as one value.
nonisolated struct WorkAreaConfiguration: Sendable, Equatable {
  nonisolated enum Mode: Sendable, Equatable {
    /// Keep eligible windows above the bar.
    case active
    /// Temporarily stop writing frames; keep diagnostics running.
    case paused
    /// "Keep windows above taskbar" is off; adjusted windows are restored where safe.
    case disabled
  }

  var mode: Mode
  var displays: [DisplayInfo]
  var primaryScreenHeight: CGFloat
  var excludedBundleIDs: Set<String>
  var ownPID: pid_t
}
