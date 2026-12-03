import CoreGraphics
import Testing
@testable import Taskbar

private let ownPID: pid_t = 1
private let barDisplay = DisplayInfo(
  displayID: 1,
  boundsAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
  reservedArea: ReservedArea(
    displayID: 1,
    barFrame: CGRect(x: 0, y: 0, width: 1440, height: 44),
    usableFrame: CGRect(x: 0, y: 44, width: 1440, height: 831),
    usableFrameAX: CGRect(x: 0, y: 25, width: 1440, height: 831)
  )
)
private let displayWithoutBar = DisplayInfo(
  displayID: 2,
  boundsAX: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
  reservedArea: nil
)

private func makeApp(pid: pid_t = 42, bundleID: String = "com.example.app", hidden: Bool = false)
  -> AppContext
{
  AppContext(
    pid: pid,
    bundleIdentifier: bundleID,
    name: "Example",
    isHidden: hidden,
    isRegular: true
  )
}

private func makeWindow() -> WindowAttributes {
  WindowAttributes(
    role: "AXWindow",
    subrole: "AXStandardWindow",
    title: "Document",
    isMinimized: false,
    isFullScreen: false,
    isModal: false,
    frame: CGRect(x: 100, y: 100, width: 800, height: 600),
    isPositionSettable: true,
    isSizeSettable: true
  )
}

private func evaluate(
  _ window: WindowAttributes,
  app: AppContext = makeApp(),
  excluded: Set<String> = [],
  host: DisplayInfo? = barDisplay
) -> EligibilityDecision {
  WindowEligibilityPolicy.evaluate(
    window: window,
    app: app,
    ownPID: ownPID,
    excludedBundleIDs: excluded,
    hostDisplay: host
  )
}

struct WindowEligibilityPolicyTests {
  @Test func shouldManageStandardWindowOnDisplayWithBar() {
    #expect(evaluate(makeWindow()) == .eligible)
  }

  @Test func shouldIgnoreOwnWindows() {
    #expect(evaluate(makeWindow(), app: makeApp(pid: ownPID)) == .ineligible(.ownApp))
  }

  @Test func shouldIgnoreWindowsOfHiddenApps() {
    #expect(evaluate(makeWindow(), app: makeApp(hidden: true)) == .ineligible(.appHidden))
  }

  @Test func shouldIgnoreNonWindowRoles() {
    var window = makeWindow()
    window.role = "AXSheet"

    #expect(evaluate(window) == .ineligible(.notAWindow))
  }

  @Test(arguments: ["AXDialog", "AXFloatingWindow", "AXSystemDialog", "AXUnknown"])
  func shouldIgnoreNonStandardSubroles(subrole: String) {
    var window = makeWindow()
    window.subrole = subrole

    #expect(evaluate(window) == .ineligible(.nonStandardSubrole))
  }

  @Test func shouldIgnoreMinimizedFullScreenAndModalWindows() {
    var minimized = makeWindow()
    minimized.isMinimized = true
    var fullScreen = makeWindow()
    fullScreen.isFullScreen = true
    var modal = makeWindow()
    modal.isModal = true

    #expect(evaluate(minimized) == .ineligible(.minimized))
    #expect(evaluate(fullScreen) == .ineligible(.fullScreen))
    #expect(evaluate(modal) == .ineligible(.modal))
  }

  @Test func shouldIgnoreWindowWithoutReadableFrame() {
    var window = makeWindow()
    window.frame = nil

    #expect(evaluate(window) == .ineligible(.noFrame))
  }

  @Test func shouldIgnoreWindowsOffScreenOrOnDisplaysWithoutBar() {
    #expect(evaluate(makeWindow(), host: nil) == .ineligible(.offScreen))
    #expect(evaluate(makeWindow(), host: displayWithoutBar) == .ineligible(.noBarOnDisplay))
  }

  @Test func shouldReportExcludedAppsStandardWindowsAsExcluded() {
    #expect(evaluate(makeWindow(), excluded: ["com.example.app"]) == .excluded)
  }

  @Test func shouldApplyStructuralChecksBeforeExclusion() {
    var dialog = makeWindow()
    dialog.subrole = "AXDialog"

    #expect(evaluate(dialog, excluded: ["com.example.app"]) == .ineligible(.nonStandardSubrole))
  }
}
