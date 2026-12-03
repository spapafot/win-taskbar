import AppKit
import os

/// Hides the macOS Dock the way other Dock replacements do, because macOS has no API to turn it
/// off: auto-hide with a delay so long it never appears. The user's own values are saved first
/// and put back when hiding is turned off or Taskbar quits. Cmd-Option-D still shows the Dock.
@MainActor
final class SystemDockController {
  private static let dockDomain = "com.apple.dock" as CFString
  private static let dockBundleIdentifier = "com.apple.dock"
  private static let savedOriginalKey = "savedDockAutoHidePreferences"

  private enum DockKey {
    static let autohide = "autohide"
    static let autohideDelay = "autohide-delay"
    static let autohideTimeModifier = "autohide-time-modifier"
  }

  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  func apply(hidesDock: Bool) {
    let current = Self.readDockPreferences()
    let step = DockHidingStep.next(
      shouldHide: hidesDock,
      current: current,
      savedOriginal: savedOriginal()
    )
    switch step {
    case .none:
      return
    case .hide(let original):
      // Without a saved original the Dock could not be put back, so do not hide it.
      if let original, !save(original) { return }
      write(.hidden, replacing: current)
      Log.app.notice("macOS Dock hidden")
    case .restore(let original):
      write(original, replacing: current)
      defaults.removeObject(forKey: Self.savedOriginalKey)
      Log.app.notice("macOS Dock settings restored")
    }
  }

  // MARK: Saved original

  private func savedOriginal() -> DockAutoHidePreferences? {
    guard let data = defaults.data(forKey: Self.savedOriginalKey) else { return nil }
    do {
      return try JSONDecoder().decode(DockAutoHidePreferences.self, from: data)
    } catch {
      Log.app.error("Saved Dock settings unreadable: \(error, privacy: .public)")
      return nil
    }
  }

  private func save(_ original: DockAutoHidePreferences) -> Bool {
    do {
      defaults.set(try JSONEncoder().encode(original), forKey: Self.savedOriginalKey)
      return true
    } catch {
      Log.app.error("Could not save Dock settings, Dock left as is: \(error, privacy: .public)")
      return false
    }
  }

  // MARK: com.apple.dock

  private static func readDockPreferences() -> DockAutoHidePreferences {
    // Picks up changes made elsewhere (Cmd-Option-D, System Settings) since the last read.
    CFPreferencesAppSynchronize(dockDomain)
    func number(_ key: String) -> NSNumber? {
      CFPreferencesCopyAppValue(key as CFString, dockDomain) as? NSNumber
    }
    return DockAutoHidePreferences(
      autohide: number(DockKey.autohide)?.boolValue,
      autohideDelay: number(DockKey.autohideDelay)?.doubleValue,
      autohideTimeModifier: number(DockKey.autohideTimeModifier)?.doubleValue
    )
  }

  /// Writes the values (nil removes the key) and restarts the Dock so it reads them. Skipped when
  /// nothing changes: a Dock restart brings background windows to the front.
  private func write(
    _ values: DockAutoHidePreferences,
    replacing current: DockAutoHidePreferences
  ) {
    guard values != current else { return }
    let entries: [(String, CFPropertyList?)] = [
      (DockKey.autohide, values.autohide.map { $0 as CFBoolean }),
      (DockKey.autohideDelay, values.autohideDelay.map { $0 as CFNumber }),
      (DockKey.autohideTimeModifier, values.autohideTimeModifier.map { $0 as CFNumber }),
    ]
    for (key, value) in entries {
      CFPreferencesSetAppValue(key as CFString, value, Self.dockDomain)
    }
    guard CFPreferencesAppSynchronize(Self.dockDomain) else {
      Log.app.error("Could not save the Dock's preferences")
      return
    }
    restartDock()
  }

  /// Like `killall Dock`: launchd starts the Dock again right away with the new values.
  private func restartDock() {
    let docks = NSRunningApplication.runningApplications(
      withBundleIdentifier: Self.dockBundleIdentifier
    )
    for dock in docks {
      kill(dock.processIdentifier, SIGTERM)
    }
  }
}
