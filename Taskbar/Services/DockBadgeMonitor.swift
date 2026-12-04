import AppKit
import ApplicationServices
import os

/// Reads the badges apps put on their Dock tiles, such as unread counts, so the bar can show
/// them while the Dock is hidden. Needs Accessibility access.
///
/// The Dock posts no accessibility notification when a badge changes (checked on macOS 26), so
/// its tiles are polled: about 25 small AX calls every 2 seconds.
@MainActor
final class DockBadgeMonitor {
  private static let pollInterval: TimeInterval = 2
  private static let axMessagingTimeout: Float = 1
  private static let dockBundleIdentifier = "com.apple.dock"

  /// Badge text by app identity (`TaskbarItem.id`). Called after every successful read, and
  /// with no badges on stop.
  var onChange: (([String: String]) -> Void)?

  /// AX calls can block on a busy Dock, so they never run on the main thread.
  private let queue = DispatchQueue(label: "com.spapafot.Taskbar.dock-badges")
  private var timer: Timer?
  /// A slow read is not queued again behind itself.
  private var isReading = false
  /// Logged once per kind of failure rather than every poll.
  private var lastFailure: AXFailure?

  func start() {
    guard timer == nil else { return }
    read()
    timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.read() }
    }
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    onChange?([:])
  }

  private func read() {
    guard !isReading,
      let dock = NSRunningApplication.runningApplications(
        withBundleIdentifier: Self.dockBundleIdentifier
      ).first
    else { return }
    isReading = true
    let pid = dock.processIdentifier
    let timeout = Self.axMessagingTimeout
    queue.async { [weak self] in
      let element = AXUIElementCreateApplication(pid)
      AXClient.setMessagingTimeout(element, seconds: timeout)
      let result = AXClient.dockApplicationItems(of: element).map { items in
        DockBadges.badgesByAppID(items) { Bundle(url: $0)?.bundleIdentifier }
      }
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.didRead(result) }
      }
    }
  }

  private func didRead(_ result: Result<[String: String], AXFailure>) {
    isReading = false
    switch result {
    case .success(let badges):
      lastFailure = nil
      onChange?(badges)
    case .failure(let failure):
      // The last badges stay up rather than flicker away on one failed read.
      if failure != lastFailure {
        Log.apps.error("Reading Dock badges failed: \(failure.name, privacy: .public)")
      }
      lastFailure = failure
    }
  }
}
