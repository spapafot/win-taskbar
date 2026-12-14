import AppKit
import Observation
import UniformTypeIdentifiers
import os

/// Runs a window action in the work-area engine; completes on any thread.
typealias WindowActionPerformer = @MainActor (
  WindowAction,
  WindowID,
  @escaping @Sendable (WindowActionResult) -> Void
) -> Void

/// The bar's app buttons: pinned apps merged with running ones, their windows, and the actions
/// on them. Refreshed by AppDelegate on every NSWorkspace app event and engine snapshot.
@MainActor
@Observable
final class TaskbarAppsModel {
  private(set) var items: [TaskbarItem] = []
  /// From the engine. Empty, with `isWindowListAvailable` false, without Accessibility access.
  private(set) var windowsByPID: [pid_t: [TaskbarWindow]] = [:]
  private(set) var isWindowListAvailable = false
  /// Dock badge text by item id, from DockBadgeMonitor. Empty without Accessibility access.
  private(set) var badges: [String: String] = [:]

  /// Set by AppDelegate; it forwards to the engine while one is running.
  @ObservationIgnored var performWindowAction: WindowActionPerformer?
  /// Opens or toggles the window preview strip when clicking an app with several windows.
  @ObservationIgnored var onChooseWindows: ((TaskbarItem, TaskbarIconAnchor?) -> Void)?
  /// Dismisses any open window preview before running a single-window or launch action.
  @ObservationIgnored var onDismissPreview: (() -> Void)?

  @ObservationIgnored private let pinnedStore: PinnedAppsStore
  @ObservationIgnored private let launcher: ApplicationLauncher
  @ObservationIgnored private let settings: TaskbarSettings
  /// Filled during refresh, so view bodies never load icons.
  @ObservationIgnored private var icons: [String: NSImage] = [:]
  @ObservationIgnored private let ownPID = ProcessInfo.processInfo.processIdentifier

  init(pinnedStore: PinnedAppsStore, launcher: ApplicationLauncher, settings: TaskbarSettings) {
    self.pinnedStore = pinnedStore
    self.launcher = launcher
    self.settings = settings
    refresh()
  }

