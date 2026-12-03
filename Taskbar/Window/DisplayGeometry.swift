import CoreGraphics

/// A display as reported by AppKit, in AppKit global coordinates.
nonisolated struct DisplayDescriptor: Sendable, Equatable {
  let displayID: CGDirectDisplayID
  /// Full display frame (AppKit coordinates).
  let frame: CGRect
  /// Frame excluding the menu bar and a visible Dock (AppKit coordinates).
  let visibleFrame: CGRect
}

/// The strip a bar occupies on one display and the area left for application windows.
nonisolated struct ReservedArea: Sendable, Equatable {
  let displayID: CGDirectDisplayID
  /// Bar frame in AppKit coordinates.
  let barFrame: CGRect
  /// Area available to windows, in AppKit coordinates.
  let usableFrame: CGRect
  /// Area available to windows, in Accessibility coordinates.
  let usableFrameAX: CGRect
}

/// A display as the work-area engine sees it, in Accessibility coordinates.
nonisolated struct DisplayInfo: Sendable, Equatable {
  let displayID: CGDirectDisplayID
  let boundsAX: CGRect
  /// Nil when no bar is shown on this display.
  let reservedArea: ReservedArea?
}

nonisolated enum DisplayGeometry {
  /// A bottom `visibleFrame` inset above this means the Dock is pinned visible at the bottom.
  /// An auto-hidden Dock leaves only a few points.
  static let visibleDockInsetThreshold: CGFloat = 10

  /// Bar frame flush with the left, right and bottom edges of the display. If the Dock is
  /// permanently visible at the bottom, the bar sits directly above it instead of under it.
  static func barFrame(for display: DisplayDescriptor, barHeight: CGFloat) -> CGRect {
    let bottomInset = display.visibleFrame.minY - display.frame.minY
    let baseY = bottomInset > visibleDockInsetThreshold
      ? display.visibleFrame.minY
      : display.frame.minY
    return CGRect(x: display.frame.minX, y: baseY, width: display.frame.width, height: barHeight)
  }

  /// The visible frame with everything at or below the top edge of the bar removed.
  static func usableFrame(visibleFrame: CGRect, barFrame: CGRect) -> CGRect {
    let minY = max(visibleFrame.minY, barFrame.maxY)
    let height = max(0, visibleFrame.maxY - minY)
    return CGRect(x: visibleFrame.minX, y: minY, width: visibleFrame.width, height: height)
  }

  /// Builds the reserved area from the bar's actual frame (the panel frame is the source of truth).
  static func reservedArea(
    displayID: CGDirectDisplayID,
    visibleFrame: CGRect,
    actualBarFrame: CGRect,
    primaryScreenHeight: CGFloat
  ) -> ReservedArea {
    let usable = usableFrame(visibleFrame: visibleFrame, barFrame: actualBarFrame)
    return ReservedArea(
      displayID: displayID,
      barFrame: actualBarFrame,
      usableFrame: usable,
      usableFrameAX: AXCoordinateConverter.axRect(
        fromAppKit: usable,
        primaryScreenHeight: primaryScreenHeight
      )
    )
  }

  /// The display a window belongs to: the one with the largest intersection area.
  /// Returns nil when the window does not intersect any display.
  static func hostDisplay(forWindowFrameAX frame: CGRect, displays: [DisplayInfo]) -> DisplayInfo? {
    var best: (display: DisplayInfo, area: CGFloat)?
    for display in displays {
      let intersection = frame.intersection(display.boundsAX)
      guard !intersection.isNull, !intersection.isEmpty else { continue }
      let area = intersection.width * intersection.height
      if area > (best?.area ?? 0) {
        best = (display, area)
      }
    }
    return best?.display
  }
}
