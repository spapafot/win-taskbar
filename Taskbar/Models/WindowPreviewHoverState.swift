import Foundation

/// Commands emitted by `WindowPreviewHoverState` for `WindowPreviewController` to execute.
nonisolated enum WindowPreviewCommand: Equatable, Sendable {
  case scheduleShow(itemID: String, delay: TimeInterval)
  case cancelShow
  case scheduleHide(delay: TimeInterval)
  case cancelHide
  case show(itemID: String)
  case hide
}

/// Pure state machine governing taskbar icon hover previews and multi-window click toggles.
///
/// - Hovering an app with 1+ windows schedules a delayed show (300 ms) when hidden.
/// - Moving horizontally to another app with 1+ windows while a preview is already visible
///   switches immediately without waiting for the show delay.
/// - Leaving the icon starts a short grace period (250 ms) so the pointer can cross the gap into
///   the preview panel without dismissing it.
/// - Clicking a 2+ window app icon toggles the preview immediately in pinned-open mode.
nonisolated struct WindowPreviewHoverState: Equatable, Sendable {
  static let showDelay: TimeInterval = 0.30
  static let hideDelay: TimeInterval = 0.25

  enum Phase: Equatable, Sendable {
    case hidden
    case pendingShow(itemID: String)
    case visible(itemID: String, pinnedByClick: Bool)
  }

  private(set) var phase: Phase = .hidden
  private(set) var hoveredIconID: String?
  private(set) var isPointerInPanel = false

  var visibleItemID: String? {
    guard case .visible(let itemID, _) = phase else { return nil }
    return itemID
  }

  mutating func iconHoverEntered(
    itemID: String,
    hasWindows: Bool,
    hoverEnabled: Bool
  ) -> [WindowPreviewCommand] {
    hoveredIconID = itemID

    guard hoverEnabled else {
      return []
    }

    guard hasWindows else {
      switch phase {
      case .hidden:
        return []
      case .pendingShow:
        phase = .hidden
        return [.cancelShow]
      case .visible(_, pinnedByClick: true):
        return []
      case .visible(_, pinnedByClick: false):
        return [.scheduleHide(delay: Self.hideDelay)]
      }
    }

    switch phase {
    case .hidden:
      phase = .pendingShow(itemID: itemID)
      return [.scheduleShow(itemID: itemID, delay: Self.showDelay)]
    case .pendingShow(let pendingID):
      guard pendingID != itemID else { return [] }
      phase = .pendingShow(itemID: itemID)
      return [.cancelShow, .scheduleShow(itemID: itemID, delay: Self.showDelay)]
    case .visible(let visibleID, _):
      if visibleID == itemID {
        return [.cancelHide]
      }
      phase = .visible(itemID: itemID, pinnedByClick: false)
      return [.cancelShow, .cancelHide, .show(itemID: itemID)]
    }
  }

  mutating func iconHoverExited(itemID: String) -> [WindowPreviewCommand] {
    if hoveredIconID == itemID {
      hoveredIconID = nil
    }

    switch phase {
    case .hidden:
      return []
    case .pendingShow(let pendingID):
      guard pendingID == itemID else { return [] }
      phase = .hidden
      return [.cancelShow]
    case .visible(let visibleID, let pinnedByClick):
      guard visibleID == itemID else { return [] }
      if pinnedByClick || isPointerInPanel {
        return []
      }
      return [.scheduleHide(delay: Self.hideDelay)]
    }
  }

  mutating func panelHoverEntered() -> [WindowPreviewCommand] {
    isPointerInPanel = true
    guard case .visible = phase else { return [] }
    return [.cancelHide]
  }

  mutating func panelHoverExited() -> [WindowPreviewCommand] {
    isPointerInPanel = false
    guard case .visible(let visibleID, let pinnedByClick) = phase else { return [] }
    if pinnedByClick || hoveredIconID == visibleID {
      return []
    }
    return [.scheduleHide(delay: Self.hideDelay)]
  }

  mutating func showTimerFired(itemID: String, hasWindows: Bool) -> [WindowPreviewCommand] {
    guard case .pendingShow(let pendingID) = phase, pendingID == itemID else { return [] }
    guard hasWindows, hoveredIconID == itemID else {
      phase = .hidden
      return []
    }
    phase = .visible(itemID: itemID, pinnedByClick: false)
    return [.cancelHide, .show(itemID: itemID)]
  }

  mutating func hideTimerFired(pointerInsideKeepZone: Bool) -> [WindowPreviewCommand] {
    guard case .visible(_, let pinnedByClick) = phase else { return [] }
    if pinnedByClick {
      return []
    }
    if pointerInsideKeepZone || isPointerInPanel {
      return [.scheduleHide(delay: Self.hideDelay)]
    }
    phase = .hidden
    return [.hide]
  }

  mutating func iconClicked(itemID: String, windowCount: Int) -> [WindowPreviewCommand] {
    guard windowCount >= 2 else {
      return dismiss()
    }
    if case .visible(let visibleID, _) = phase, visibleID == itemID {
      phase = .hidden
      isPointerInPanel = false
      return [.cancelShow, .cancelHide, .hide]
    }
    phase = .visible(itemID: itemID, pinnedByClick: true)
    return [.cancelShow, .cancelHide, .show(itemID: itemID)]
  }

  mutating func windowsChanged(for itemID: String, windowCount: Int) -> [WindowPreviewCommand] {
    guard windowCount == 0 else { return [] }
    switch phase {
    case .hidden:
      return []
    case .pendingShow(let pendingID) where pendingID == itemID:
      phase = .hidden
      return [.cancelShow]
    case .visible(let visibleID, _) where visibleID == itemID:
      phase = .hidden
      isPointerInPanel = false
      return [.cancelHide, .hide]
    default:
      return []
    }
  }

  mutating func dismiss() -> [WindowPreviewCommand] {
    isPointerInPanel = false
    switch phase {
    case .hidden:
      return []
    case .pendingShow:
      phase = .hidden
      return [.cancelShow]
    case .visible:
      phase = .hidden
      return [.cancelShow, .cancelHide, .hide]
    }
  }
}
