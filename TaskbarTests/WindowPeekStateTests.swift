import Testing
@testable import Taskbar

struct WindowPeekStateTests {
  private let w1 = WindowID(rawValue: 1)
  private let w2 = WindowID(rawValue: 2)

  @Test func shouldDelayInitialPeekAndCancelOnEarlyExit() {
    var state = WindowPeekState()

    let enter = state.hoverChanged(windowID: w1, canPeek: true)
    #expect(enter == [.schedulePeek(windowID: w1, delay: WindowPeekState.peekDelay)])
    #expect(state.phase == .pending(windowID: w1))

    let exit = state.hoverChanged(windowID: nil, canPeek: true)
    #expect(exit == [.cancelPeek])
    #expect(state.phase == .idle)
  }

  @Test func shouldShowPeekWhenTimerFiresWhileStillHovered() {
    var state = WindowPeekState()
    _ = state.hoverChanged(windowID: w1, canPeek: true)

    let fire = state.peekTimerFired(windowID: w1, canPeek: true)
    #expect(fire == [.cancelHide, .showPeek(windowID: w1)])
    #expect(state.phase == .peeking(windowID: w1))
  }

  @Test func shouldSwitchImmediatelyBetweenCardsAcrossGap() {
    var state = WindowPeekState()
    _ = state.hoverChanged(windowID: w1, canPeek: true)
    _ = state.peekTimerFired(windowID: w1, canPeek: true)

    // Brief exit into the 8 pt gap between Card 1 and Card 2 schedules grace hide.
    let gap = state.hoverChanged(windowID: nil, canPeek: true)
    #expect(gap == [.scheduleHide(delay: WindowPeekState.gapGraceDelay)])
    #expect(state.phase == .peeking(windowID: w1))

    // Entering Card 2 cancels the hide and peeks Card 2 immediately.
    let nextCard = state.hoverChanged(windowID: w2, canPeek: true)
    #expect(nextCard == [.cancelPeek, .cancelHide, .showPeek(windowID: w2)])
    #expect(state.phase == .peeking(windowID: w2))
  }

  @Test func shouldHideWhenGapGraceTimerExpiresOffAnyCard() {
    var state = WindowPeekState()
    _ = state.hoverChanged(windowID: w1, canPeek: true)
    _ = state.peekTimerFired(windowID: w1, canPeek: true)
    _ = state.hoverChanged(windowID: nil, canPeek: true)

    let hide = state.hideTimerFired()
    #expect(hide == [.hidePeek])
    #expect(state.phase == .idle)
  }

  @Test func shouldHideImmediatelyWhenPeekDisabledOrDismissed() {
    var state = WindowPeekState()
    _ = state.hoverChanged(windowID: w1, canPeek: true)
    _ = state.peekTimerFired(windowID: w1, canPeek: true)

    let disabled = state.hoverChanged(windowID: w2, canPeek: false)
    #expect(disabled == [.cancelPeek, .cancelHide, .hidePeek])
    #expect(state.phase == .idle)

    _ = state.hoverChanged(windowID: w1, canPeek: true)
    _ = state.peekTimerFired(windowID: w1, canPeek: true)
    let dismissed = state.dismiss()
    #expect(dismissed == [.cancelPeek, .cancelHide, .hidePeek])
    #expect(state.phase == .idle)
  }
}
