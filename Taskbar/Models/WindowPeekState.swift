import Foundation

/// Commands emitted by `WindowPeekState` for `WindowPeekController` to execute.
nonisolated enum WindowPeekCommand: Equatable, Sendable {
  case schedulePeek(windowID: WindowID, delay: TimeInterval)
  case cancelPeek
  case scheduleHide(delay: TimeInterval)
  case cancelHide
  case showPeek(windowID: WindowID)
  case hidePeek
}

/// Pure state machine governing Aero Peek-style full-window overlays when hovering preview cards.
///
/// - Hovering a preview card schedules a short delay (350 ms) before peeking.
/// - Moving from one card to another while peeking switches immediately (0 ms) and tolerates the
///   brief gap between adjacent cards via a short hide grace period (120 ms).
/// - Dismissing (clicking a card, closing the preview strip, etc.) hides immediately.
nonisolated struct WindowPeekState: Equatable, Sendable {
  static let peekDelay: TimeInterval = 0.35
  static let gapGraceDelay: TimeInterval = 0.12

  enum Phase: Equatable, Sendable {
    case idle
    case pending(windowID: WindowID)
    case peeking(windowID: WindowID)
  }

  private(set) var phase: Phase = .idle
  private(set) var hoveredWindowID: WindowID?

  var activeWindowID: WindowID? {
    guard case .peeking(let windowID) = phase else { return nil }
    return windowID
  }

  mutating func hoverChanged(
    windowID: WindowID?,
    canPeek: Bool
  ) -> [WindowPeekCommand] {
    hoveredWindowID = windowID

    guard canPeek, let windowID else {
      switch phase {
      case .idle:
        return []
      case .pending:
        phase = .idle
        return [.cancelPeek]
      case .peeking:
        if !canPeek {
          phase = .idle
          return [.cancelPeek, .cancelHide, .hidePeek]
        }
        return [.scheduleHide(delay: Self.gapGraceDelay)]
      }
    }

    switch phase {
    case .idle:
      phase = .pending(windowID: windowID)
      return [.schedulePeek(windowID: windowID, delay: Self.peekDelay)]
    case .pending(let pendingID):
      guard pendingID != windowID else { return [] }
      phase = .pending(windowID: windowID)
      return [.cancelPeek, .schedulePeek(windowID: windowID, delay: Self.peekDelay)]
    case .peeking(let activeID):
      if activeID == windowID {
        return [.cancelHide]
      }
      phase = .peeking(windowID: windowID)
      return [.cancelPeek, .cancelHide, .showPeek(windowID: windowID)]
    }
  }

  mutating func peekTimerFired(windowID: WindowID, canPeek: Bool) -> [WindowPeekCommand] {
    guard case .pending(let pendingID) = phase, pendingID == windowID else { return [] }
    guard canPeek, hoveredWindowID == windowID else {
      phase = .idle
      return []
    }
    phase = .peeking(windowID: windowID)
    return [.cancelHide, .showPeek(windowID: windowID)]
  }

  mutating func hideTimerFired() -> [WindowPeekCommand] {
    guard case .peeking(let activeID) = phase else { return [] }
    if hoveredWindowID == activeID {
      return []
    }
    phase = .idle
    return [.hidePeek]
  }

  mutating func dismiss() -> [WindowPeekCommand] {
    hoveredWindowID = nil
    switch phase {
    case .idle:
      return []
    case .pending:
      phase = .idle
      return [.cancelPeek]
    case .peeking:
      phase = .idle
      return [.cancelPeek, .cancelHide, .hidePeek]
    }
  }
}
