import CoreGraphics
import Testing
@testable import Taskbar

/// Usable area of a 1440x900 display with a 25 pt menu bar and a 44 pt bar (AX coordinates).
private let usable = CGRect(x: 0, y: 25, width: 1440, height: 831)

struct WindowFrameAdjusterTests {
  @Test func shouldLeaveWindowAboveTheBarAlone() {
    let frame = CGRect(x: 100, y: 100, width: 800, height: 600)

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: true
    )

    #expect(result == .none)
  }

  @Test func shouldIgnoreSubPointOverlap() {
    let frame = CGRect(x: 100, y: 256.5, width: 800, height: 600)  // bottom at 856.5

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: true
    )

    #expect(result == .none)
  }

  @Test func shouldMoveWindowUpWithoutResizingWhenItFits() {
    let frame = CGRect(x: 100, y: 400, width: 800, height: 600)  // bottom at 1000

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: true
    )

    #expect(result == .move(to: CGPoint(x: 100, y: 256)))
    #expect(result.targetFrame(from: frame) == CGRect(x: 100, y: 256, width: 800, height: 600))
  }

  @Test func shouldMoveWindowThatIsEntirelyUnderTheBarIntoView() {
    let frame = CGRect(x: 100, y: 870, width: 800, height: 30)

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: false
    )

    #expect(result == .move(to: CGPoint(x: 100, y: 826)))
  }

  @Test func shouldReportUnsupportedWhenPositionIsNotSettable() {
    let frame = CGRect(x: 100, y: 400, width: 800, height: 600)

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: false,
      isSizeSettable: true
    )

    #expect(result == .impossible(.positionNotSettable))
  }

  @Test func shouldMoveToTopAndShrinkWhenWindowIsTallerThanUsableArea() {
    let frame = CGRect(x: 0, y: 25, width: 1440, height: 875)  // a zoomed window

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: true
    )

    #expect(
      result == .moveAndResize(
        origin: CGPoint(x: 0, y: 25),
        size: CGSize(width: 1440, height: 831)
      )
    )
  }

  @Test func shouldReportUnsupportedWhenTooTallAndSizeIsNotSettable() {
    let frame = CGRect(x: 0, y: 25, width: 1440, height: 875)

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: true,
      isSizeSettable: false
    )

    #expect(result == .impossible(.sizeNotSettable))
  }

  @Test func shouldReportUnsupportedWhenNoUsableAreaRemains() {
    let empty = CGRect(x: 0, y: 25, width: 1440, height: 0)
    let frame = CGRect(x: 0, y: 100, width: 400, height: 400)

    let result = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: empty,
      isPositionSettable: true,
      isSizeSettable: true
    )

    #expect(result == .impossible(.usableAreaEmpty))
  }

  @Test func shouldMatchFramesWithinTolerance() {
    let frame = CGRect(x: 10, y: 10, width: 100, height: 100)

    #expect(WindowFrameAdjuster.framesMatch(frame, frame.offsetBy(dx: 0.5, dy: -0.9)))
    #expect(!WindowFrameAdjuster.framesMatch(frame, frame.offsetBy(dx: 0, dy: 2)))
  }
}
