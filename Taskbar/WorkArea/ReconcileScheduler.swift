import CoreGraphics
import Foundation

nonisolated enum ReconcileTarget: Hashable, Sendable {
  case window(WindowID)
  /// Re-read the app's window list (a window was created or focus changed).
  case app(pid_t)
}

nonisolated struct DueWork: Sendable, Equatable {
  var isFullPass: Bool
  var targets: Set<ReconcileTarget>
}

nonisolated enum CorrectionGate: Sendable, Equatable {
  case allowed
  case blocked(OverrideKind)
}

/// Pure bookkeeping for when to reconcile and whether a correction is allowed. Time is passed in
/// (monotonic seconds) so the rules are testable.
///
/// - Debounce: work becomes due after `quietPeriod` without new events and only while no mouse
///   button is down, so windows are never snapped mid-drag.
/// - Self-change detection: frames the engine just wrote are ignored for `selfChangeGrace`.
/// - Contest detection: after `contestLimit` corrections inside `contestWindow`, the window is left
///   alone and reported, instead of fighting the app, another window manager or the user.
nonisolated struct ReconcileScheduler: Sendable {
  nonisolated struct Configuration: Sendable {
    var quietPeriod: TimeInterval = 0.25
    var selfChangeGrace: TimeInterval = 1.0
    var contestLimit = 3
    var contestWindow: TimeInterval = 10
  }

  private nonisolated struct History: Sendable {
    var expectedFrame: CGRect?
    var expectedFrameDeadline: TimeInterval = 0
    var corrections: [TimeInterval] = []
    var lastUserInteraction: TimeInterval?
    var override: OverrideKind?
  }

  /// Absorbs floating-point jitter between a timer's fire date and the measured time.
  private static let timingSlack: TimeInterval = 0.001

  let configuration: Configuration
  private(set) var pendingTargets: Set<ReconcileTarget> = []
  private(set) var isFullPassPending = false
  private var lastEventAt: TimeInterval?
  private var histories: [WindowID: History] = [:]

  init(configuration: Configuration = Configuration()) {
    self.configuration = configuration
  }

  var hasPendingWork: Bool { isFullPassPending || !pendingTargets.isEmpty }

  // MARK: Debounce

  mutating func markDirty(_ target: ReconcileTarget, isMouseDown: Bool, now: TimeInterval) {
    pendingTargets.insert(target)
    lastEventAt = now
    if isMouseDown, case .window(let id) = target {
      histories[id, default: History()].lastUserInteraction = now
    }
  }

  mutating func markFullPass(now: TimeInterval) {
    isFullPassPending = true
    lastEventAt = now
  }

  /// Seconds until pending work may run, or nil when nothing is pending.
  func delayUntilDue(now: TimeInterval, isMouseDown: Bool) -> TimeInterval? {
    guard hasPendingWork else { return nil }
    if isMouseDown { return configuration.quietPeriod }
    guard let lastEventAt else { return 0 }
    return max(0, configuration.quietPeriod - (now - lastEventAt))
  }

  /// Returns and clears the pending work if it is due.
  mutating func takeDueWork(now: TimeInterval, isMouseDown: Bool) -> DueWork? {
    guard hasPendingWork, !isMouseDown else { return nil }
    if let lastEventAt, now - lastEventAt + Self.timingSlack < configuration.quietPeriod {
      return nil
    }
    let work = DueWork(isFullPass: isFullPassPending, targets: pendingTargets)
    pendingTargets.removeAll()
    isFullPassPending = false
    return work
  }

  // MARK: Self-change detection

  func isSelfGenerated(_ id: WindowID, frame: CGRect, now: TimeInterval) -> Bool {
    guard let history = histories[id],
      let expected = history.expectedFrame,
      now <= history.expectedFrameDeadline
    else { return false }
    return WindowFrameAdjuster.framesMatch(expected, frame)
  }

  // MARK: Contest detection

  /// Decides whether the engine may correct the window now. Records an override when the limit
  /// is reached.
  mutating func gate(_ id: WindowID, now: TimeInterval) -> CorrectionGate {
    var history = histories[id, default: History()]
    defer { histories[id] = history }

    if let override = history.override { return .blocked(override) }

    history.corrections.removeAll { now - $0 > configuration.contestWindow }
    guard history.corrections.count >= configuration.contestLimit else { return .allowed }

    let isUserInvolved = history.lastUserInteraction.map {
      now - $0 <= configuration.contestWindow
    } ?? false
    let kind: OverrideKind = isUserInvolved ? .userOverride : .contested
    history.override = kind
    return .blocked(kind)
  }

  mutating func recordCorrection(_ id: WindowID, expectedFrame: CGRect, now: TimeInterval) {
    var history = histories[id, default: History()]
    history.corrections.append(now)
    history.expectedFrame = expectedFrame
    history.expectedFrameDeadline = now + configuration.selfChangeGrace
    histories[id] = history
  }

  /// The window is outside the strip again; a later overlap gets handled again. The correction
  /// log is kept (it ages out) so a ping-pong cannot reset the limit.
  mutating func markCompliant(_ id: WindowID) {
    histories[id]?.override = nil
  }

  func override(for id: WindowID) -> OverrideKind? {
    histories[id]?.override
  }

  /// "Retry" from the UI: forget the override and the correction log.
  mutating func clearOverride(_ id: WindowID) {
    histories[id]?.override = nil
    histories[id]?.corrections.removeAll()
  }

  mutating func clearAllOverrides() {
    for id in histories.keys {
      clearOverride(id)
    }
  }

  mutating func forget(_ id: WindowID) {
    histories[id] = nil
    pendingTargets.remove(.window(id))
  }
}
