import CoreGraphics
import Foundation
import Testing
@testable import Taskbar

private func diagnostic(
  id: Int,
  pid: pid_t,
  cgWindowID: CGWindowID? = nil,
  title: String = "Window",
  subrole: String? = "AXStandardWindow",
  isMinimized: Bool = false,
  canMinimize: Bool = true,
  status: WindowAdjustmentStatus = .compliant
) -> WindowDiagnostic {
  WindowDiagnostic(
    id: WindowID(rawValue: id),
    pid: pid,
    cgWindowID: cgWindowID,
    appName: "App",
    bundleIdentifier: "com.app",
    title: title,
    role: "AXWindow",
    subrole: subrole,
    frameAX: CGRect(x: 0, y: 40, width: 800, height: 600),
    frameAppKit: nil,
    displayID: 1,
    overlapsReservedStrip: false,
    isFullScreen: false,
    isMinimized: isMinimized,
    canClose: true,
    canMinimize: canMinimize,
    isPositionSettable: true,
    isSizeSettable: true,
    status: status,
    lastError: nil
  )
}

private func window(
  id: Int,
  pid: pid_t = 10,
  cgWindowID: CGWindowID? = nil,
  title: String = "Window",
  isMinimized: Bool = false,
  canMinimize: Bool = true
) -> TaskbarWindow {
  TaskbarWindow(
    id: WindowID(rawValue: id),
    pid: pid,
    cgWindowID: cgWindowID,
    title: title,
    isMinimized: isMinimized,
    canMinimize: canMinimize,
    canClose: true
  )
}

private func item(pids: [pid_t], isActive: Bool = false) -> TaskbarItem {
  TaskbarItem(
    id: "com.app",
    name: "App",
    bundleIdentifier: "com.app",
    url: URL(fileURLWithPath: "/Applications/App.app"),
    isPinned: false,
    pids: pids,
    isActive: isActive,
    isLaunching: false
  )
}

struct TaskbarWindowListGroupingTests {
  @Test func shouldGroupWindowsByProcessInDiscoveryOrder() {
    let diagnostics = [
      diagnostic(id: 3, pid: 10, title: "Third"),
      diagnostic(id: 1, pid: 10, title: "First"),
      diagnostic(id: 2, pid: 20, title: "Other app"),
    ]

    let grouped = TaskbarWindowList.group(diagnostics)

    #expect(grouped[10]?.map(\.title) == ["First", "Third"])
    #expect(grouped[20]?.map(\.title) == ["Other app"])
  }

  @Test func shouldPropagateCGWindowIDToTaskbarWindow() {
    let diagnostics = [diagnostic(id: 1, pid: 10, cgWindowID: 4242, title: "Main")]

    let grouped = TaskbarWindowList.group(diagnostics)

    #expect(grouped[10]?.first?.cgWindowID == 4242)
  }

  @Test func shouldLeaveOutPanelsSheetsAndDialogs() {
    let diagnostics = [
      diagnostic(id: 1, pid: 10, subrole: "AXFloatingWindow"),
      diagnostic(id: 2, pid: 10, subrole: "AXDialog"),
      diagnostic(id: 3, pid: 10, subrole: nil),
    ]

    #expect(TaskbarWindowList.group(diagnostics).isEmpty)
  }

  @Test func shouldKeepMinimizedWindowsWhateverTheirSubrole() {
    let diagnostics = [diagnostic(id: 1, pid: 10, subrole: "AXDialog", isMinimized: true)]

    let grouped = TaskbarWindowList.group(diagnostics)

    #expect(grouped[10]?.first?.isMinimized == true)
  }

  @Test func shouldKeepWindowsOfAHiddenAppThatAXReportsAsDialogs() {
    let diagnostics = [
      diagnostic(id: 1, pid: 10, subrole: "AXDialog", status: .ineligible(.appHidden)),
    ]

    #expect(TaskbarWindowList.group(diagnostics)[10]?.count == 1)
  }

