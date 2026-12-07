import AppKit
import Testing
@testable import Taskbar

/// Stands in for NSWorkspace. Launch Services announces a background agent's launch only by
/// changing `runningApplications`; no launch notification is posted.
private final class FakeWorkspace: NSWorkspace {
  private var applications: [NSRunningApplication] = []

  override var runningApplications: [NSRunningApplication] { applications }

  func launchBackgroundAgent() {
    willChangeValue(forKey: "runningApplications")
    applications.append(.current)
    didChangeValue(forKey: "runningApplications")
  }
}

@MainActor
struct ApplicationMonitorTests {
  @Test func reportsAppListChangeWhenAppLaunchesWithoutLaunchNotification() {
    let workspace = FakeWorkspace()
    let monitor = ApplicationMonitor(workspace: workspace)
    var events: [ApplicationMonitor.Event] = []
    monitor.onEvent = { events.append($0) }
    monitor.start()

    workspace.launchBackgroundAgent()

    #expect(events.contains(.applicationsChanged))
    monitor.stop()
  }

  @Test func reportsNothingAfterStop() {
    let workspace = FakeWorkspace()
    let monitor = ApplicationMonitor(workspace: workspace)
    var events: [ApplicationMonitor.Event] = []
    monitor.onEvent = { events.append($0) }
    monitor.start()
    monitor.stop()

    workspace.launchBackgroundAgent()

    #expect(events.isEmpty)
  }

  @Test func listsBackgroundAgentsForTheEngine() {
    let workspace = FakeWorkspace()
    let monitor = ApplicationMonitor(workspace: workspace)

    workspace.launchBackgroundAgent()

    let pids = monitor.currentApplications().map(\.pid)
    #expect(pids == [ProcessInfo.processInfo.processIdentifier])
  }
}
