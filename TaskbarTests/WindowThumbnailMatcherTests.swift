import CoreGraphics
import Testing
@testable import Taskbar

struct WindowThumbnailMatcherTests {
  private func taskbarWindow(
    id: Int = 1,
    pid: pid_t = 100,
    cgWindowID: CGWindowID? = nil,
    title: String = "Doc"
  ) -> TaskbarWindow {
    TaskbarWindow(
      id: WindowID(rawValue: id),
      pid: pid,
      cgWindowID: cgWindowID,
      title: title,
      isMinimized: false,
      canMinimize: true,
      canClose: true
    )
  }

  @Test func shouldPreferExactCGWindowIDMatch() {
    let window = taskbarWindow(pid: 100, cgWindowID: 55, title: "Same")
    let candidates = [
      CaptureWindowDescriptor(
        windowID: 54,
        pid: 100,
        frame: CGRect(x: 0, y: 0, width: 800, height: 600),
        title: "Same",
        isOnScreen: true
      ),
      CaptureWindowDescriptor(
        windowID: 55,
        pid: 100,
        frame: CGRect(x: 0, y: 0, width: 800, height: 600),
        title: "Same",
        isOnScreen: true
      ),
    ]

    let match = WindowThumbnailMatcher.match(
      window: window,
      frameAX: CGRect(x: 0, y: 0, width: 800, height: 600),
      in: candidates
    )

    #expect(match?.windowID == 55)
  }

  @Test func shouldFallbackToFrameAndTitleWhenCGWindowIDUnavailable() {
    let window = taskbarWindow(pid: 100, cgWindowID: nil, title: "Second")
    let frame = CGRect(x: 10, y: 20, width: 900, height: 600)
    let candidates = [
      CaptureWindowDescriptor(windowID: 1, pid: 100, frame: frame, title: "First", isOnScreen: true),
      CaptureWindowDescriptor(windowID: 2, pid: 100, frame: frame, title: "Second", isOnScreen: true),
      CaptureWindowDescriptor(windowID: 3, pid: 200, frame: frame, title: "Second", isOnScreen: true),
    ]

    let match = WindowThumbnailMatcher.match(window: window, frameAX: frame, in: candidates)

    #expect(match?.windowID == 2)
  }

  @Test func shouldPreserveAspectRatioForLandscapeAndPortraitWindows() {
    let maxBox = CGSize(width: 208, height: 124)

    let landscape = WindowThumbnailMatcher.pixelSize(
      for: CGSize(width: 1600, height: 800),
      maxPointSize: maxBox,
      scale: 2
    )
    #expect(landscape == ThumbnailPixelSize(width: 416, height: 208))

    let portrait = WindowThumbnailMatcher.pixelSize(
      for: CGSize(width: 400, height: 800),
      maxPointSize: maxBox,
      scale: 2
    )
    #expect(portrait == ThumbnailPixelSize(width: 124, height: 248))
  }

  @Test func shouldNotUpscaleTinyWindowsPastDisplayScale() {
    let tiny = WindowThumbnailMatcher.pixelSize(
      for: CGSize(width: 80, height: 60),
      maxPointSize: CGSize(width: 208, height: 124),
      scale: 2
    )

    #expect(tiny == ThumbnailPixelSize(width: 160, height: 120))
  }

  @Test func shouldCapPeekPixelSizeForLargeRetinaWindows() {
    let normal = WindowThumbnailMatcher.peekPixelSize(
      for: CGSize(width: 1000, height: 700),
      scale: 2,
      maxDimension: 2560
    )
    #expect(normal == ThumbnailPixelSize(width: 2000, height: 1400))

    let huge = WindowThumbnailMatcher.peekPixelSize(
      for: CGSize(width: 2560, height: 1280),
      scale: 2,
      maxDimension: 2560
    )
    #expect(huge == ThumbnailPixelSize(width: 2560, height: 1280))
  }
}
