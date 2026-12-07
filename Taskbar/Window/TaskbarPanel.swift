import AppKit
import SwiftUI

/// The borderless, non-activating panel that draws the bar. Clicking it never activates Taskbar or
/// takes keyboard focus from the frontmost app.
final class TaskbarPanel: NSPanel {
  /// Dark whatever the system appearance, like Windows' dark taskbar; the flyouts opened from
  /// the bar match it. Taskbar's other windows, Settings and Diagnostics, follow the system.
  static let barAppearance = NSAppearance(named: .darkAqua)

  init() {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    // Above normal and floating windows; below menus, pop-ups and the screen saver.
    level = .statusBar
    // On every Space, not moved by Mission Control, skipped by Cmd-` cycling. This does not keep
    // it out of full-screen Spaces; TaskbarWindowController hides it there (FullScreenDetector).
    collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    hidesOnDeactivate = false
    isMovable = false
    isMovableByWindowBackground = false
    hasShadow = false
    isOpaque = false
    backgroundColor = .clear
    isReleasedWhenClosed = false
    animationBehavior = .none
    becomesKeyOnlyIfNeeded = true
    appearance = Self.barAppearance
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  /// AppKit would otherwise nudge a borderless window that touches the screen edge.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// Lets the first click on the bar act immediately instead of only focusing the panel, and opens
/// the bar's right-click menus upward from the click.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  /// AppKit opens a context menu downward from the click and, with no room below the bar, pushes
  /// it up against the bottom of the screen, over the bar. This opens the menu SwiftUI made for
  /// the clicked view with its bottom-left corner at the click instead. Without a menu, AppKit
  /// handles the click as before.
  override func rightMouseDown(with event: NSEvent) {
    guard let window, let menu = menu(for: event) else {
      super.rightMouseDown(with: event)
      return
    }
    let click = window.convertPoint(toScreen: event.locationInWindow)
    let topLeft = NSPoint(x: click.x, y: click.y + menu.size.height)
    let location = convert(window.convertPoint(fromScreen: topLeft), from: nil)
    BarMenuPresenter.popUp(menu, at: location, in: self)
  }
}

/// Shows the arrow cursor over the bar.
///
/// Without it the cursor kept the shape the last app gave it: moving down from a window's
/// bottom edge left the resize cursor showing over the whole bar. Taskbar is never the active
/// app, so this needs `BackgroundCursor.enable()`; the window server ignores the cursor from a
/// background app otherwise.
///
/// The tracking area puts the arrow back on entering and, while the app in front leaves
/// mouse-moved events to the window under the pointer, on every move. Apps whose key window
/// takes all mouse-moved events, such as VS Code and other Chromium apps, leave the bar only
/// entered and exited; while the pointer is over the bar, a global monitor sees their moves.
/// Their resize zone also reaches a few points past the window into the bar (a press there still
/// goes to the bar), so they can set the resize cursor just after the arrow.
final class ArrowCursorView: NSView {
  /// Long enough for the app in front to have set its own cursor for the same move.
  private static let arrowRepeatDelay: TimeInterval = 0.1

  /// Installed only while the pointer is over the bar, so moves elsewhere cost nothing.
  private var otherAppsMouseMovedMonitor: Any?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    // `.inVisibleRect` keeps the area matched to the view as the bar is resized.
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("ArrowCursorView is created in code only")
  }

  override func mouseEntered(with event: NSEvent) {
    showArrow()
    watchMovesSentToOtherApps()
  }

  override func mouseExited(with event: NSEvent) {
    stopWatchingMovesSentToOtherApps()
  }

  override func mouseMoved(with event: NSEvent) {
    showArrow()
  }

  override func cursorUpdate(with event: NSEvent) {
    showArrow()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil {
      stopWatchingMovesSentToOtherApps()
    }
  }

  /// Sets the arrow now and once more after the last move, in case the app in front set its
  /// resize cursor after this one; it would otherwise stay until the pointer moves again.
  private func showArrow() {
    setArrowIfBarIsUnderPointer()
    NSObject.cancelPreviousPerformRequests(
      withTarget: self,
      selector: #selector(setArrowIfBarIsUnderPointer),
      object: nil
    )
    perform(#selector(setArrowIfBarIsUnderPointer), with: nil, afterDelay: Self.arrowRepeatDelay)
  }

  private func watchMovesSentToOtherApps() {
    guard otherAppsMouseMovedMonitor == nil else { return }
    // Mouse events need no permission for a global monitor.
    otherAppsMouseMovedMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) {
      [weak self] _ in
      self?.showArrow()
    }
  }

  private func stopWatchingMovesSentToOtherApps() {
    guard let monitor = otherAppsMouseMovedMonitor else { return }
    NSEvent.removeMonitor(monitor)
    otherAppsMouseMovedMonitor = nil
  }

  /// Only when the bar is the window under the pointer: a menu or panel of another app can sit
  /// above the bar and keeps its own cursor, and a missed `mouseExited` (the bar hidden under the
  /// pointer for a full-screen window) must never force the arrow over another app.
  @objc private func setArrowIfBarIsUnderPointer() {
    guard let window, window.isVisible else { return }
    let windowUnderPointer = NSWindow.windowNumber(
      at: NSEvent.mouseLocation,
      belowWindowWithWindowNumber: 0
    )
    guard windowUnderPointer == window.windowNumber else { return }
    NSCursor.arrow.set()
  }
}
