import ApplicationServices

/// One `AXObserver` for one process, scheduled on the AX thread's run loop.
///
/// Lifetime: the C callback reaches this object through an unretained pointer. `invalidate()`
/// removes the run-loop source before release, and because callbacks are delivered on the same
/// thread, no callback can run after that. Create, use and invalidate only on the AX thread.
nonisolated final class AccessibilityObserver {
  typealias Handler = (_ element: AXUIElement, _ notification: String) -> Void

  let pid: pid_t
  private let observer: AXObserver
  private let runLoop: CFRunLoop
  private let handler: Handler
  private var isInvalidated = false

  private init(pid: pid_t, observer: AXObserver, runLoop: CFRunLoop, handler: @escaping Handler) {
    self.pid = pid
    self.observer = observer
    self.runLoop = runLoop
    self.handler = handler
  }

  deinit {
    invalidate()
  }

  static func make(
    pid: pid_t,
    runLoop: CFRunLoop,
    handler: @escaping Handler
  ) -> Result<AccessibilityObserver, AXFailure> {
    var observerRef: AXObserver?
    let error = AXObserverCreate(pid, { _, element, notification, refcon in
      guard let refcon else { return }
      let owner = Unmanaged<AccessibilityObserver>.fromOpaque(refcon).takeUnretainedValue()
      owner.deliver(element: element, notification: notification as String)
    }, &observerRef)
    guard error == .success, let observerRef else { return .failure(AXFailure(error)) }

    let wrapper = AccessibilityObserver(
      pid: pid,
      observer: observerRef,
      runLoop: runLoop,
      handler: handler
    )
    CFRunLoopAddSource(runLoop, AXObserverGetRunLoopSource(observerRef), .defaultMode)
    return .success(wrapper)
  }

  /// Returns nil on success (an already registered notification counts as success).
  func add(_ notification: String, to element: AXUIElement) -> AXFailure? {
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    let error = AXObserverAddNotification(observer, element, notification as CFString, refcon)
    if error == .success || error == .notificationAlreadyRegistered { return nil }
    return AXFailure(error)
  }

  func remove(_ notification: String, from element: AXUIElement) {
    // Failure here only means the element is already gone; nothing to clean up.
    _ = AXObserverRemoveNotification(observer, element, notification as CFString)
  }

  func invalidate() {
    guard !isInvalidated else { return }
    isInvalidated = true
    CFRunLoopRemoveSource(runLoop, AXObserverGetRunLoopSource(observer), .defaultMode)
  }

  private func deliver(element: AXUIElement, notification: String) {
    guard !isInvalidated else { return }
    handler(element, notification)
  }
}
