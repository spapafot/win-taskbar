import AppKit
import SwiftUI

/// The borderless, non-activating panel that draws the bar. Clicking it never activates Taskbar or
/// takes keyboard focus from the frontmost app.
final class TaskbarPanel: NSPanel {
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
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  /// AppKit would otherwise nudge a borderless window that touches the screen edge.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// Lets the first click on the bar act immediately instead of only focusing the panel.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the arrow cursor over the bar.
///
/// Taskbar is never the active app, so AppKit's cursor rects never run for the bar and the
/// cursor kept the shape the last app gave it: moving down from a window's bottom edge left the
/// resize cursor showing over the whole bar. A tracking area that works while Taskbar is in the
/// background puts the arrow back on entering and on every move.
final class ArrowCursorView: NSView {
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
    NSCursor.arrow.set()
  }

  override func mouseMoved(with event: NSEvent) {
    NSCursor.arrow.set()
  }

  override func cursorUpdate(with event: NSEvent) {
    NSCursor.arrow.set()
  }
}
