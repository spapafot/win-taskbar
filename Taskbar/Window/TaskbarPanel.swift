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
