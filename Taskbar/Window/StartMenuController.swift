import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Shows and hides the Start menu panel above the bar whose Start button was clicked.
///
/// The panel takes keyboard focus for the search field without activating Taskbar, so the app
/// in front stays active, like Spotlight. It closes when an app is opened, on Escape, when it
/// loses keyboard focus, and on any click outside it.
@MainActor
final class StartMenuController: NSObject, NSWindowDelegate {
  private static let preferredSize = CGSize(width: 616, height: 680)
  /// Space between the menu and the bar, and between the menu and the screen edges.
  private static let margin: CGFloat = 12

  private let model: StartMenuModel
  private let apps: TaskbarAppsModel
  private let actions: TaskbarActions
  private var panel: StartMenuPanel?
  private var eventMonitors: [Any] = []
  /// The click on the bar that closed the menu. Its mouse-up reaches Start's button action,
  /// which must not open the menu again. Matching mouse-down and mouse-up events share the
  /// event number.
  private var dismissingClickNumber: Int?

  init(apps: TaskbarAppsModel, actions: TaskbarActions) {
    self.model = StartMenuModel()
    self.apps = apps
    self.actions = actions
    super.init()
    // Scans and renders icons now, so the first open is instant.
    model.reload()
  }

  var isShown: Bool { panel?.isVisible == true }

  func toggle() {
    let event = NSApp.currentEvent
    let closedByThisClick = event?.type == .leftMouseUp
      && event?.eventNumber == dismissingClickNumber
    // Cleared either way: a number left over from a click elsewhere on the bar must not match
    // a later click.
    dismissingClickNumber = nil
    if closedByThisClick {
      return
    }
    if isShown {
      close()
    } else if let bar = barWindow(for: event) {
      show(above: bar)
    }
  }

  func close() {
    removeEventMonitors()
    guard let panel, panel.isVisible else { return }
    panel.orderOut(nil)
  }

  // MARK: Showing

  private func show(above bar: NSWindow) {
    guard let screen = bar.screen ?? NSScreen.main else { return }
    model.query = ""
    model.reload()

    let panel = self.panel ?? makePanel()
    self.panel = panel
    // A new view each time resets the scroll position and focuses the search field, as on
    // Windows.
    let hostingView = NSHostingView(rootView: makeRootView())
    // The panel's size comes from the screen, never from the SwiftUI content.
    hostingView.sizingOptions = []
    panel.contentView = hostingView
    panel.setFrame(frame(above: bar.frame, on: screen), display: false)
    panel.makeKeyAndOrderFront(nil)
    // The shadow follows the rounded corners only once the content has been drawn.
    DispatchQueue.main.async { panel.invalidateShadow() }
    installEventMonitors()
  }

  /// Anchored to the bar's left end like a left-aligned Windows 11 Start, and never taller
  /// than the space between the bar and the menu bar.
  private func frame(above barFrame: NSRect, on screen: NSScreen) -> NSRect {
    let bottom = barFrame.maxY + Self.margin
    let top = screen.visibleFrame.maxY - Self.margin
    let height = max(min(Self.preferredSize.height, top - bottom), 0)
    let width = min(Self.preferredSize.width, barFrame.width - 2 * Self.margin)
    return NSRect(x: barFrame.minX + Self.margin, y: bottom, width: width, height: height)
  }

  /// The bar that was clicked. Opened through Accessibility there is no click, so it is the bar
  /// on the screen with the pointer.
  private func barWindow(for event: NSEvent?) -> NSWindow? {
    if let bar = event?.window as? TaskbarPanel {
      return bar
    }
    let bars = NSApp.windows.filter { $0 is TaskbarPanel && $0.isVisible }
    let pointer = NSEvent.mouseLocation
    return bars.first { $0.screen?.frame.contains(pointer) == true } ?? bars.first
  }

  private func makePanel() -> StartMenuPanel {
    let panel = StartMenuPanel()
    panel.delegate = self
    return panel
  }

  private func makeRootView() -> StartMenuView {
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
  }

  // MARK: Dismissal

  func windowDidResignKey(_ notification: Notification) {
    close()
  }

  private func installEventMonitors() {
    removeEventMonitors()
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    // Clicks in other apps. Mouse events need no permission for a global monitor.
    if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
      self?.close()
    }) {
      eventMonitors.append(monitor)
    }
    if let monitor = NSEvent.addLocalMonitorForEvents(
      matching: clicks.union(.keyDown),
      handler: { [weak self] event in self?.handleLocalEvent(event) ?? event }
    ) {
      eventMonitors.append(monitor)
    }
  }

  private func removeEventMonitors() {
    for monitor in eventMonitors {
      NSEvent.removeMonitor(monitor)
    }
    eventMonitors.removeAll()
  }

  /// Escape closes the menu; so does a click on a bar, which never takes keyboard focus and so
  /// would not close it otherwise. Clicks in menus opened from the panel pass through.
  private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
    switch event.type {
    case .keyDown where event.keyCode == UInt16(kVK_Escape) && event.window === panel:
      close()
      return nil
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
      guard event.window is TaskbarPanel else { return event }
      if event.type == .leftMouseDown {
        dismissingClickNumber = event.eventNumber
      }
      close()
      return event
    default:
      return event
    }
  }
}

/// A borderless panel that can take keyboard focus without activating Taskbar.
final class StartMenuPanel: NSPanel {
  init() {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
    // Above the bar (.statusBar), like a menu.
    level = .popUpMenu
    collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    hidesOnDeactivate = false
    isMovable = false
    hasShadow = true
    isOpaque = false
    backgroundColor = .clear
    isReleasedWhenClosed = false
    animationBehavior = .none
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}
