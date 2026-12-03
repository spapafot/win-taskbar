import CoreGraphics

/// Converts between the two global coordinate spaces macOS uses.
///
/// - AppKit (`NSScreen.frame`, `NSWindow.frame`): origin at the bottom-left of the primary display
///   (`NSScreen.screens[0]`), y grows upward.
/// - Accessibility / CoreGraphics (`kAXPositionAttribute`, `CGDisplayBounds`): origin at the
///   top-left of the primary display, y grows downward.
///
/// The primary display is the one that holds the menu bar origin, not `NSScreen.main` (which is the
/// screen of the key window).
nonisolated enum AXCoordinateConverter {
  static func axRect(fromAppKit rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
    CGRect(
      x: rect.minX,
      y: primaryScreenHeight - rect.maxY,
      width: rect.width,
      height: rect.height
    )
  }

  static func appKitRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
    // The flip is its own inverse.
    axRect(fromAppKit: rect, primaryScreenHeight: primaryScreenHeight)
  }
}
