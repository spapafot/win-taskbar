import CoreGraphics
import Testing
@testable import Taskbar

/// Full-screen frame on a notched 1710x1107 display: below the 34 pt camera housing band.
private let fullScreenFrame = CGRect(x: 0, y: 34, width: 1710, height: 1073)
private let builtInDisplay: CGDirectDisplayID = 1
private let externalDisplay: CGDirectDisplayID = 2
private let builtInFullScreenWindow = FullScreenWindow(
  pid: 10,
  frameAX: fullScreenFrame,
  displayID: builtInDisplay
)

struct FullScreenDetectorTests {
  @Test func shouldReportDisplayWhenFullScreenWindowIsOnScreen() {
    let fullScreen = [builtInFullScreenWindow]
    let onScreen = [OnScreenWindow(pid: 10, bounds: fullScreenFrame)]

    let result = FullScreenDetector.displaysShowingFullScreen(
      fullScreenWindows: fullScreen,
      onScreenWindows: onScreen
    )

    #expect(result == [builtInDisplay])
  }

  @Test func shouldIgnoreFullScreenWindowOnAnotherSpace() {
    let fullScreen = [builtInFullScreenWindow]
    let normalWindow = CGRect(x: 100, y: 100, width: 800, height: 600)
    let onScreen = [OnScreenWindow(pid: 20, bounds: normalWindow)]

    let result = FullScreenDetector.displaysShowingFullScreen(
      fullScreenWindows: fullScreen,
      onScreenWindows: onScreen
    )

    #expect(result.isEmpty)
  }

  @Test func shouldIgnoreSameSizedWindowOfAnotherApp() {
    let fullScreen = [builtInFullScreenWindow]
    let onScreen = [OnScreenWindow(pid: 20, bounds: fullScreenFrame)]

    let result = FullScreenDetector.displaysShowingFullScreen(
      fullScreenWindows: fullScreen,
      onScreenWindows: onScreen
    )

    #expect(result.isEmpty)
  }

  @Test func shouldTolerateSubPointBoundsDifferences() {
    let fullScreen = [builtInFullScreenWindow]
    let onScreen = [OnScreenWindow(pid: 10, bounds: fullScreenFrame.offsetBy(dx: 0.5, dy: -0.5))]

    let result = FullScreenDetector.displaysShowingFullScreen(
      fullScreenWindows: fullScreen,
      onScreenWindows: onScreen
    )

    #expect(result == [builtInDisplay])
  }

  @Test func shouldReportOnlyDisplaysWhoseFullScreenWindowIsVisible() {
    let externalFrame = CGRect(x: -2560, y: -188, width: 2560, height: 1440)
    let fullScreen = [
      builtInFullScreenWindow,
      FullScreenWindow(pid: 30, frameAX: externalFrame, displayID: externalDisplay),
    ]
    let onScreen = [OnScreenWindow(pid: 30, bounds: externalFrame)]

    let result = FullScreenDetector.displaysShowingFullScreen(
      fullScreenWindows: fullScreen,
      onScreenWindows: onScreen
    )

    #expect(result == [externalDisplay])
  }
}
