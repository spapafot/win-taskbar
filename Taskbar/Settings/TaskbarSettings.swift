import Foundation
import Observation

/// User preferences, persisted locally in UserDefaults.
@MainActor
@Observable
final class TaskbarSettings {
  static let barHeightRange: ClosedRange<Double> = 36...80
  static let iconSizeRange: ClosedRange<Double> = 16...48

  private enum Key {
    static let keepWindowsAboveTaskbar = "keepWindowsAboveTaskbar"
    static let barHeight = "barHeight"
    static let iconSize = "iconSize"
    static let excludedBundleIDs = "excludedBundleIDs"
    static let hidesSystemDock = "hidesSystemDock"
    static let showWindowPreviews = "showWindowPreviews"
    static let peekWindowOnPreviewHover = "peekWindowOnPreviewHover"
    static let dismissedThumbnailPrompt = "dismissedThumbnailPrompt"
  }

  private enum Default {
    static let barHeight: Double = 66
    static let iconSize: Double = 36
  }

  var keepWindowsAboveTaskbar: Bool {
    didSet { defaults.set(keepWindowsAboveTaskbar, forKey: Key.keepWindowsAboveTaskbar) }
  }

  var barHeight: Double {
    didSet { defaults.set(barHeight, forKey: Key.barHeight) }
  }

  var iconSize: Double {
    didSet { defaults.set(iconSize, forKey: Key.iconSize) }
  }

  /// Apps whose windows are never moved (for apps that conflict with window management).
  var excludedBundleIDs: [String] {
    didSet { defaults.set(excludedBundleIDs, forKey: Key.excludedBundleIDs) }
  }

  /// Keeps the macOS Dock from appearing while Taskbar runs.
  var hidesSystemDock: Bool {
    didSet { defaults.set(hidesSystemDock, forKey: Key.hidesSystemDock) }
  }

  /// Shows window previews when hovering over running app buttons on the taskbar.
  var showWindowPreviews: Bool {
    didSet { defaults.set(showWindowPreviews, forKey: Key.showWindowPreviews) }
  }

  /// Shows a full-size click-through overlay of a window when hovering its preview card.
  var peekWindowOnPreviewHover: Bool {
    didSet { defaults.set(peekWindowOnPreviewHover, forKey: Key.peekWindowOnPreviewHover) }
  }

  /// Hides the one-line "Enable live window thumbnails…" hint inside the preview popup.
  var dismissedThumbnailPrompt: Bool {
    didSet { defaults.set(dismissedThumbnailPrompt, forKey: Key.dismissedThumbnailPrompt) }
  }

  /// Temporary. Not persisted, so a relaunch always resumes keeping windows above the bar.
  var isPaused = false

  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    defaults.register(defaults: [
      Key.keepWindowsAboveTaskbar: true,
      Key.barHeight: Default.barHeight,
      Key.iconSize: Default.iconSize,
      Key.hidesSystemDock: false,
      Key.showWindowPreviews: true,
      Key.peekWindowOnPreviewHover: true,
      Key.dismissedThumbnailPrompt: false,
    ])
    keepWindowsAboveTaskbar = defaults.bool(forKey: Key.keepWindowsAboveTaskbar)
    barHeight = defaults.double(forKey: Key.barHeight).clamped(to: Self.barHeightRange)
    iconSize = defaults.double(forKey: Key.iconSize).clamped(to: Self.iconSizeRange)
    excludedBundleIDs = defaults.stringArray(forKey: Key.excludedBundleIDs) ?? []
    hidesSystemDock = defaults.bool(forKey: Key.hidesSystemDock)
    showWindowPreviews = defaults.bool(forKey: Key.showWindowPreviews)
    peekWindowOnPreviewHover = defaults.bool(forKey: Key.peekWindowOnPreviewHover)
    dismissedThumbnailPrompt = defaults.bool(forKey: Key.dismissedThumbnailPrompt)
  }
}

nonisolated private extension Double {
  func clamped(to range: ClosedRange<Double>) -> Double {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
