import AppKit

/// The Start menu: the installed apps in a flyout above the left end of the bar whose Start
/// button was clicked. It closes when an app is opened, and as every flyout does.
@MainActor
final class StartMenuController {
  private static let preferredSize = CGSize(width: 616, height: 680)

  private let model: StartMenuModel
  private let apps: TaskbarAppsModel
  private let actions: TaskbarActions
  private lazy var flyout = FlyoutController(
    preferredSize: Self.preferredSize,
    edge: .leading,
    onWillShow: { [weak self] in self?.prepareForShowing() },
    makeContentView: { [weak self] in self?.makeContentView() ?? NSView() }
  )

  init(apps: TaskbarAppsModel, actions: TaskbarActions) {
    self.model = StartMenuModel()
    self.apps = apps
    self.actions = actions
    // Scans and renders icons now, so the first open is instant.
    model.reload()
  }

  var isShown: Bool { flyout.isShown }

  func toggle() {
    flyout.toggle()
  }

  func close() {
    flyout.close()
  }

  /// Rescans, so an app installed since the last open shows up.
  private func prepareForShowing() {
    model.query = ""
    model.reload()
  }

  private func makeContentView() -> NSView {
    FlyoutController.contentView(
      StartMenuView(
        model: model,
        apps: apps,
        onOpen: { [weak self] application in
          self?.close()
          self?.apps.open(application)
        },
        onShowInFinder: { [weak self] application in
          self?.close()
          self?.apps.showInFinder(application)
        },
        onSettings: { [weak self] in
          self?.close()
          self?.actions.openSettings()
        },
        onQuit: { [weak self] in self?.actions.quit() }
      )
    )
  }
}
