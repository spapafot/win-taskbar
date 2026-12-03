import Testing
@testable import Taskbar

struct DockAutoHidePreferencesTests {
  @Test func shouldSaveTheCurrentValuesWhenTheDockIsVisible() {
    let current = DockAutoHidePreferences(autohide: true)

    #expect(DockAutoHidePreferences.originalToSave(current: current) == current)
  }

  @Test func shouldSaveMacOSDefaultsWhenTheDockAlreadyLooksHidden() {
    let current = DockAutoHidePreferences(autohide: true, autohideDelay: 999)

    let original = DockAutoHidePreferences.originalToSave(current: current)

    #expect(original == .systemDefault)
  }

  @Test func shouldNotTreatAPlainAutoHidingDockAsHidden() {
    #expect(!DockAutoHidePreferences(autohide: true, autohideDelay: 0.5).looksHidden)
    #expect(!DockAutoHidePreferences(autohide: false, autohideDelay: 1000).looksHidden)
    #expect(DockAutoHidePreferences.hidden.looksHidden)
  }
}

struct DockHidingStepTests {
  private let visible = DockAutoHidePreferences(autohide: true)

  @Test func shouldSaveTheOriginalAndHideOnTheFirstHide() {
    let step = DockHidingStep.next(shouldHide: true, current: visible, savedOriginal: nil)

    #expect(step == .hide(saveOriginal: visible))
  }

  @Test func shouldKeepTheEarlierOriginalWhenHidingAgain() {
    // The user brought the Dock back with Cmd-Option-D; their real original is still saved.
    let shownByShortcut = DockAutoHidePreferences(autohide: false, autohideDelay: 1000)

    let step = DockHidingStep.next(
      shouldHide: true,
      current: shownByShortcut,
      savedOriginal: visible
    )

    #expect(step == .hide(saveOriginal: nil))
  }

  @Test func shouldDoNothingWhenAlreadyHiddenWithAnOriginalSaved() {
    let step = DockHidingStep.next(shouldHide: true, current: .hidden, savedOriginal: visible)

    #expect(step == .none)
  }

  @Test func shouldRestoreTheSavedOriginalWhenHidingIsTurnedOff() {
    let step = DockHidingStep.next(shouldHide: false, current: .hidden, savedOriginal: visible)

    #expect(step == .restore(visible))
  }

  @Test func shouldLeaveTheDockAloneWhenOffAndNothingIsSaved() {
    let step = DockHidingStep.next(shouldHide: false, current: visible, savedOriginal: nil)

    #expect(step == .none)
  }
}
