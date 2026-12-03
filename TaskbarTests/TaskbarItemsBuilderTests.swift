import Foundation
import Testing
@testable import Taskbar

private func pin(_ bundleID: String, _ name: String) -> PinnedApplication {
  PinnedApplication(
    bundleIdentifier: bundleID,
    url: URL(fileURLWithPath: "/Applications/\(name).app"),
    name: name
  )
}

private func running(
  _ bundleID: String,
  pid: pid_t,
  launchedAt seconds: TimeInterval,
  isFinishedLaunching: Bool = true
) -> RunningApplicationInfo {
  RunningApplicationInfo(
    pid: pid,
    bundleIdentifier: bundleID,
    url: URL(fileURLWithPath: "/Applications/\(bundleID).app"),
    name: bundleID,
    launchDate: Date(timeIntervalSince1970: seconds),
    isFinishedLaunching: isFinishedLaunching
  )
}

struct TaskbarItemsBuilderTests {
  @Test func shouldListPinnedAppsFirstInUserOrderEvenWhenNotRunning() {
    let pinned = [pin("com.b", "B"), pin("com.a", "A")]

    let items = TaskbarItemsBuilder.build(pinned: pinned, running: [], frontmostPID: nil)

    #expect(items.map(\.id) == ["com.b", "com.a"])
    #expect(items.allSatisfy { $0.isPinned && !$0.isRunning })
  }

  @Test func shouldAppendUnpinnedRunningAppsOldestLaunchFirst() {
    let pinned = [pin("com.pinned", "Pinned")]
    let apps = [
      running("com.newer", pid: 30, launchedAt: 300),
      running("com.older", pid: 20, launchedAt: 100),
    ]

    let items = TaskbarItemsBuilder.build(pinned: pinned, running: apps, frontmostPID: nil)

    #expect(items.map(\.id) == ["com.pinned", "com.older", "com.newer"])
  }

  @Test func shouldShowRunningPinnedAppOnceInItsPinnedSlot() {
    let pinned = [pin("com.a", "A"), pin("com.b", "B")]
    let apps = [running("com.b", pid: 42, launchedAt: 100)]

    let items = TaskbarItemsBuilder.build(pinned: pinned, running: apps, frontmostPID: nil)

    #expect(items.map(\.id) == ["com.a", "com.b"])
    #expect(items[1].isPinned)
    #expect(items[1].pids == [42])
  }

  @Test func shouldGroupInstancesOfOneAppIntoOneButton() {
    let apps = [
      running("com.a", pid: 11, launchedAt: 200),
      running("com.a", pid: 10, launchedAt: 100),
    ]

    let items = TaskbarItemsBuilder.build(pinned: [], running: apps, frontmostPID: nil)

    #expect(items.count == 1)
    #expect(items[0].pids == [10, 11])
  }

  @Test func shouldMarkOnlyTheFrontmostAppActive() {
    let apps = [
      running("com.a", pid: 10, launchedAt: 100),
      running("com.b", pid: 20, launchedAt: 200),
    ]

    let items = TaskbarItemsBuilder.build(pinned: [], running: apps, frontmostPID: 20)

    #expect(items.map(\.isActive) == [false, true])
  }

  @Test func shouldMarkNoAppActiveWhenFrontmostHasNoButton() {
    let apps = [running("com.a", pid: 10, launchedAt: 100)]

    let items = TaskbarItemsBuilder.build(pinned: [], running: apps, frontmostPID: 999)

    #expect(items[0].isActive == false)
  }

  @Test func shouldMarkAppLaunchingUntilItFinishes() {
    let apps = [running("com.a", pid: 10, launchedAt: 100, isFinishedLaunching: false)]

    let items = TaskbarItemsBuilder.build(pinned: [], running: apps, frontmostPID: nil)

    #expect(items[0].isLaunching)
  }

  @Test func shouldPreferTheRunningNameOverTheStoredPinName() {
    let pinned = [pin("com.a", "Old Name")]
    let apps = [running("com.a", pid: 10, launchedAt: 100)]

    let items = TaskbarItemsBuilder.build(pinned: pinned, running: apps, frontmostPID: nil)

    #expect(items[0].name == "com.a")
  }

  @Test func shouldIdentifyAppsWithoutBundleIdentifierByPath() {
    let url = URL(fileURLWithPath: "/Applications/Tool.app")
    let pinned = [PinnedApplication(bundleIdentifier: nil, url: url, name: "Tool")]
    let apps = [
      RunningApplicationInfo(
        pid: 10,
        bundleIdentifier: nil,
        url: url,
        name: "Tool",
        launchDate: nil,
        isFinishedLaunching: true
      ),
    ]

    let items = TaskbarItemsBuilder.build(pinned: pinned, running: apps, frontmostPID: nil)

    #expect(items.count == 1)
    #expect(items[0].pids == [10])
  }
}