  @Test func shouldLeaveOutAlertsOfAHiddenApp() {
    let diagnostics = [
      diagnostic(
        id: 1,
        pid: 10,
        subrole: "AXDialog",
        canMinimize: false,
        status: .ineligible(.appHidden)
      ),
    ]

    #expect(TaskbarWindowList.group(diagnostics).isEmpty)
  }

  @Test func shouldListWindowsOfEveryInstanceOldestFirst() {
    let windowsByPID: [pid_t: [TaskbarWindow]] = [
      10: [window(id: 1, pid: 10)],
      11: [window(id: 2, pid: 11)],
    ]

    let windows = TaskbarWindowList.windows(for: item(pids: [11, 10]), in: windowsByPID)

    #expect(windows.map(\.id.rawValue) == [2, 1])
  }
}

struct TaskbarClickActionTests {
  @Test func shouldOpenAppThatIsNotRunning() {
    let action = TaskbarWindowList.clickAction(
      for: item(pids: []),
      windows: [],
      isWindowListAvailable: true
    )

    #expect(action == .open)
  }

  @Test func shouldOpenRunningAppWithoutWindowsSoItCanReopenOne() {
    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10]),
      windows: [],
      isWindowListAvailable: true
    )

    #expect(action == .open)
  }

  @Test func shouldFocusTheOnlyWindow() {
    let only = window(id: 1)

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10]),
      windows: [only],
      isWindowListAvailable: true
    )

    #expect(action == .focus(only))
  }

  @Test func shouldMinimizeTheOnlyWindowWhenItsAppIsInFront() {
    let only = window(id: 1)

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10], isActive: true),
      windows: [only],
      isWindowListAvailable: true
    )

    #expect(action == .minimize(only))
  }

  @Test func shouldRestoreTheOnlyWindowWhenItIsMinimizedInTheActiveApp() {
    let minimized = window(id: 1, isMinimized: true)

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10], isActive: true),
      windows: [minimized],
      isWindowListAvailable: true
    )

    #expect(action == .focus(minimized))
  }

  @Test func shouldFocusInsteadOfMinimizingAWindowThatCannotBeMinimized() {
    let fixed = window(id: 1, canMinimize: false)

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10], isActive: true),
      windows: [fixed],
      isWindowListAvailable: true
    )

    #expect(action == .focus(fixed))
  }

  @Test func shouldStillOfferAChoiceForSeveralWindowsOfTheActiveApp() {
    let windows = [window(id: 1), window(id: 2)]

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10], isActive: true),
      windows: windows,
      isWindowListAvailable: true
    )

    #expect(action == .choose(windows))
  }

  @Test func shouldOfferAChoiceForSeveralWindows() {
    let windows = [window(id: 1), window(id: 2)]

    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10]),
      windows: windows,
      isWindowListAvailable: true
    )

    #expect(action == .choose(windows))
  }

  @Test func shouldBehaveLikeTheDockWithoutAWindowList() {
    let action = TaskbarWindowList.clickAction(
      for: item(pids: [10]),
      windows: [window(id: 1), window(id: 2)],
      isWindowListAvailable: false
    )

    #expect(action == .open)
  }
}

struct TaskbarWindowTitleTests {
  @Test func shouldUseTheAppNameForUntitledWindows() {
    #expect(window(id: 1, title: "").displayTitle(appName: "Notes") == "Notes")
  }

  @Test func shouldShortenLongTitlesToTheLimit() {
    let long = String(repeating: "a", count: 100)

    let title = window(id: 1, title: long).displayTitle(appName: "App")

    #expect(title.count == TaskbarWindow.maxTitleLength)
    #expect(title.hasSuffix("…"))
  }

  @Test func shouldKeepTitlesAtTheLimitUnchanged() {
    let exact = String(repeating: "a", count: TaskbarWindow.maxTitleLength)

    #expect(window(id: 1, title: exact).displayTitle(appName: "App") == exact)
  }
}
