import AppKit
import SwiftUI

/// Holds a weak reference to the backing NSView of a taskbar app icon so its exact screen frame
/// and hosting bar panel can be read on hover or click, even across displays or inside a scroll
/// view.
@MainActor
final class TaskbarIconAnchorHandle {
  weak var view: NSView?

  var currentAnchor: TaskbarIconAnchor? {
    guard let view, let window = view.window, let screen = window.screen ?? NSScreen.main else {
      return nil
    }
    let rectInWindow = view.convert(view.bounds, to: nil)
    let iconFrame = window.convertToScreen(rectInWindow)
    return TaskbarIconAnchor(iconFrame: iconFrame, barFrame: window.frame, screen: screen)
  }
}

/// Invisible background view that connects an `AppIconView` to its `TaskbarIconAnchorHandle`.
struct WindowAnchorView: NSViewRepresentable {
  let handle: TaskbarIconAnchorHandle

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    handle.view = view
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {
    handle.view = nsView
  }
}
