import ApplicationServices
import CoreGraphics
import Foundation
import os

/// The work-area engine. Keeps eligible standard windows out of the bar's reserved strip by
/// moving them (and shrinking them only when they are too tall), verifies every write, and
/// reports every window it cannot manage.
///
/// Threading: the public methods may be called from any thread and hop onto `thread` (the AX
/// thread). Everything else runs only on that thread and asserts it, so state is never accessed
/// concurrently. That confinement is why the class is `@unchecked Sendable`.
nonisolated final class WorkAreaManager: @unchecked Sendable {
  typealias SnapshotHandler = @Sendable (WorkAreaSnapshot) -> Void

  private enum Timing {
    /// Safety sweep for apps whose AX notifications are unreliable.
    static let sweepInterval: TimeInterval = 2
    static let publishInterval: TimeInterval = 0.25
    /// Upper bound on how long one AX call to a hung app can block the AX thread.
    static let messagingTimeout: Float = 1
    static let unresponsiveBackoff: TimeInterval = 30
    static let maxUnresponsiveBackoff: TimeInterval = 600
    /// Caps the exponent; 30 s * 2^5 already exceeds `maxUnresponsiveBackoff`.
    static let maxBackoffLevel = 5
    static let timeoutsBeforeBackoff = 2
    /// AX is often not ready right after launch.
    static let observerRetryDelays: [TimeInterval] = [0.5, 1, 2]
    static let restoreBudget: TimeInterval = 1
    /// One write, plus one retry if the read-back still overlaps.
    static let writeAttempts = 2
  }

  private static let applicationNotifications = [
    kAXWindowCreatedNotification,
    kAXFocusedWindowChangedNotification,
  ]
  private static let windowNotifications = [
    kAXWindowMovedNotification,
    kAXWindowResizedNotification,
    kAXWindowMiniaturizedNotification,
    kAXWindowDeminiaturizedNotification,
    kAXUIElementDestroyedNotification,
  ]
  private static let frameNotifications: Set<String> = [
    kAXWindowMovedNotification,
    kAXWindowResizedNotification,
  ]

  private let thread: AXThread
  private let onSnapshot: SnapshotHandler

  // MARK: State (AX thread only)

  private var configuration: WorkAreaConfiguration?
  private var registry = WindowRegistry()
  private var scheduler = ReconcileScheduler()
  private var debounceTimer: Timer?
  private var sweepTimer: Timer?
  private var publishTimer: Timer?

  init(thread: AXThread, onSnapshot: @escaping SnapshotHandler) {
    self.thread = thread
    self.onSnapshot = onSnapshot
  }

  // MARK: Public API (any thread)

  func start(configuration: WorkAreaConfiguration, applications: [AppContext]) {
    thread.perform { [self] in
      handleStart(configuration: configuration, applications: applications)
    }
  }

  func update(configuration: WorkAreaConfiguration) {
    thread.perform { [self] in handleConfiguration(configuration) }
  }

  func syncApplications(_ applications: [AppContext]) {
    thread.perform { [self] in handleSync(applications) }
  }

  func applicationActivated(pid: pid_t) {
    thread.perform { [self] in
      guard configuration != nil, let app = registry.app(pid) else { return }
      // The user is working with the app, so give a backed-off app another chance right away.
      app.unresponsiveUntil = nil
      scheduler.markDirty(.app(pid), isMouseDown: false, now: now)
      scheduleDebounce()
    }
  }

  /// For events that can reveal other windows, such as a Space change.
  func requestFullPass() {
    thread.perform { [self] in
      guard configuration != nil else { return }
      scheduler.markFullPass(now: now)
      scheduleDebounce()
    }
  }

  /// Clears overrides and remembered failures for one window, or for all windows when nil.
  func retry(windowID: WindowID?) {
    thread.perform { [self] in handleRetry(windowID) }
  }

  /// Runs a window action from the bar. `completion` is called on the AX thread.
  func perform(
    _ action: WindowAction,
    on windowID: WindowID,
    completion: @escaping @Sendable (WindowActionResult) -> Void
  ) {
    thread.perform { [self] in completion(handlePerform(action, on: windowID)) }
  }

  func stop(restoreAdjustedWindows: Bool, completion: @escaping @Sendable () -> Void) {
    thread.perform { [self] in
      handleStop(restoreAdjustedWindows: restoreAdjustedWindows)
      completion()
    }
  }

  // MARK: Lifecycle

  private func handleStart(configuration: WorkAreaConfiguration, applications: [AppContext]) {
    assertOnAXThread()
    guard self.configuration == nil else {
      handleConfiguration(configuration)
      handleSync(applications)
      return
    }
    self.configuration = configuration
    let mode = String(describing: configuration.mode)
    Log.workArea.info("Engine started, mode \(mode, privacy: .public)")

    handleSync(applications)
    sweepTimer = Timer.scheduledTimer(withTimeInterval: Timing.sweepInterval, repeats: true) {
      [weak self] _ in
      self?.handleSweep()
    }
    scheduler.markFullPass(now: now)
    scheduleDebounce()
    schedulePublish()
  }

  private func handleConfiguration(_ newConfiguration: WorkAreaConfiguration) {
    assertOnAXThread()
    guard let oldConfiguration = configuration else { return }
    configuration = newConfiguration

    if oldConfiguration.mode != .disabled, newConfiguration.mode == .disabled {
      restoreAdjustedWindows()
    }
    if oldConfiguration.mode != .active, newConfiguration.mode == .active {
      for window in registry.allWindows {
        window.failedAtFrame = nil
      }
    }
    scheduler.markFullPass(now: now)
    scheduleDebounce()
    schedulePublish()
  }

  private func handleStop(restoreAdjustedWindows shouldRestore: Bool) {
    assertOnAXThread()
    if shouldRestore, configuration?.mode != .disabled {
      restoreAdjustedWindows()
    }
    debounceTimer?.invalidate()
    sweepTimer?.invalidate()
    publishTimer?.invalidate()
    debounceTimer = nil
    sweepTimer = nil
    publishTimer = nil

    for app in registry.apps.values {
      app.observer?.invalidate()
      app.observer = nil
    }
    registry.removeAll()
    scheduler = ReconcileScheduler()
    configuration = nil
    Log.workArea.info("Engine stopped")
    onSnapshot(.empty)
  }

  private func handleRetry(_ windowID: WindowID?) {
    assertOnAXThread()
    guard configuration != nil else { return }
    if let windowID {
      scheduler.clearOverride(windowID)
      registry.window(windowID)?.failedAtFrame = nil
      scheduler.markDirty(.window(windowID), isMouseDown: false, now: now)
    } else {
      scheduler.clearAllOverrides()
      for window in registry.allWindows {
        window.failedAtFrame = nil
      }
      for app in registry.apps.values {
        app.unresponsiveUntil = nil
        recordResponse(from: app)
      }
      scheduler.markFullPass(now: now)
    }
    scheduleDebounce()
  }

  // MARK: Window actions

  private func handlePerform(_ action: WindowAction, on windowID: WindowID) -> WindowActionResult {
    assertOnAXThread()
    guard configuration != nil else { return .engineStopped }
    guard let window = registry.window(windowID), let app = registry.app(window.pid) else {
      return .windowGone
    }

    let failure: AXFailure?
    switch action {
    case .focus:
      failure = focus(window, in: app)
    case .minimize:
      failure = AXClient.setMinimized(window.element, true)
    case .restore:
      failure = AXClient.setMinimized(window.element, false)
    case .close:
      failure = AXClient.pressCloseButton(window.element)
    }
    // Re-read the app soon so the bar shows the new state (minimized, closed).
    scheduler.markDirty(.app(window.pid), isMouseDown: false, now: now)
    scheduleDebounce()

    guard let failure else { return .done }
    if failure.isInvalidElement {
      removeWindow(window, from: app)
      return .windowGone
    }
    let message = "\(action) on window \(windowID) of \(app.context.name) failed: \(failure.name)"
    Log.ax.notice("\(message, privacy: .public)")
    switch failure.axError {
    case .attributeUnsupported, .actionUnsupported, .noValue:
      return .unsupported
    default:
      return .failed(failure)
    }
  }

  /// Restores a minimized window and puts it above the app's other windows. It does not
  /// activate the app: from a background agent AXFrontmost reports success but is ignored, so
  /// the bar activates the app through Launch Services afterwards.
  private func focus(_ window: ManagedWindow, in app: ManagedApp) -> AXFailure? {
    if case .success(let attributes) = AXClient.readWindowAttributes(window.element),
      attributes.isMinimized,
      let failure = AXClient.setMinimized(window.element, false)
    {
      return failure
    }
    // Some apps do not support AXRaise or AXMain. Activating the app still brings it forward,
    // just not necessarily with this window on top, so these two are best effort.
    let bestEffort = [
      ("AXRaise", AXClient.raise(window.element)),
      ("AXMain", AXClient.makeMain(window.element)),
    ]
    for case let (name, failure?) in bestEffort {
      let message = "\(name) on window \(window.id) of \(app.context.name) failed: \(failure.name)"
      Log.ax.debug("\(message, privacy: .public)")
    }
    return nil
  }

  // MARK: Applications

  private func handleSync(_ applications: [AppContext]) {
    assertOnAXThread()
    guard let configuration else { return }
    let incoming = applications.filter { $0.pid != configuration.ownPID }
    let incomingPIDs = Set(incoming.map(\.pid))

    for pid in Array(registry.apps.keys) where !incomingPIDs.contains(pid) {
      detachApp(pid)
    }
    for context in incoming {
      if let app = registry.app(context.pid) {
        let hiddenChanged = app.context.isHidden != context.isHidden
        app.context = context
        if hiddenChanged {
          scheduler.markDirty(.app(context.pid), isMouseDown: false, now: now)
        }
      } else {
        attachApp(context)
      }
    }
    scheduleDebounce()
    schedulePublish()
  }

  private func attachApp(_ context: AppContext) {
    let element = AXUIElementCreateApplication(context.pid)
    AXClient.setMessagingTimeout(element, seconds: Timing.messagingTimeout)
    let app = ManagedApp(context: context, element: element)
    registry.insert(app)
    attachObserver(to: app)
    scheduler.markDirty(.app(context.pid), isMouseDown: false, now: now)
  }

  private func detachApp(_ pid: pid_t) {
    guard let app = registry.removeApp(pid) else { return }
    for window in app.windows.values {
      scheduler.forget(window.id)
    }
    // The process is gone; invalidating the observer drops all its registrations.
    app.observer?.invalidate()
    app.observer = nil
  }

  private func attachObserver(to app: ManagedApp) {
    assertOnAXThread()
    guard app.observer == nil else { return }
    let pid = app.context.pid
    let result = AccessibilityObserver.make(pid: pid, runLoop: thread.runLoop) {
      [weak self] element, notification in
      self?.handleNotification(pid: pid, element: element, notification: notification)
    }

    let failure: AXFailure
    switch result {
    case .failure(let error):
      failure = error
    case .success(let observer):
      let errors = Self.applicationNotifications.compactMap { observer.add($0, to: app.element) }
      guard let firstError = errors.first else {
        app.observer = observer
        for window in app.windows.values {
          observeWindow(window, with: observer)
        }
        return
      }
      observer.invalidate()
      failure = firstError
    }
    scheduleObserverRetry(for: app, after: failure)
  }

  private func scheduleObserverRetry(for app: ManagedApp, after failure: AXFailure) {
    let pid = app.context.pid
    guard app.observerAttempts < Timing.observerRetryDelays.count else {
      let message = "No AX notifications for \(app.context.name) (\(failure.name)); "
        + "relying on the periodic sweep"
      Log.ax.notice("\(message, privacy: .public)")
      return
    }
    let delay = Timing.observerRetryDelays[app.observerAttempts]
    app.observerAttempts += 1
    Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      guard let self, let app = self.registry.app(pid) else { return }
      self.attachObserver(to: app)
    }
  }

  private func observeWindow(_ window: ManagedWindow, with observer: AccessibilityObserver) {
    guard !window.isObserved else { return }
    window.isObserved = true
    let failures = Self.windowNotifications.compactMap { observer.add($0, to: window.element) }
    if let failure = failures.first {
      // The sweep still covers this window; only latency suffers.
      let message = "Window \(window.id): \(failures.count) notification(s) unavailable "
        + "(\(failure.name))"
      Log.ax.debug("\(message, privacy: .public)")
    }
  }

  private func removeWindow(_ window: ManagedWindow, from app: ManagedApp) {
    if window.isObserved, let observer = app.observer {
      for notification in Self.windowNotifications {
        observer.remove(notification, from: window.element)
      }
    }
    registry.removeWindow(window)
    scheduler.forget(window.id)
  }

  // MARK: Events

  private func handleNotification(pid: pid_t, element: AXUIElement, notification: String) {
    assertOnAXThread()
    guard configuration != nil, let app = registry.app(pid) else { return }
    let currentTime = now
    let isMouseDown = isMouseButtonDown
    let window = app.windows[AXElementKey(element: element)]

    switch notification {
    case kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification:
      scheduler.markDirty(.app(pid), isMouseDown: false, now: currentTime)
    case kAXUIElementDestroyedNotification:
      guard let window else { return }
      removeWindow(window, from: app)
      schedulePublish()
      return
    default:
      guard let window else {
        scheduler.markDirty(.app(pid), isMouseDown: false, now: currentTime)
        break
      }
      // A drag can never be our own write, so skip the read while the button is down.
      if !isMouseDown, Self.frameNotifications.contains(notification),
        case .success(let frame) = AXClient.readFrame(element),
        scheduler.isSelfGenerated(window.id, frame: frame, now: currentTime)
      {
        return
      }
      scheduler.markDirty(.window(window.id), isMouseDown: isMouseDown, now: currentTime)
    }
    scheduleDebounce()
  }

  private func handleSweep() {
    assertOnAXThread()
    guard configuration != nil else { return }
    scheduler.markFullPass(now: now)
    scheduleDebounce()
  }

  private func scheduleDebounce() {
    guard let delay = scheduler.delayUntilDue(now: now, isMouseDown: isMouseButtonDown) else {
      return
    }
    debounceTimer?.invalidate()
    debounceTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      self?.handleDebounceFired()
    }
  }

  private func handleDebounceFired() {
    assertOnAXThread()
    debounceTimer = nil
    guard configuration != nil else { return }
    if let work = scheduler.takeDueWork(now: now, isMouseDown: isMouseButtonDown) {
      perform(work)
      schedulePublish()
    }
    scheduleDebounce()
  }

  // MARK: Reconciliation

  private func perform(_ work: DueWork) {
    if work.isFullPass {
      for app in Array(registry.apps.values) {
        refreshAndReconcile(app)
      }
      return
    }

    var reconciled = Set<WindowID>()
    for case .app(let pid) in work.targets {
      guard let app = registry.app(pid) else { continue }
      refreshAndReconcile(app)
      reconciled.formUnion(app.windows.values.map(\.id))
    }
    for case .window(let id) in work.targets where !reconciled.contains(id) {
      guard let window = registry.window(id), let app = registry.app(window.pid) else { continue }
      reconcile(window, in: app)
    }
  }

  private func refreshAndReconcile(_ app: ManagedApp) {
    guard refreshWindowList(of: app) else { return }
    for window in Array(app.windows.values) {
      reconcile(window, in: app)
    }
  }

  /// Syncs the app's tracked windows with `kAXWindows`. Only windows on the current Space are
  /// returned, so windows on other Spaces drop out and are re-added after a Space change.
  private func refreshWindowList(of app: ManagedApp) -> Bool {
    if isBackedOff(app) {
      for window in app.windows.values {
        window.status = .appUnresponsive
      }
      return false
    }

    switch AXClient.windows(ofApplication: app.element) {
    case .success(let elements):
      recordResponse(from: app)
      app.lastWindowListError = nil
      let currentKeys = Set(elements.map { AXElementKey(element: $0) })
      for window in Array(app.windows.values)
      where !currentKeys.contains(AXElementKey(element: window.element)) {
        removeWindow(window, from: app)
      }
      for element in elements where app.windows[AXElementKey(element: element)] == nil {
        let window = registry.addWindow(element, to: app)
        if let observer = app.observer {
          observeWindow(window, with: observer)
        }
      }
      return true

    case .failure(let failure) where failure.axError == .noValue:
      // The app has no windows.
      app.lastWindowListError = nil
      for window in Array(app.windows.values) {
        removeWindow(window, from: app)
      }
      return true

    case .failure(let failure):
      app.lastWindowListError = failure
      recordFailure(failure, for: app)
      return false
    }
  }

  private func reconcile(_ window: ManagedWindow, in app: ManagedApp) {
    guard let configuration else { return }
    let currentTime = now
    if isBackedOff(app) {
      window.status = .appUnresponsive
      return
    }

    let attributes: WindowAttributes
    switch AXClient.readWindowAttributes(window.element) {
    case .success(let value):
      attributes = value
      recordResponse(from: app)
    case .failure(let failure):
      if failure.isInvalidElement {
        removeWindow(window, from: app)
        return
      }
      window.lastError = failure
      window.status = .failed(.axError(failure))
      recordFailure(failure, for: app)
      return
    }
    window.attributes = attributes

    let host = attributes.frame.flatMap {
      DisplayGeometry.hostDisplay(forWindowFrameAX: $0, displays: configuration.displays)
    }
    let usable = host?.reservedArea?.usableFrameAX
    window.displayID = host?.displayID
    if let frame = attributes.frame, let usable {
      window.overlapsReservedStrip = WindowFrameAdjuster.overlapsReservedStrip(
        frame: frame,
        usableFrameAX: usable
      )
    } else {
      window.overlapsReservedStrip = false
    }

    // The engine owns an adjustment only while the frame is still exactly what it wrote.
    if let applied = window.appliedFrame, let frame = attributes.frame,
      !WindowFrameAdjuster.framesMatch(applied, frame)
    {
      window.originalFrame = nil
      window.appliedFrame = nil
    }

    let decision = WindowEligibilityPolicy.evaluate(
      window: attributes,
      app: app.context,
      ownPID: configuration.ownPID,
      excludedBundleIDs: configuration.excludedBundleIDs,
      hostDisplay: host
    )
    switch decision {
    case .ineligible(let reason):
      window.status = .ineligible(reason)
      return
    case .excluded:
      window.status = .excluded
      return
    case .eligible:
      break
    }
    guard let frame = attributes.frame, let usable else { return }

    guard window.overlapsReservedStrip else {
      scheduler.markCompliant(window.id)
      window.failedAtFrame = nil
      if window.appliedFrame == nil {
        window.status = .compliant
      }
      return
    }
    guard configuration.mode == .active else {
      window.status = .paused
      return
    }
    if let failedAt = window.failedAtFrame {
      // Keep the failure until the frame changes or the user retries; no hammering.
      if WindowFrameAdjuster.framesMatch(failedAt, frame) { return }
      window.failedAtFrame = nil
    }

    let adjustment = WindowFrameAdjuster.adjustment(
      for: frame,
      usableFrameAX: usable,
      isPositionSettable: attributes.isPositionSettable,
      isSizeSettable: attributes.isSizeSettable
    )
    switch adjustment {
    case .none:
      window.status = .compliant
    case .impossible(let reason):
      if window.status != .unsupported(reason) {
        let message = "Window \(window.id) of \(app.context.name) overlaps the bar and cannot "
          + "be adjusted: \(reason.rawValue)"
        Log.workArea.notice("\(message, privacy: .public)")
      }
      window.status = .unsupported(reason)
    case .move, .moveAndResize:
      switch scheduler.gate(window.id, now: currentTime) {
      case .blocked(let kind):
        if window.status != .overridden(kind) {
          let message = "Stopped adjusting window \(window.id) of \(app.context.name): "
            + kind.rawValue
          Log.workArea.notice("\(message, privacy: .public)")
        }
        window.status = .overridden(kind)
      case .allowed:
        apply(adjustment, to: window, in: app, from: frame, usable: usable, now: currentTime)
      }
    }
  }

  private func apply(
    _ adjustment: FrameAdjustment,
    to window: ManagedWindow,
    in app: ManagedApp,
    from frame: CGRect,
    usable: CGRect,
    now currentTime: TimeInterval
  ) {
    var lastReadBack = frame
    for _ in 0..<Timing.writeAttempts {
      if let failure = write(adjustment, to: window.element, in: app) {
        window.lastError = failure
        window.status = .failed(.axError(failure))
        if !failure.isCannotComplete {
          window.failedAtFrame = frame
        }
        recordFailure(failure, for: app)
        let message = "Writing frame of window \(window.id) of \(app.context.name) failed: "
          + failure.name
        Log.workArea.error("\(message, privacy: .public)")
        return
      }

      switch AXClient.readFrame(window.element) {
      case .failure(let failure):
        window.lastError = failure
        window.status = .failed(.axError(failure))
        return
      case .success(let readBack):
        lastReadBack = readBack
        guard WindowFrameAdjuster.overlapsReservedStrip(frame: readBack, usableFrameAX: usable)
        else {
          recordSuccess(
            adjustment,
            on: window,
            in: app,
            from: frame,
            to: readBack,
            now: currentTime
          )
          return
        }
      }
    }

    let reason: FailureReason
    if case .moveAndResize = adjustment,
      lastReadBack.height > usable.height + WindowFrameAdjuster.tolerance
    {
      reason = .minimumSizeTooLarge
    } else {
      reason = .notApplied
    }
    window.status = .failed(reason)
    window.failedAtFrame = lastReadBack
    window.attributes?.frame = lastReadBack
    window.overlapsReservedStrip = true
    let message = "Window \(window.id) of \(app.context.name) still overlaps after adjustment: "
      + "\(reason.description), frame \(lastReadBack)"
    Log.workArea.error("\(message, privacy: .public)")
  }

  private func recordSuccess(
    _ adjustment: FrameAdjustment,
    on window: ManagedWindow,
    in app: ManagedApp,
    from frame: CGRect,
    to readBack: CGRect,
    now currentTime: TimeInterval
  ) {
    if window.originalFrame == nil {
      window.originalFrame = frame
    }
    window.appliedFrame = readBack
    window.attributes?.frame = readBack
    window.overlapsReservedStrip = false
    window.lastError = nil
    window.failedAtFrame = nil
    if case .moveAndResize = adjustment {
      window.status = .adjusted(.movedAndResized)
    } else {
      window.status = .adjusted(.moved)
    }
    scheduler.recordCorrection(window.id, expectedFrame: readBack, now: currentTime)
    let message = "Adjusted window \(window.id) of \(app.context.name): \(frame) -> \(readBack)"
    Log.workArea.info("\(message, privacy: .public)")
  }

  private func write(
    _ adjustment: FrameAdjustment,
    to element: AXUIElement,
    in app: ManagedApp
  ) -> AXFailure? {
    // With AXEnhancedUserInterface on, apps such as Chrome animate AX frame changes, so a write
    // lands late or half way and the read-back fails. Turn it off around the write, as other
    // AX window managers do, and put it back afterwards.
    let hadEnhancedUserInterface = AXClient.isEnhancedUserInterfaceOn(app.element)
    if hadEnhancedUserInterface {
      _ = AXClient.setEnhancedUserInterface(app.element, false)
    }
    defer {
      if hadEnhancedUserInterface {
        _ = AXClient.setEnhancedUserInterface(app.element, true)
      }
    }

    switch adjustment {
    case .move(let origin):
      return AXClient.setPosition(element, origin)
    case .moveAndResize(let origin, let size):
      // Position first so the new size fits below it. Position again because some apps clamp
      // the size against their current origin and shift the window.
      if let failure = AXClient.setPosition(element, origin) { return failure }
      if let failure = AXClient.setSize(element, size) { return failure }
      return AXClient.setPosition(element, origin)
    case .none, .impossible:
      return nil
    }
  }

  /// Restores windows the engine still owns: only those whose frame is exactly what it wrote.
  /// Windows the user moved since then are left alone.
  private func restoreAdjustedWindows() {
    let deadline = now + Timing.restoreBudget
    var restoredCount = 0
    for window in registry.allWindows {
      guard let original = window.originalFrame, let applied = window.appliedFrame else {
        continue
      }
      guard now < deadline else {
        Log.workArea.notice("Restore time budget used up; remaining windows keep their frames")
        break
      }
      window.originalFrame = nil
      window.appliedFrame = nil
      guard case .success(let current) = AXClient.readFrame(window.element),
        WindowFrameAdjuster.framesMatch(current, applied)
      else { continue }

      if original.size != applied.size,
        let failure = AXClient.setSize(window.element, original.size)
      {
        let message = "Restoring size of window \(window.id) failed: \(failure.name)"
        Log.workArea.error("\(message, privacy: .public)")
      }
      if let failure = AXClient.setPosition(window.element, original.origin) {
        let message = "Restoring position of window \(window.id) failed: \(failure.name)"
        Log.workArea.error("\(message, privacy: .public)")
        continue
      }
      restoredCount += 1
    }
    Log.workArea.info("Restored \(restoredCount) adjusted window(s)")
  }

  // MARK: Failures

  private func recordFailure(_ failure: AXFailure, for app: ManagedApp) {
    guard failure.isCannotComplete else { return }
    app.consecutiveTimeouts += 1
    guard app.consecutiveTimeouts >= Timing.timeoutsBeforeBackoff, app.unresponsiveUntil == nil
    else { return }
    // Doubles while the app stays silent, so a helper that never answers stops costing a
    // messaging timeout on the AX thread every 30 s.
    let backoff = min(
      Timing.unresponsiveBackoff * pow(2, Double(app.backoffLevel)),
      Timing.maxUnresponsiveBackoff
    )
    app.backoffLevel = min(app.backoffLevel + 1, Timing.maxBackoffLevel)
    app.unresponsiveUntil = now + backoff
    let message = "\(app.context.name) is not responding to AX; skipping it for \(Int(backoff)) s"
    Log.ax.notice("\(message, privacy: .public)")
  }

  /// The app answered an AX request, so it is no longer considered unresponsive.
  private func recordResponse(from app: ManagedApp) {
    app.consecutiveTimeouts = 0
    app.backoffLevel = 0
  }

  /// `consecutiveTimeouts` is kept when the backoff expires: one more timeout backs off again
  /// instead of two.
  private func isBackedOff(_ app: ManagedApp) -> Bool {
    guard let until = app.unresponsiveUntil else { return false }
    if now < until { return true }
    app.unresponsiveUntil = nil
    return false
  }

  // MARK: Publishing

  private func schedulePublish() {
    guard publishTimer == nil else { return }
    publishTimer = Timer.scheduledTimer(withTimeInterval: Timing.publishInterval, repeats: false) {
      [weak self] _ in
      self?.handlePublish()
    }
  }

  private func handlePublish() {
    assertOnAXThread()
    publishTimer = nil
    guard let configuration else { return }
    onSnapshot(makeSnapshot(configuration))
  }

  private func makeSnapshot(_ configuration: WorkAreaConfiguration) -> WorkAreaSnapshot {
    let windows = registry.allWindows.compactMap { window -> WindowDiagnostic? in
      guard let app = registry.app(window.pid) else { return nil }
      let frameAX = window.attributes?.frame
      return WindowDiagnostic(
        id: window.id,
        pid: window.pid,
        cgWindowID: window.cgWindowID,
        appName: app.context.name,
        bundleIdentifier: app.context.bundleIdentifier,
        title: window.attributes?.title ?? "",
        role: window.attributes?.role,
        subrole: window.attributes?.subrole,
        frameAX: frameAX,
        frameAppKit: frameAX.map {
          AXCoordinateConverter.appKitRect(
            fromAX: $0,
            primaryScreenHeight: configuration.primaryScreenHeight
          )
        },
        displayID: window.displayID,
        overlapsReservedStrip: window.overlapsReservedStrip,
        isFullScreen: window.attributes?.isFullScreen ?? false,
        isMinimized: window.attributes?.isMinimized ?? false,
        canClose: window.attributes?.hasCloseButton ?? false,
        canMinimize: window.attributes?.hasMinimizeButton ?? false,
        isPositionSettable: window.attributes?.isPositionSettable ?? false,
        isSizeSettable: window.attributes?.isSizeSettable ?? false,
        status: window.status,
        lastError: window.lastError
      )
    }
    .sorted { lhs, rhs in
      if lhs.isProblem != rhs.isProblem { return lhs.isProblem }
      if lhs.appName != rhs.appName {
        return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
      }
      return lhs.id < rhs.id
    }

    // Accessory apps include many helpers; only report issues for apps the user sees.
    let currentTime = now
    let appIssues = registry.apps.values
      .filter { $0.context.isRegular }
      .compactMap { app -> String? in
        if let until = app.unresponsiveUntil, until > currentTime {
          return "\(app.context.name): not responding to Accessibility requests"
        }
        if let failure = app.lastWindowListError {
          return "\(app.context.name): cannot list windows (\(failure.name))"
        }
        return nil
      }
      .sorted()

    let engineState: EngineState
    switch configuration.mode {
    case .active: engineState = .active
    case .paused: engineState = .paused
    case .disabled: engineState = .disabled
    }
    return WorkAreaSnapshot(engineState: engineState, windows: windows, appIssues: appIssues)
  }

  // MARK: Helpers

  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

  private var isMouseButtonDown: Bool {
    CGEventSource.buttonState(.combinedSessionState, button: .left)
  }

  private func assertOnAXThread() {
    assert(thread.isCurrent, "WorkAreaManager state accessed off the AX thread")
  }
}
