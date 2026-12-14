import AppKit
import Observation
import SwiftUI
import os

/// Wires the bar, the screen and app monitors, the permission flow and the work-area engine.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  /// Upper bound on blocking quit while adjusted windows are restored.
  private static let shutdownWait: TimeInterval = 1.5
  /// The window server reports the new Space's windows only after the switch animation.
  private static let spaceSwitchSettleDelay: TimeInterval = 0.6

  private let settings = TaskbarSettings()
  private let appState = AppState()
  private let permissionManager = AccessibilityPermissionManager()
  private let screenManager = ScreenManager()
  private let applicationMonitor = ApplicationMonitor()
  private let windowPresenter = AuxiliaryWindowPresenter()
  private let systemDock = SystemDockController()
  private let dockBadges = DockBadgeMonitor()
  private let trash = TrashModel()
  private let thumbnailService = WindowThumbnailService()
  /// The Dock state last applied this session; nil until launch finished.
  private var appliedHidesSystemDock: Bool?
  private var taskbarController: TaskbarWindowController?
  private var taskbarApps: TaskbarAppsModel?
  private var windowPreview: WindowPreviewController?
  private var startMenu: StartMenuController?
  private var showDesktop: ShowDesktopController?
  private let calendar = FlyoutController(
    preferredSize: CalendarFlyoutView.preferredSize,
    edge: .trailing
  ) {
    FlyoutController.contentView(CalendarFlyoutView())
  }
  private var axThread: AXThread?
  private var workAreaManager: WorkAreaManager?

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard !RuntimeEnvironment.isRunningTests else {
      Log.app.notice("Hosting unit tests; taskbar not started")
      return
    }

    // The bar shows the arrow cursor although Taskbar is never the active app.
    BackgroundCursor.enable()
    let actions = makeActions()
    let apps = TaskbarAppsModel(
      pinnedStore: PinnedAppsStore(),
      launcher: ApplicationLauncher(),
      settings: settings
    )
    apps.performWindowAction = { [weak self] action, windowID, completion in
      guard let manager = self?.workAreaManager else {
        completion(.engineStopped)
        return
      }
      manager.perform(action, on: windowID, completion: completion)
    }
    taskbarApps = apps
    dockBadges.onChange = { [weak apps] badges in apps?.updateBadges(badges) }
    startMenu = StartMenuController(apps: apps, actions: actions)
    showDesktop = ShowDesktopController { [weak apps] pid in apps?.bringForward(pid: pid) }
    let preview = WindowPreviewController(
      apps: apps,
      settings: settings,
      appState: appState,
      thumbnailService: thumbnailService,
      canShowHoverPreview: { [weak self] in
        guard let self else { return false }
        return !(self.startMenu?.isShown ?? false) && !self.calendar.isShown
      }
    )
    apps.onChooseWindows = { [weak preview] item, anchor in
      preview?.toggle(for: item, anchor: anchor)
    }
    apps.onDismissPreview = { [weak preview] in
      preview?.dismiss()
    }
    windowPreview = preview
    taskbarController = TaskbarWindowController { [appState, settings, trash] in
      TaskbarView(
        appState: appState,
        settings: settings,
        apps: apps,
        trash: trash,
        previewController: preview,
        actions: actions
      )
    }
    trash.start()
    layoutBars()

    screenManager.onEvent = { [weak self] event in self?.handleScreenEvent(event) }
    screenManager.start()
    applicationMonitor.onEvent = { [weak self] event in self?.handleApplicationEvent(event) }
    applicationMonitor.start()

    permissionManager.onChange = { [weak self] isTrusted in
      self?.handleAccessibilityChange(isTrusted: isTrusted)
    }
    permissionManager.start()
    updateSystemDock()
    observeSettings()
    handleAccessibilityChange(isTrusted: permissionManager.isTrusted)
  }

  func applicationWillTerminate(_ notification: Notification) {
    windowPreview?.dismiss()
    // The user gets their own Dock back while Taskbar is not running.
    if appliedHidesSystemDock == true {
      systemDock.apply(hidesDock: false)
    }
    stopWorkArea(restoreAdjustedWindows: true, waitUpTo: Self.shutdownWait)
    applicationMonitor.stop()
    screenManager.stop()
    taskbarController?.removeAll()
  }

  // MARK: Work area

  private func handleAccessibilityChange(isTrusted: Bool) {
    appState.isAccessibilityTrusted = isTrusted
    if isTrusted {
      windowPresenter.close(.accessibilityOnboarding)
      startWorkArea()
      dockBadges.start()
    } else {
      // Without access nothing can be restored either.
      stopWorkArea(restoreAdjustedWindows: false, waitUpTo: 0)
      dockBadges.stop()
      showAccessibilityOnboarding()
    }
  }

  private func startWorkArea() {
    guard workAreaManager == nil else { return }
    let thread = axThread ?? makeAXThread()
    let manager = WorkAreaManager(thread: thread) { [weak self] snapshot in
      // Main queue keeps snapshots in order.
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.apply(snapshot) }
      }
    }
    workAreaManager = manager
    manager.start(
      configuration: makeConfiguration(),
      applications: applicationMonitor.currentApplications()
    )
  }

  private func makeAXThread() -> AXThread {
    let thread = AXThread()
    thread.startAndWait()
    axThread = thread
    return thread
  }

  /// Stops observers and timers. With `waitUpTo > 0` it blocks until the engine finished
  /// restoring windows it still owns, or the timeout passed.
  private func stopWorkArea(restoreAdjustedWindows: Bool, waitUpTo timeout: TimeInterval) {
    guard let manager = workAreaManager else { return }
    workAreaManager = nil

    let finished = DispatchSemaphore(value: 0)
    manager.stop(restoreAdjustedWindows: restoreAdjustedWindows) { finished.signal() }
    if timeout > 0, finished.wait(timeout: .now() + timeout) == .timedOut {
      Log.app.error("Work-area engine did not stop within \(timeout) s")
    }
    apply(.empty)
  }

  private func apply(_ snapshot: WorkAreaSnapshot) {
    guard appState.snapshot != snapshot else { return }
    appState.snapshot = snapshot
    taskbarApps?.updateWindows(from: snapshot)
    thumbnailService.pruneCache(keeping: Set(snapshot.windows.map(\.id)))
    windowPreview?.handleWindowsUpdated()
    updateFullScreenDisplays()
  }

  /// Hides the bar on displays where a full-screen window is visible.
  private func updateFullScreenDisplays() {
    let fullScreenWindows = appState.snapshot.windows.compactMap { window -> FullScreenWindow? in
      guard window.isFullScreen, let frame = window.frameAX, let displayID = window.displayID
      else { return nil }
      return FullScreenWindow(pid: window.pid, frameAX: frame, displayID: displayID)
    }
    // Skips the window-server query in the common case of no full-screen windows.
    let displayIDs = fullScreenWindows.isEmpty
      ? []
      : FullScreenDetector.displaysShowingFullScreen(
        fullScreenWindows: fullScreenWindows,
        onScreenWindows: FullScreenDetector.onScreenWindows()
      )
    if taskbarController?.setFullScreenDisplays(displayIDs) == true {
      windowPreview?.dismiss()
    }
  }

  private func makeConfiguration() -> WorkAreaConfiguration {
    let screens = NSScreen.screens
    let primaryHeight = screens.first?.frame.height ?? 0
    let reservedAreas = taskbarController?.reservedAreas ?? [:]
    let displays = screens.compactMap { screen -> DisplayInfo? in
      guard let displayID = ScreenManager.displayID(of: screen) else { return nil }
      return DisplayInfo(
        displayID: displayID,
        boundsAX: AXCoordinateConverter.axRect(
          fromAppKit: screen.frame,
          primaryScreenHeight: primaryHeight
        ),
        reservedArea: reservedAreas[displayID]
      )
    }

    let mode: WorkAreaConfiguration.Mode
    if !settings.keepWindowsAboveTaskbar {
      mode = .disabled
    } else if settings.isPaused {
      mode = .paused
    } else {
      mode = .active
    }

    return WorkAreaConfiguration(
      mode: mode,
      displays: displays,
      primaryScreenHeight: primaryHeight,
      excludedBundleIDs: Set(settings.excludedBundleIDs),
      ownPID: ProcessInfo.processInfo.processIdentifier
    )
  }

  // MARK: Bar layout and events

  private func handleApplicationEvent(_ event: ApplicationMonitor.Event) {
    switch event {
    case .willLaunch:
      break
    case .applicationsChanged:
      workAreaManager?.syncApplications(applicationMonitor.currentApplications())
    case .activated(let pid):
      // An app can change its activation policy after launch without any event, so the list
      // the engine has may lack it. Both calls run in order on the AX thread.
      workAreaManager?.syncApplications(applicationMonitor.currentApplications())
      workAreaManager?.applicationActivated(pid: pid)
    }
    taskbarApps?.refresh()
  }

  private func layoutBars() {
    taskbarController?.layout(barHeight: settings.barHeight)
    appState.isCoordinateConversionVerified = ScreenManager.verifyCoordinateConversion()
  }

  private func handleScreenEvent(_ event: ScreenManager.Event) {
    windowPreview?.dismiss()
    switch event {
    case .screenParametersChanged, .didWake:
      layoutBars()
      workAreaManager?.update(configuration: makeConfiguration())
    case .activeSpaceChanged:
      workAreaManager?.requestFullPass()
      // The snapshot may not change (AX can list full-screen windows on any Space), so check
      // what is on screen again once the switch has settled.
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.spaceSwitchSettleDelay) {
        [weak self] in
        MainActor.assumeIsolated { self?.updateFullScreenDisplays() }
      }
    }
  }

  /// Re-arms itself after each change. `onChange` fires before the new value is stored, so the
  /// handler runs on the next main-queue turn.
  private func observeSettings() {
    withObservationTracking {
      _ = settings.keepWindowsAboveTaskbar
      _ = settings.isPaused
      _ = settings.excludedBundleIDs
      _ = settings.barHeight
      _ = settings.hidesSystemDock
      _ = settings.showWindowPreviews
      _ = settings.peekWindowOnPreviewHover
      _ = settings.dismissedThumbnailPrompt
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.settingsDidChange()
          self?.observeSettings()
        }
      }
    }
  }

  private func settingsDidChange() {
    layoutBars()
    workAreaManager?.update(configuration: makeConfiguration())
    updateSystemDock()
    if !settings.showWindowPreviews {
      windowPreview?.dismiss()
    } else {
      windowPreview?.refreshLayoutForSettingsChange()
    }
  }

  /// Acts only when the setting changes, so a Dock the user brought back with Cmd-Option-D is
  /// not hidden again by an unrelated settings change.
  private func updateSystemDock() {
    guard settings.hidesSystemDock != appliedHidesSystemDock else { return }
    appliedHidesSystemDock = settings.hidesSystemDock
    systemDock.apply(hidesDock: settings.hidesSystemDock)
  }

  // MARK: Windows and actions

  private func showAccessibilityOnboarding() {
    let actions = makeActions()
    windowPresenter.show(
      .accessibilityOnboarding,
      title: "Taskbar Needs Accessibility Access",
      size: CGSize(width: 540, height: 400)
    ) {
      PermissionOnboardingView(permissionManager: permissionManager, actions: actions)
    }
  }

  private func makeActions() -> TaskbarActions {
    TaskbarActions(
      toggleStartMenu: { [weak self] in
        self?.windowPreview?.dismiss()
        self?.startMenu?.toggle()
      },
      showDesktop: { [weak self] in
        self?.windowPreview?.dismiss()
        self?.showDesktop?.toggle()
      },
      toggleCalendar: { [weak self] in
        self?.windowPreview?.dismiss()
        self?.calendar.toggle()
      },
      openDiagnostics: { [weak self] in self?.showDiagnostics() },
      openSettings: { [weak self] in self?.showSettings() },
      togglePause: { [weak self] in self?.settings.isPaused.toggle() },
      quit: { NSApp.terminate(nil) },
      retry: { [weak self] windowID in self?.workAreaManager?.retry(windowID: windowID) },
      excludeApp: { [weak self] bundleID in
        guard let self, !self.settings.excludedBundleIDs.contains(bundleID) else { return }
        self.settings.excludedBundleIDs.append(bundleID)
      },
      requestAccessibility: { [weak self] in self?.permissionManager.requestAccess() },
      openAccessibilitySettings: { [weak self] in self?.permissionManager.openSystemSettings() }
    )
  }

  private func showDiagnostics() {
    let actions = makeActions()
    windowPresenter.show(
      .diagnostics,
      title: "Taskbar Diagnostics",
      size: CGSize(width: 1180, height: 560)
    ) {
      DiagnosticsView(appState: appState, settings: settings, actions: actions)
    }
  }

  private func showSettings() {
    windowPresenter.show(
      .settings,
      title: "Taskbar Settings",
      size: CGSize(width: 480, height: 640)
    ) {
      SettingsView(settings: settings)
    }
  }
}
