import AppKit

/// The window chooser for an app with several windows: a menu of window titles above the bar.
/// A menu rather than thumbnails, because titles come from AX while thumbnails would need
/// Screen Recording. A menu also opens reliably from the non-activating bar panel, like the
/// Start menu does.
@MainActor
enum WindowChooserMenu {
  /// Added to the menu height when placing it above the bar. NSMenu.size already runs about
  /// 5 pt taller than the menu window, which leaves a small gap on its own.
  private static let gapAboveBar: CGFloat = 0

  static func present(
    windows: [TaskbarWindow],
    appName: String,
    onSelect: @escaping @MainActor (TaskbarWindow) -> Void,
    onShowAll: @escaping @MainActor () -> Void
  ) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for window in windows {
      let item = ClosureMenuItem(title: window.displayTitle(appName: appName)) {
        onSelect(window)
      }
      item.image = NSImage(
        systemSymbolName: window.isMinimized ? "minus.rectangle" : "macwindow",
        accessibilityDescription: window.isMinimized ? "Minimized" : nil
      )
      menu.addItem(item)
    }
    menu.addItem(.separator())
    menu.addItem(ClosureMenuItem(title: "Show All Windows", handler: onShowAll))
    // Opened in screen coordinates, not in the bar's view, so it would not match the bar.
    menu.appearance = TaskbarPanel.barAppearance

    // Read now: by the time the menu opens, the current event has moved on.
    let origin = menuOrigin(for: NSApp.currentEvent, menuHeight: menu.size.height)
    // Opening after the gesture handler returns keeps the menu's tracking loop out of
    // SwiftUI's event handling.
    Task { @MainActor in
      BarMenuPresenter.popUp(menu, at: origin, in: nil)
    }
  }

  /// Top-left corner of the menu in screen coordinates. For a click, the menu sits above the bar
  /// at the click, the way the Dock and Windows place theirs instead of covering the button.
  /// Opened through Accessibility (VoiceOver, scripts) there is no click, so it opens at the
  /// pointer.
  private static func menuOrigin(for event: NSEvent?, menuHeight: CGFloat) -> NSPoint {
    guard let event, let barWindow = event.window,
      event.type == .leftMouseUp || event.type == .leftMouseDown
    else { return NSEvent.mouseLocation }
    let clickX = barWindow.convertPoint(toScreen: event.locationInWindow).x
    return NSPoint(x: clickX, y: barWindow.frame.maxY + gapAboveBar + menuHeight)
  }
}

/// A menu item that runs a closure, so menus can be built without target objects.
/// Nonisolated like NSMenuItem itself; AppKit sends menu actions on the main thread.
nonisolated final class ClosureMenuItem: NSMenuItem {
  private let handler: @MainActor () -> Void

  init(title: String, handler: @escaping @MainActor () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(invoke), keyEquivalent: "")
    // The menu retains its items, and `target` is weak, so this does not leak.
    target = self
  }

  @available(*, unavailable)
  required init(coder: NSCoder) {
    fatalError("ClosureMenuItem is created in code only")
  }

  @objc private func invoke() {
    // Copied out so the main-actor closure does not capture the non-Sendable item.
    let handler = handler
    MainActor.assumeIsolated { handler() }
  }
}
