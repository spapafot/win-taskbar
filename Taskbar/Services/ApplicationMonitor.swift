import AppKit

/// The single source of app-level events from NSWorkspace, for both the bar and the work-area
/// engine. It runs for the whole session, independent of Accessibility access.
@MainActor
final class ApplicationMonitor {
  nonisolated enum Event: Sendable, Equatable {
    /// An app started launching. Only the bar uses it; AX is not ready this early.
    case willLaunch
    /// An app launched (background agents included), finished launching, quit, or was hidden
    /// or shown.
    case applicationsChanged
    case activated(pid_t)
  }

  var onEvent: ((Event) -> Void)?

  private let workspace: NSWorkspace
  private var tokens: [NSObjectProtocol] = []
  private var runningApplicationsObservation: NSKeyValueObservation?

  init(workspace: NSWorkspace = .shared) {
    self.workspace = workspace
  }

  func start() {
    guard tokens.isEmpty else { return }
    observe(NSWorkspace.willLaunchApplicationNotification) { _ in .willLaunch }
    let listChanges: [Notification.Name] = [
      NSWorkspace.didLaunchApplicationNotification,
      NSWorkspace.didTerminateApplicationNotification,
      NSWorkspace.didHideApplicationNotification,
      NSWorkspace.didUnhideApplicationNotification,
    ]
    for name in listChanges {
      observe(name) { _ in .applicationsChanged }
    }
    observe(NSWorkspace.didActivateApplicationNotification) { notification in
      let key = NSWorkspace.applicationUserInfoKey
      guard let app = notification.userInfo?[key] as? NSRunningApplication else { return nil }
      return .activated(app.processIdentifier)
    }
    // The launch notification is not posted for background agents. Some apps launch as one and
    // turn regular later (Docker Desktop is started by its backend), so without this the engine
    // never learns about them and their windows. The array changes on the main run loop.
    runningApplicationsObservation = workspace.observe(\.runningApplications) {
      [weak self] _, _ in
      MainActor.assumeIsolated { self?.onEvent?(.applicationsChanged) }
    }
  }

  func stop() {
    runningApplicationsObservation?.invalidate()
    runningApplicationsObservation = nil
    let center = workspace.notificationCenter
    for token in tokens {
      center.removeObserver(token)
    }
    tokens.removeAll()
  }

  /// Apps that can own windows, for the engine. Background-only (`.prohibited`) processes are
  /// skipped, and so are XPC services: WebKit and Virtualization helpers report `.accessory` but
  /// own no windows and often do not answer AX, which costs a messaging timeout on every attempt.
  func currentApplications() -> [AppContext] {
    workspace.runningApplications
      .filter { app in
        app.activationPolicy != .prohibited
          && !app.isTerminated
          && app.bundleURL?.pathExtension != "xpc"
      }
      .map { app in
        AppContext(
          pid: app.processIdentifier,
          bundleIdentifier: app.bundleIdentifier,
          name: app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)",
          isHidden: app.isHidden,
          isRegular: app.activationPolicy == .regular
        )
      }
  }

  /// `makeEvent` runs on the posting thread (NSWorkspace posts on main); nil drops the event.
  private func observe(
    _ name: Notification.Name,
    makeEvent: @escaping @Sendable (Notification) -> Event?
  ) {
    let center = workspace.notificationCenter
    let token = center.addObserver(forName: name, object: nil, queue: .main) {
      [weak self] notification in
      guard let event = makeEvent(notification) else { return }
      MainActor.assumeIsolated { self?.onEvent?(event) }
    }
    tokens.append(token)
  }
}
