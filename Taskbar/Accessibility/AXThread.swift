import Foundation

/// A dedicated thread with its own run loop. All Accessibility calls, `AXObserver` callbacks and
/// engine timers run here, so they are serialized and never block the main thread. A hung app can
/// stall this thread for at most the AX messaging timeout.
nonisolated final class AXThread: Thread, @unchecked Sendable {
  private let readySemaphore = DispatchSemaphore(value: 0)
  // Written once in `main()` before `readySemaphore` is signalled; read only after the wait.
  private var runLoopStorage: CFRunLoop?

  override init() {
    super.init()
    name = "com.spapafot.Taskbar.accessibility"
    qualityOfService = .userInitiated
  }

  /// The thread's run loop. Valid once `startAndWait()` has returned.
  var runLoop: CFRunLoop {
    guard let runLoopStorage else {
      preconditionFailure("AXThread.runLoop used before startAndWait()")
    }
    return runLoopStorage
  }

  var isCurrent: Bool { Thread.current === self }

  func startAndWait() {
    start()
    readySemaphore.wait()
  }

  override func main() {
    runLoopStorage = CFRunLoopGetCurrent()
    // A run loop without sources returns immediately; a port keeps it alive.
    RunLoop.current.add(Port(), forMode: .default)
    readySemaphore.signal()
    while !isCancelled {
      _ = RunLoop.current.run(mode: .default, before: .distantFuture)
    }
  }

  /// Runs `block` on this thread, after already queued blocks.
  func perform(_ block: @escaping @Sendable () -> Void) {
    CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
    CFRunLoopWakeUp(runLoop)
  }
}
