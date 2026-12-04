import AppKit
import os

/// Lets Taskbar set the cursor while another app is active.
///
/// The window server ignores `NSCursor.set()` from an app that is not active, even over the
/// app's own window and from an `.activeAlways` tracking area. Taskbar is never active, so
/// without this the bar cannot replace a resize or I-beam cursor left by the app in front.
///
/// The only switch is the private `SetsCursorInBackground` property of the app's window-server
/// connection. Its functions are looked up at run time rather than linked, so if a future macOS
/// removes them Taskbar still launches and the bar just keeps the cursor the app in front set.
enum BackgroundCursor {
  private typealias DefaultConnection = @convention(c) () -> Int32
  private typealias SetConnectionProperty = @convention(c) (
    Int32, Int32, CFString, CFTypeRef
  ) -> Int32

  /// Turns the property on for this process. Call once at launch.
  static func enable() {
    // RTLD_DEFAULT, which Swift does not import: search every loaded image.
    let allLoadedImages = UnsafeMutableRawPointer(bitPattern: -2)
    guard
      let defaultConnection = dlsym(allLoadedImages, "_CGSDefaultConnection"),
      let setConnectionProperty = dlsym(allLoadedImages, "CGSSetConnectionProperty")
    else {
      Log.app.error("Cannot set the cursor in the background: window server functions missing")
      return
    }
    let connection = unsafeBitCast(defaultConnection, to: DefaultConnection.self)()
    let error = unsafeBitCast(setConnectionProperty, to: SetConnectionProperty.self)(
      connection,
      connection,
      "SetsCursorInBackground" as CFString,
      kCFBooleanTrue
    )
    if error != 0 {
      Log.app.error("Cannot set the cursor in the background: window server error \(error)")
    }
  }
}