  func refresh() {
    let workspace = NSWorkspace.shared
    let running = workspace.runningApplications.compactMap { app -> RunningApplicationInfo? in
      // Only apps with a Dock presence get a button; helpers and agents are filtered out.
      guard app.activationPolicy == .regular,
        !app.isTerminated,
        app.processIdentifier != ownPID
      else { return nil }
      return RunningApplicationInfo(
        pid: app.processIdentifier,
        bundleIdentifier: app.bundleIdentifier,
        url: app.bundleURL,
        name: app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)",
        launchDate: app.launchDate,
        isFinishedLaunching: app.isFinishedLaunching
      )
    }
    let newItems = TaskbarItemsBuilder.build(
      pinned: pinnedStore.pinned,
      running: running,
      frontmostPID: workspace.frontmostApplication?.processIdentifier
    )
    guard newItems != items else { return }
    items = newItems
    updateIcons()
  }

  /// Takes the window lists from an engine snapshot. Frame changes do not touch the lists, so
  /// the buttons do not re-render while windows move.
  func updateWindows(from snapshot: WorkAreaSnapshot) {
    let available = snapshot.engineState != .stopped
    let grouped = TaskbarWindowList.group(snapshot.windows)
    if available != isWindowListAvailable {
      isWindowListAvailable = available
    }
    if grouped != windowsByPID {
      windowsByPID = grouped
      // Some apps turn regular when their window opens and back when it closes, with no app
      // event (Docker Desktop's dashboard), so re-read which apps get a button.
      refresh()
    }
  }

  func windows(for item: TaskbarItem) -> [TaskbarWindow] {
    TaskbarWindowList.windows(for: item, in: windowsByPID)
  }

  func icon(for item: TaskbarItem) -> NSImage {
    icons[item.id] ?? NSWorkspace.shared.icon(for: .application)
  }

  /// Polled every few seconds, so the buttons re-render only when a badge actually changed.
  func updateBadges(_ newBadges: [String: String]) {
    guard newBadges != badges else { return }
    badges = newBadges
  }

  func badge(for item: TaskbarItem) -> String? {
    badges[item.id]
  }

  // MARK: Actions

  /// Left click: one window comes forward, or is minimized when it already is in front;
  /// several toggle the window preview; none (or no window list) opens the app like the Dock.
  func click(_ item: TaskbarItem, anchor: TaskbarIconAnchor? = nil) {
    let action = TaskbarWindowList.clickAction(
      for: item,
      windows: windows(for: item),
      isWindowListAvailable: isWindowListAvailable
    )
    let summary = action.logSummary
    Log.apps.debug("Click on \(item.name, privacy: .public): \(summary, privacy: .public)")
    switch action {
    case .open:
      onDismissPreview?()
      launcher.open(item)
    case .focus(let window):
      onDismissPreview?()
      focus(window, of: item)
    case .minimize(let window):
      onDismissPreview?()
      minimize(window)
    case .choose:
      onChooseWindows?(item, anchor)
    }
  }

  /// Brings one window forward: the engine restores and raises it, then the app is activated
  /// through Launch Services. If the engine could not, the app still comes forward.
  func focus(_ window: TaskbarWindow, of item: TaskbarItem) {
    // A hidden app's windows stay hidden even when raised.
    if let app = NSRunningApplication(processIdentifier: window.pid), app.isHidden {
      app.unhide()
    }
    perform(.focus, on: window) { [weak self] _ in
      self?.launcher.open(item)
    }
  }

  func minimize(_ window: TaskbarWindow) {
    perform(.minimize, on: window, onResult: Self.beepUnlessDone)
  }

  func restore(_ window: TaskbarWindow) {
    perform(.restore, on: window, onResult: Self.beepUnlessDone)
  }

  func close(_ window: TaskbarWindow) {
    perform(.close, on: window, onResult: Self.beepUnlessDone)
  }

  /// Per-app switch for the work-area engine, kept in the existing exclusion list.
  func keepsWindowsAboveTaskbar(_ item: TaskbarItem) -> Bool {
    guard let bundleID = item.bundleIdentifier else { return true }
    return !settings.excludedBundleIDs.contains(bundleID)
  }

  func setKeepsWindowsAboveTaskbar(_ keeps: Bool, for item: TaskbarItem) {
    guard let bundleID = item.bundleIdentifier else { return }
    if keeps {
      settings.excludedBundleIDs.removeAll { $0 == bundleID }
    } else if !settings.excludedBundleIDs.contains(bundleID) {
      settings.excludedBundleIDs.append(bundleID)
    }
  }

  func togglePin(_ item: TaskbarItem) {
    if item.isPinned {
      pinnedStore.unpin(item.id)
    } else if let url = item.url {
      pinnedStore.pin(
        PinnedApplication(bundleIdentifier: item.bundleIdentifier, url: url, name: item.name)
      )
    }
    refresh()
  }

  /// Live reorder while dragging a pinned app over another pinned app.
  func movePinned(_ id: String, to targetID: String) {
    pinnedStore.move(id, to: targetID)
    refresh()
  }

  /// Brings a running app forward the way its button does.
  func bringForward(pid: pid_t) {
    guard let item = items.first(where: { $0.pids.contains(pid) }) else { return }
    launcher.open(item)
  }

  func hide(_ item: TaskbarItem) {
    launcher.hide(item)
  }

  func quit(_ item: TaskbarItem) {
    launcher.quit(item)
  }

  /// Like the Windows taskbar's Close window: presses each window's close button. Apps that live
  /// on without windows, such as Docker Desktop in the menu bar, keep running, unlike Quit.
  /// Beeps once if any window could not be closed.
  func closeAllWindows(of item: TaskbarItem) {
    let closable = windows(for: item).filter(\.canClose)
    guard !closable.isEmpty else {
      NSSound.beep()
      return
    }
    let tally = CloseTally(remaining: closable.count)
    for window in closable {
      perform(.close, on: window) { result in
        tally.record(isDone: result == .done)
      }
    }
  }

  func showInFinder(_ item: TaskbarItem) {
    launcher.showInFinder(item)
  }

  // MARK: Start menu

  /// Opens an app from the Start menu. A running copy comes forward instead of a second launch.
  func open(_ application: InstalledApplication) {
    launcher.open(item(for: application))
  }

  /// Reads `items`, so views using it update when the pin changes.
  func isPinned(_ application: InstalledApplication) -> Bool {
    items.contains { $0.id == application.id && $0.isPinned }
  }

  func togglePin(_ application: InstalledApplication) {
    togglePin(item(for: application))
  }

  func showInFinder(_ application: InstalledApplication) {
    launcher.showInFinder(item(for: application))
  }

  /// The bar's button for the app when it has one (it knows the running copies), otherwise an
  /// item for the copy on disk.
  private func item(for application: InstalledApplication) -> TaskbarItem {
    items.first { $0.id == application.id }
      ?? TaskbarItem(
        id: application.id,
        name: application.name,
        bundleIdentifier: application.bundleIdentifier,
        url: application.url,
        isPinned: false,
        pids: [],
        isActive: false,
        isLaunching: false
      )
  }

  // MARK: Window actions

  private func perform(
    _ action: WindowAction,
    on window: TaskbarWindow,
    onResult: @escaping @MainActor (WindowActionResult) -> Void
  ) {
    guard let performWindowAction else {
      onResult(.engineStopped)
      return
    }
    performWindowAction(action, window.id) { result in
      DispatchQueue.main.async {
        MainActor.assumeIsolated { onResult(result) }
      }
    }
  }

  private static func beepUnlessDone(_ result: WindowActionResult) {
    if result != .done {
      NSSound.beep()
    }
  }

  // MARK: Icons

  private func updateIcons() {
    let currentIDs = Set(items.map(\.id))
    icons = icons.filter { currentIDs.contains($0.key) }
    for item in items where icons[item.id] == nil {
      icons[item.id] = loadIcon(for: item)
    }
  }

  private func loadIcon(for item: TaskbarItem) -> NSImage? {
    if let pid = item.pids.first, let icon = NSRunningApplication(processIdentifier: pid)?.icon {
      return icon
    }
    return item.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
  }
}

/// Collects the results of closing several windows, so a failure beeps once rather than once per
/// window.
private final class CloseTally {
  private var remaining: Int
  private var hasFailure = false

  init(remaining: Int) {
    self.remaining = remaining
  }

  func record(isDone: Bool) {
    remaining -= 1
    if !isDone {
      hasFailure = true
    }
    if remaining == 0, hasFailure {
      NSSound.beep()
    }
  }
}
