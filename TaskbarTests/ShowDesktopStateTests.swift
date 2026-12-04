import Testing
@testable import Taskbar

struct ShowDesktopStateTests {
  @Test func firstClickHidesEveryAppShowingAWindow() {
    var state = ShowDesktopState()

    let step = state.click(visibleApps: [10, 20], frontmostApp: 20)

    #expect(step == .hide([10, 20]))
    #expect(state.hiddenApps == [10, 20])
    #expect(state.frontApp == 20)
  }

  @Test func nextClickBringsBackTheHiddenAppsAndTheOneInFront() {
    var state = ShowDesktopState()
    _ = state.click(visibleApps: [10, 20], frontmostApp: 20)

    let step = state.click(visibleApps: [], frontmostApp: 1)

    #expect(step == .restore(apps: [10, 20], frontApp: 20))
    #expect(state == ShowDesktopState())
  }

  @Test func doesNothingWithNoWindowsAndNothingHidden() {
    var state = ShowDesktopState()

    #expect(state.click(visibleApps: [], frontmostApp: 1) == .nothing)
  }

  @Test func appBroughtBackByHandIsHiddenAgainAndRestoredWithTheOthers() {
    var state = ShowDesktopState()
    _ = state.click(visibleApps: [10, 20], frontmostApp: 20)

    // The user brought app 10 back by hand; it is now in front.
    let secondStep = state.click(visibleApps: [10], frontmostApp: 10)
    let thirdStep = state.click(visibleApps: [], frontmostApp: 1)

    #expect(secondStep == .hide([10]))
    #expect(thirdStep == .restore(apps: [10, 20], frontApp: 10))
  }

  @Test func keepsTheEarlierFrontAppWhenTheActiveAppShowsNoWindow() {
    var state = ShowDesktopState()
    _ = state.click(visibleApps: [10, 20], frontmostApp: 20)

    // A new app 30 opened a window while Finder (pid 1, no windows) was active.
    _ = state.click(visibleApps: [30], frontmostApp: 1)

    #expect(state.frontApp == 20)
    #expect(state.hiddenApps == [10, 20, 30])
  }
}
