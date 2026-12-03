import AppKit
import ApplicationServices
import os

/// Opens, hides and quits apps for the bar.
///
/// Activation is cooperative since macOS 14: a background agent's request to bring another app
/// forward can be ignored. Taskbar asks Launch Services first, which also launches the app or
/// reopens one without windows, like the Dock. If the app is not frontmost shortly after, it
/// sets AX `AXFrontmost` (needs Accessibility access). Which path worked is logged.
@MainActor
final class ApplicationLauncher {
  private static let activationCheckDelay: TimeInterval = 0.3
  private static let axMessagingTimeout: Float = 1

  /// AX calls can block on a busy app, so they never run on the main thread.
  private let axQueue = DispatchQueue(label: "com.spapafot.Taskbar.activation")

  func open(_ item: TaskbarItem) {
    guard let url = launchURL(for: item) else {
      // A running process without a bundle: Launch Services cannot address it.
      if let pid = item.pids.first {
        activateWithAX(pid: pid, name: item.name)
      }
      return
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    let name = item.name
    NSWorkspace.shared.openApplication(at: url, configuration: configuration) {
      [weak self] application, error in
      let pid = application?.processIdentifier
      let failure = error?.localizedDescription
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.didOpen(name: name, pid: pid, failure: failure) }
      }
    }
  }

  func hide(_ item: TaskbarItem) {
    for application in runningApplications(of: item) where !application.hide() {
      Log.apps.notice("\(item.name, privacy: .public) refused to hide")
    }
  }

  func quit(_ item: TaskbarItem) {
    for application in runningApplications(of: item) where !application.terminate() {
      Log.apps.notice("\(item.name, privacy: .public) refused to quit")
    }
  }

  func showInFinder(_ item: TaskbarItem) {
    guard let url = launchURL(for: item) else { return }
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }

  // MARK: Activation

  private func didOpen(name: String, pid: pid_t?, failure: String?) {
    guard let pid else {
      let reason = failure ?? "unknown error"
      Log.apps.error("Opening \(name, privacy: .public) failed: \(reason, privacy: .public)")
      NSSound.beep()
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.activationCheckDelay) {
      [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        if Self.isFrontmost(pid) {
          Log.apps.info("Activated \(name, privacy: .public) via Launch Services")
        } else {
          Log.apps.notice("\(name, privacy: .public) not frontmost via Launch Services; trying AX")
          self.activateWithAX(pid: pid, name: name)
        }
      }
    }
  }

  private func activateWithAX(pid: pid_t, name: String) {
    guard AXIsProcessTrusted() else {
      Log.apps.error("Cannot bring \(name, privacy: .public) forward without Accessibility access")
      return
    }
    let timeout = Self.axMessagingTimeout
    let checkDelay = Self.activationCheckDelay
    axQueue.async {
      let element = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(element, timeout)
      let error = AXUIElementSetAttributeValue(
        element,
        kAXFrontmostAttribute as CFString,
        kCFBooleanTrue
      )
      let failure = error == .success ? nil : AXFailure(error).name
      DispatchQueue.main.asyncAfter(deadline: .now() + checkDelay) {
        MainActor.assumeIsolated {
          if let failure {
            let message = "AX activation of \(name) failed: \(failure)"
            Log.apps.error("\(message, privacy: .public)")
          } else if Self.isFrontmost(pid) {
            Log.apps.info("Activated \(name, privacy: .public) via AX")
          } else {
            Log.apps.error("Could not bring \(name, privacy: .public) forward")
          }
        }
      }
    }
  }

  private static func isFrontmost(_ pid: pid_t) -> Bool {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
  }

  // MARK: Helpers

  /// The running copy first (there may be several on disk), then the pinned location if it
  /// still exists, then wherever Launch Services finds the bundle identifier.
  private func launchURL(for item: TaskbarItem) -> URL? {
    if let running = runningApplications(of: item).first?.bundleURL {
      return running
    }
    if let url = item.url, FileManager.default.fileExists(atPath: url.path) {
      return url
    }
    return item.bundleIdentifier.flatMap {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
    }
  }

  private func runningApplications(of item: TaskbarItem) -> [NSRunningApplication] {
    item.pids.compactMap { NSRunningApplication(processIdentifier: $0) }
  }
}
