import AppKit
import SwiftUI

/// Shows the Settings, Diagnostics and onboarding windows as plain AppKit windows. SwiftUI's
/// `openWindow`/`openSettings` cannot be reached reliably from a hosting view inside the panel.
@MainActor
final class AuxiliaryWindowPresenter {
  enum Kind: Hashable {
    case settings
    case diagnostics
    case accessibilityOnboarding
  }

  private var windows: [Kind: NSWindow] = [:]

  func show<Content: View>(
    _ kind: Kind,
    title: String,
    size: CGSize,
    content: () -> Content
  ) {
    let window = windows[kind] ?? makeWindow(title: title, size: size, rootView: content())
    windows[kind] = window
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  func close(_ kind: Kind) {
    windows[kind]?.close()
  }

  private func makeWindow<Content: View>(
    title: String,
    size: CGSize,
    rootView: Content
  ) -> NSWindow {
    let controller = NSHostingController(rootView: rootView)
    controller.sizingOptions = []
    let window = NSWindow(contentViewController: controller)
    window.title = title
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.setContentSize(size)
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}
