import CoreGraphics

nonisolated enum FrameAdjustment: Sendable, Equatable {
  case none
  /// Move without resizing. Origin is in Accessibility coordinates.
  case move(to: CGPoint)
  /// Move to the top of the usable area and shrink to fit.
  case moveAndResize(origin: CGPoint, size: CGSize)
  case impossible(UnsupportedReason)

  /// The frame the window should have afterwards, given its current frame.
  func targetFrame(from current: CGRect) -> CGRect? {
    switch self {
    case .none, .impossible:
      return nil
    case .move(let origin):
      return CGRect(origin: origin, size: current.size)
    case .moveAndResize(let origin, let size):
      return CGRect(origin: origin, size: size)
    }
  }
}

/// Pure geometry for keeping a window out of the reserved strip. All rects are Accessibility
/// coordinates (y grows downward), so the bottom edge of a window is `maxY`.
nonisolated enum WindowFrameAdjuster {
  /// Sub-point differences come from rounding in apps and AX; ignore them.
  static let tolerance: CGFloat = 1

  static func overlapsReservedStrip(frame: CGRect, usableFrameAX: CGRect) -> Bool {
    frame.maxY > usableFrameAX.maxY + tolerance
  }

  /// Prefers moving the window up at its current size. Shrinks height only when the window is
  /// taller than the usable area. Never changes x or width.
  static func adjustment(
    for frame: CGRect,
    usableFrameAX usable: CGRect,
    isPositionSettable: Bool,
    isSizeSettable: Bool
  ) -> FrameAdjustment {
    guard overlapsReservedStrip(frame: frame, usableFrameAX: usable) else { return .none }
    guard usable.height > 0 else { return .impossible(.usableAreaEmpty) }
    guard isPositionSettable else { return .impossible(.positionNotSettable) }

    if frame.height <= usable.height + tolerance {
      let y = max(usable.minY, usable.maxY - frame.height)
      return .move(to: CGPoint(x: frame.minX, y: y))
    }

    guard isSizeSettable else { return .impossible(.sizeNotSettable) }
    return .moveAndResize(
      origin: CGPoint(x: frame.minX, y: usable.minY),
      size: CGSize(width: frame.width, height: usable.height)
    )
  }

  static func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
    abs(lhs.minX - rhs.minX) <= tolerance
      && abs(lhs.minY - rhs.minY) <= tolerance
      && abs(lhs.width - rhs.width) <= tolerance
      && abs(lhs.height - rhs.height) <= tolerance
  }
}
