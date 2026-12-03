import CoreGraphics
import Testing
@testable import Taskbar

private let window = WindowID(rawValue: 1)
private let frame = CGRect(x: 100, y: 256, width: 800, height: 600)

struct ReconcileSchedulerDebounceTests {
  @Test func shouldNotRunWorkBeforeQuietPeriodElapses() {
    var scheduler = ReconcileScheduler()
    scheduler.markDirty(.window(window), isMouseDown: false, now: 10)

    #expect(scheduler.takeDueWork(now: 10.1, isMouseDown: false) == nil)
    #expect(scheduler.delayUntilDue(now: 10.1, isMouseDown: false)! > 0.14)
  }

  @Test func shouldRunPendingWorkAfterQuietPeriodAndClearIt() {
    var scheduler = ReconcileScheduler()
    scheduler.markDirty(.window(window), isMouseDown: false, now: 10)
    scheduler.markDirty(.app(42), isMouseDown: false, now: 10.05)

    let work = scheduler.takeDueWork(now: 10.3, isMouseDown: false)

    #expect(work == DueWork(isFullPass: false, targets: [.window(window), .app(42)]))
    #expect(!scheduler.hasPendingWork)
    #expect(scheduler.delayUntilDue(now: 10.3, isMouseDown: false) == nil)
  }

  @Test func shouldDeferWorkWhileMouseButtonIsDown() {
    var scheduler = ReconcileScheduler()
    scheduler.markDirty(.window(window), isMouseDown: true, now: 10)

    #expect(scheduler.takeDueWork(now: 20, isMouseDown: true) == nil)
    #expect(scheduler.delayUntilDue(now: 20, isMouseDown: true) == 0.25)
    #expect(scheduler.takeDueWork(now: 20, isMouseDown: false) != nil)
  }

  @Test func shouldReportFullPass() {
    var scheduler = ReconcileScheduler()
    scheduler.markFullPass(now: 0)

    #expect(scheduler.takeDueWork(now: 1, isMouseDown: false)?.isFullPass == true)
  }

  @Test func shouldDropPendingWorkForForgottenWindow() {
    var scheduler = ReconcileScheduler()
    scheduler.markDirty(.window(window), isMouseDown: false, now: 0)

    scheduler.forget(window)

    #expect(!scheduler.hasPendingWork)
  }
}

struct ReconcileSchedulerSelfChangeTests {
  @Test func shouldRecognizeOwnWriteWithinGracePeriod() {
    var scheduler = ReconcileScheduler()
    scheduler.recordCorrection(window, expectedFrame: frame, now: 5)

    #expect(scheduler.isSelfGenerated(window, frame: frame.offsetBy(dx: 0.5, dy: 0), now: 5.5))
  }

  @Test func shouldNotTreatOtherFramesOrLateEventsAsOwnWrites() {
    var scheduler = ReconcileScheduler()
    scheduler.recordCorrection(window, expectedFrame: frame, now: 5)

    #expect(!scheduler.isSelfGenerated(window, frame: frame.offsetBy(dx: 0, dy: 40), now: 5.5))
    #expect(!scheduler.isSelfGenerated(window, frame: frame, now: 6.5))
  }
}

struct ReconcileSchedulerContestTests {
  private func correct(_ scheduler: inout ReconcileScheduler, times: Int, from start: Double) {
    for index in 0..<times {
      let now = start + Double(index)
      #expect(scheduler.gate(window, now: now) == .allowed)
      scheduler.recordCorrection(window, expectedFrame: frame, now: now)
    }
  }

  @Test func shouldStopAfterLimitWhenSomethingElseKeepsMovingTheWindow() {
    var scheduler = ReconcileScheduler()
    correct(&scheduler, times: 3, from: 0)

    #expect(scheduler.gate(window, now: 3.5) == .blocked(.contested))
    #expect(scheduler.override(for: window) == .contested)
  }

  @Test func shouldReportUserOverrideWhenTheUserDraggedTheWindow() {
    var scheduler = ReconcileScheduler()
    correct(&scheduler, times: 3, from: 0)
    scheduler.markDirty(.window(window), isMouseDown: true, now: 3)

    #expect(scheduler.gate(window, now: 3.5) == .blocked(.userOverride))
  }

  @Test func shouldAllowCorrectionsAgainOnceOldOnesAgeOut() {
    var scheduler = ReconcileScheduler()
    correct(&scheduler, times: 3, from: 0)

    #expect(scheduler.gate(window, now: 12.5) == .allowed)
  }

  @Test func shouldClearOverrideWhenWindowLeavesStripButKeepCorrectionLog() {
    var scheduler = ReconcileScheduler()
    correct(&scheduler, times: 3, from: 0)
    _ = scheduler.gate(window, now: 3)

    scheduler.markCompliant(window)

    #expect(scheduler.override(for: window) == nil)
    // Still within the contest window, so a returning overlap is blocked again at once.
    #expect(scheduler.gate(window, now: 4) == .blocked(.contested))
  }

  @Test func shouldResetEverythingOnRetry() {
    var scheduler = ReconcileScheduler()
    correct(&scheduler, times: 3, from: 0)
    _ = scheduler.gate(window, now: 3)

    scheduler.clearOverride(window)

    #expect(scheduler.gate(window, now: 4) == .allowed)
  }
}
