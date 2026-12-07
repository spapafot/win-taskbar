import AppKit

/// Opens menus from the bar so they follow the pointer.
///
/// Mouse moves go to the app in front, and VS Code and other Chromium apps take every one, so a
/// menu of Taskbar's, which is never the active app, barely highlighted the item under the
/// pointer (measured: items lagged or never lit up with VS Code in front, and lit up within
/// 13 ms with iTerm2 in front). Taskbar comes forward while the menu is open and gives the
/// focus back when it closes.
@MainActor
enum BarMenuPresenter {
  /// `location` is the menu's top-left corner, in `view` coordinates or, without a view, in
  /// screen coordinates.
  static func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView?) {
    let previousApp = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    menu.popUp(positioning: nil, at: location, in: view)
    giveFocusBack(to: previousApp)
  }

  /// Not when the chosen item opened a Taskbar window, such as Settings, which keeps the focus,
  /// or hid or quit that app, which bringing it forward would undo.
  private static func giveFocusBack(to app: NSRunningApplication?) {
    guard let app, app != NSRunningApplication.current, !app.isHidden, !app.isTerminated,
      NSApp.isActive, NSApp.keyWindow == nil
    else { return }
    app.activate(options: [])
  }
}
