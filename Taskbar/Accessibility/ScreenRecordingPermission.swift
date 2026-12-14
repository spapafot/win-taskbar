import AppKit
import CoreGraphics
import Foundation
import os

/// Optional Screen Recording access for live window thumbnails. Never prompts unless the user
/// explicitly requests it from Settings or the preview footer.
@MainActor
enum ScreenRecordingPermission {
  private static let settingsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
  )

  /// Checks permission without showing any system prompt.
  static var isGranted: Bool {
    CGPreflightScreenCaptureAccess()
  }

  /// Registers Taskbar in Screen Recording settings and shows the system prompt if not yet asked.
  @discardableResult
  static func requestAccess() -> Bool {
    let granted = CGRequestScreenCaptureAccess()
    Log.previews.notice("Screen Recording access requested (currently \(granted ? "granted" : "not granted", privacy: .public))")
    return granted
  }

  static func openSystemSettings() {
    guard let url = settingsURL else { return }
    NSWorkspace.shared.open(url)
  }
}
