import Foundation
import Testing
@testable import Taskbar

struct WindowPreviewHoverStateTests {
  @Test func shouldDelayInitialShowAndCancelOnEarlyExit() {
    var state = WindowPreviewHoverState()

    let enter = state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: true)
    #expect(enter == [.scheduleShow(itemID: "app.a", delay: WindowPreviewHoverState.showDelay)])
    #expect(state.phase == .pendingShow(itemID: "app.a"))

    let exit = state.iconHoverExited(itemID: "app.a")
    #expect(exit == [.cancelShow])
    #expect(state.phase == .hidden)
  }

  @Test func shouldShowWhenTimerFiresWhileStillHovered() {
    var state = WindowPreviewHoverState()
    _ = state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: true)

    let show = state.showTimerFired(itemID: "app.a", hasWindows: true)
    #expect(show == [.cancelHide, .show(itemID: "app.a")])
    #expect(state.phase == .visible(itemID: "app.a", pinnedByClick: false))
  }

  @Test func shouldSwitchImmediatelyWhenHoveringAnotherAppWhileVisible() {
    var state = WindowPreviewHoverState()
    _ = state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: true)
    _ = state.showTimerFired(itemID: "app.a", hasWindows: true)

    let switchCmds = state.iconHoverEntered(itemID: "app.b", hasWindows: true, hoverEnabled: true)
    #expect(switchCmds == [.cancelShow, .cancelHide, .show(itemID: "app.b")])
    #expect(state.phase == .visible(itemID: "app.b", pinnedByClick: false))
  }

  @Test func shouldStayOpenWhenMovingFromIconIntoPreviewPanel() {
    var state = WindowPreviewHoverState()
    _ = state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: true)
    _ = state.showTimerFired(itemID: "app.a", hasWindows: true)

    let exitIcon = state.iconHoverExited(itemID: "app.a")
    #expect(exitIcon == [.scheduleHide(delay: WindowPreviewHoverState.hideDelay)])

    let enterPanel = state.panelHoverEntered()
    #expect(enterPanel == [.cancelHide])

    let exitPanel = state.panelHoverExited()
    #expect(exitPanel == [.scheduleHide(delay: WindowPreviewHoverState.hideDelay)])

    let hide = state.hideTimerFired(pointerInsideKeepZone: false)
    #expect(hide == [.hide])
    #expect(state.phase == .hidden)
  }

  @Test func shouldRescheduleHideWhilePointerPausesInBridgeGap() {
    var state = WindowPreviewHoverState()
    _ = state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: true)
    _ = state.showTimerFired(itemID: "app.a", hasWindows: true)
    _ = state.iconHoverExited(itemID: "app.a")

    let stillInGap = state.hideTimerFired(pointerInsideKeepZone: true)
    #expect(stillInGap == [.scheduleHide(delay: WindowPreviewHoverState.hideDelay)])
    #expect(state.phase == .visible(itemID: "app.a", pinnedByClick: false))
  }

  @Test func shouldIgnoreHoverWhenDisabledOrNoWindows() {
    var state = WindowPreviewHoverState()

    #expect(state.iconHoverEntered(itemID: "app.a", hasWindows: false, hoverEnabled: true).isEmpty)
    #expect(state.iconHoverEntered(itemID: "app.a", hasWindows: true, hoverEnabled: false).isEmpty)
    #expect(state.phase == .hidden)
  }

  @Test func shouldTogglePinnedOpenOnMultiWindowClick() {
    var state = WindowPreviewHoverState()

    let open = state.iconClicked(itemID: "app.a", windowCount: 2)
    #expect(open == [.cancelShow, .cancelHide, .show(itemID: "app.a")])
    #expect(state.phase == .visible(itemID: "app.a", pinnedByClick: true))

    // Leaving the icon does not auto-hide a click-pinned preview.
    #expect(state.iconHoverExited(itemID: "app.a").isEmpty)

    let close = state.iconClicked(itemID: "app.a", windowCount: 2)
    #expect(close == [.cancelShow, .cancelHide, .hide])
    #expect(state.phase == .hidden)
  }

  @Test func shouldHideWhenLastWindowCloses() {
    var state = WindowPreviewHoverState()
    _ = state.iconClicked(itemID: "app.a", windowCount: 2)

    #expect(state.windowsChanged(for: "app.a", windowCount: 1).isEmpty)
    #expect(state.phase == .visible(itemID: "app.a", pinnedByClick: true))

    let closed = state.windowsChanged(for: "app.a", windowCount: 0)
    #expect(closed == [.cancelHide, .hide])
    #expect(state.phase == .hidden)
  }
}
