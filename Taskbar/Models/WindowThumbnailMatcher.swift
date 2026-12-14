import CoreGraphics
import Foundation

/// A capture-capable window reported by ScreenCaptureKit, stripped to value types for matching
/// and unit testing.
nonisolated struct CaptureWindowDescriptor: Sendable, Equatable {
  let windowID: CGWindowID
  let pid: pid_t
  let frame: CGRect
  let title: String?
  let isOnScreen: Bool
}

/// Pixel dimensions for a thumbnail screenshot.
nonisolated struct ThumbnailPixelSize: Sendable, Equatable {
  let width: Int
  let height: Int
}

/// Matches AX-discovered windows to ScreenCaptureKit windows and computes aspect-preserving
/// capture sizes.
nonisolated enum WindowThumbnailMatcher {
  /// Finds the ScreenCaptureKit window corresponding to `window`.
  ///
  /// 1. Exact match by `CGWindowID` when `_AXUIElementGetWindow` provided one.
  /// 2. Fallback when `cgWindowID` is unavailable: same process + matching frame (preferring a
  ///    matching title if two windows of the same app share a frame).
  static func match(
    window: TaskbarWindow,
    frameAX: CGRect?,
    in candidates: [CaptureWindowDescriptor]
  ) -> CaptureWindowDescriptor? {
    if let cgWindowID = window.cgWindowID {
      return candidates.first { $0.windowID == cgWindowID }
    }
    let sameProcess = candidates.filter { $0.pid == window.pid }
    guard !sameProcess.isEmpty else { return nil }

    if let frameAX {
      let frameMatches = sameProcess.filter { WindowFrameAdjuster.framesMatch($0.frame, frameAX) }
      if frameMatches.count == 1 {
        return frameMatches[0]
      }
      if !frameMatches.isEmpty, !window.title.isEmpty,
        let titleMatch = frameMatches.first(where: { $0.title == window.title })
      {
        return titleMatch
      }
      if let first = frameMatches.first {
        return first
      }
    }

    if !window.title.isEmpty,
      let titleMatch = sameProcess.first(where: { $0.title == window.title })
    {
      return titleMatch
    }
    return sameProcess.count == 1 ? sameProcess[0] : nil
  }

  /// Aspect-preserving pixel size fitting inside `maxPointSize * scale`, clamped to at least 1×1.
  static func pixelSize(
    for windowSize: CGSize,
    maxPointSize: CGSize,
    scale: CGFloat
  ) -> ThumbnailPixelSize {
    let effectiveScale = max(scale, 1)
    let maxW = max(maxPointSize.width * effectiveScale, 1)
    let maxH = max(maxPointSize.height * effectiveScale, 1)

    guard windowSize.width > 0, windowSize.height > 0 else {
      return ThumbnailPixelSize(width: Int(maxW.rounded()), height: Int(maxH.rounded()))
    }

    let ratio = min(maxW / windowSize.width, maxH / windowSize.height, effectiveScale)
    let width = max(Int((windowSize.width * ratio).rounded()), 1)
    let height = max(Int((windowSize.height * ratio).rounded()), 1)
    return ThumbnailPixelSize(width: width, height: height)
  }

  /// Aspect-preserving pixel size for a full-window peek screenshot, capped at `maxDimension`
  /// along the longest edge so 5K displays stay fast and low-memory.
  static func peekPixelSize(
    for windowSize: CGSize,
    scale: CGFloat,
    maxDimension: Int = 2560
  ) -> ThumbnailPixelSize {
    let effectiveScale = max(scale, 1)
    let cap = CGFloat(max(maxDimension, 1))
    guard windowSize.width > 0, windowSize.height > 0 else {
      return ThumbnailPixelSize(width: 1, height: 1)
    }
    let rawWidth = windowSize.width * effectiveScale
    let rawHeight = windowSize.height * effectiveScale
    let downscale = min(cap / max(rawWidth, rawHeight), 1)
    let width = max(Int((rawWidth * downscale).rounded()), 1)
    let height = max(Int((rawHeight * downscale).rounded()), 1)
    return ThumbnailPixelSize(width: width, height: height)
  }
}
