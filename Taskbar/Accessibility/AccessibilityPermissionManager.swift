import AppKit
import ApplicationServices
import Observation
import os

/// Tracks whether this app may use the Accessibility API. There is no public notification for
/// changes, so it polls (cheap), which also catches access being revoked while running.
@MainActor
@Observable
final class AccessibilityPermissionManager {
  private static let pollInterval: TimeInterval = 1
  /// Value of `kAXTrustedCheckOptionPrompt`. The imported constant is a mutable C global, which
  /// Swift 6 rejects as shared mutable state.
  private static let promptOptionKey = "AXTrustedCheckOptionPrompt"
  private static let settingsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
  )

  private(set) var isTrusted = AXIsProcessTrusted()

  @ObservationIgnored var onChange: ((Bool) -> Void)?
  @ObservationIgnored private var timer: Timer?

  func start() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }

  /// Shows the system prompt that offers to open Privacy & Security.
  func requestAccess() {
    let options = [Self.promptOptionKey: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
    refresh()
  }

  func openSystemSettings() {
    guard let url = Self.settingsURL else { return }
    NSWorkspace.shared.open(url)
  }

  private func refresh() {
    let trusted = AXIsProcessTrusted()
    guard trusted != isTrusted else { return }
    isTrusted = trusted
    Log.ax.notice("Accessibility access \(trusted ? "granted" : "revoked", privacy: .public)")
    onChange?(trusted)
  }
}
