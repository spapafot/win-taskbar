/// The three com.apple.dock keys that decide whether the macOS Dock can appear. A nil value means
/// the key is not set, so macOS uses its default.
nonisolated struct DockAutoHidePreferences: Codable, Equatable, Sendable {
  /// Seconds before the Dock slides in at the screen edge. The macOS default is about 0.5 s, so a
  /// delay this long only comes from a tool that hid the Dock, or an earlier Taskbar session.
  static let alreadyHiddenDelayThreshold: Double = 100

  /// Auto-hide with a delay so long the Dock never appears, and no slide animation, which would
  /// otherwise flash the Dock at the edge. The same values docky and ApolloShell use.
  static let hidden = DockAutoHidePreferences(
    autohide: true,
    autohideDelay: 1000,
    autohideTimeModifier: 0
  )
  /// No keys set.
  static let systemDefault = DockAutoHidePreferences()

  var autohide: Bool?
  var autohideDelay: Double?
  var autohideTimeModifier: Double?

  init(autohide: Bool? = nil, autohideDelay: Double? = nil, autohideTimeModifier: Double? = nil) {
    self.autohide = autohide
    self.autohideDelay = autohideDelay
    self.autohideTimeModifier = autohideTimeModifier
  }

  var looksHidden: Bool {
    autohide == true && (autohideDelay ?? 0) >= Self.alreadyHiddenDelayThreshold
  }

  /// What to put back later. A Dock that already looks hidden (after a crash, or hidden by another
  /// tool) is not the user's real setting, so restoring then goes back to the macOS defaults.
  static func originalToSave(current: DockAutoHidePreferences) -> DockAutoHidePreferences {
    current.looksHidden ? .systemDefault : current
  }
}

/// What to do to the Dock to reach the requested state.
nonisolated enum DockHidingStep: Equatable, Sendable {
  case none
  /// Write the hidden values. `saveOriginal` is nil when an earlier original is still saved,
  /// which must not be overwritten.
  case hide(saveOriginal: DockAutoHidePreferences?)
  case restore(DockAutoHidePreferences)

  static func next(
    shouldHide: Bool,
    current: DockAutoHidePreferences,
    savedOriginal: DockAutoHidePreferences?
  ) -> DockHidingStep {
    switch (shouldHide, savedOriginal) {
    case (true, nil):
      return .hide(saveOriginal: DockAutoHidePreferences.originalToSave(current: current))
    case (true, .some):
      return current.looksHidden ? .none : .hide(saveOriginal: nil)
    case (false, .some(let original)):
      return .restore(original)
    case (false, nil):
      return .none
    }
  }
}
