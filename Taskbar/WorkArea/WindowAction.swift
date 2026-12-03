/// Something the user asked the bar to do to one window.
nonisolated enum WindowAction: Sendable, Equatable {
  /// Restore if minimized, raise it, and bring its app forward.
  case focus
  case minimize
  case restore
  case close
}

nonisolated enum WindowActionResult: Sendable, Equatable {
  case done
  /// The window closed or the engine stopped tracking it.
  case windowGone
  /// The window does not offer this action (no button, attribute not settable).
  case unsupported
  case failed(AXFailure)
  /// No Accessibility access, so there is no engine to ask.
  case engineStopped
}
