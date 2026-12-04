import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A panel that opens above the bar from one of its buttons, such as the Start menu and the
/// calendar, and closes again by itself.
///
/// The panel takes keyboard focus without activating Taskbar, so the app in front stays active,
/// like Spotlight. It closes on Escape, when it loses keyboard focus (another flyout opened),
/// and on any click outside it, including on the bar.
@MainActor
final class FlyoutController: NSObject, NSWindowDelegate {
  /// The end of the bar the flyout lines up with.
  enum Edge {
    case leading
    case trailing
  }

  /// Space between the flyout and the bar, and between the flyout and the screen edges.
  private static let margin: CGFloat = 12

  private let preferredSize: CGSize
  private let edge: Edge
  private let onWillShow: () -> Void
  private let makeContentView: () -> NSView
  private var panel: FlyoutPanel?
  private var eventMonitors: [Any] = []
  /// The click on the bar that closed the flyout. Its mouse-up reaches the opening button's
  /// action, which must not open the flyout again. Matching mouse-down and mouse-up events
  /// share the event number.
  private var dismissingClickNumber: Int?

  /// `makeContentView` runs on every open, so the flyout starts fresh each time, as on
  /// Windows: Start's scroll position and search, the calendar's month.
  init(
    preferredSize: CGSize,
    edge: Edge,
    onWillShow: @escaping () -> Void = {},
    makeContentView: @escaping () -> NSView
  ) {
    self.preferredSize = preferredSize
    self.edge = edge
    self.onWillShow = onWillShow
    self.makeContentView = makeContentView
    super.init()
  }

  /// SwiftUI content for a flyout. The panel's size comes from the screen, never from the
  /// content.
  static func contentView<Content: View>(_ rootView: Content) -> NSView {
    let hostingView = NSHostingView(rootView: rootView)
    hostingView.sizingOptions = []
    return hostingView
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
    guard let panel else { return }
    // Cleared first: ordering out a key panel resigns key, which calls close() again.
    self.panel = nil
    panel.orderOut(nil)
  }

  // MARK: Showing

  private func show(above bar: NSWindow) {
    guard let screen = bar.screen ?? NSScreen.main else { return }
    onWillShow()

    // A new panel on every open, released on close. SwiftUI focused Start's search field only
    // in a panel showing content for the first time; in a reused panel the field stayed
    // unfocused and typing went nowhere, even with the new content made first responder.
    let panel = makePanel()
    self.panel = panel
    panel.contentView = makeContentView()
    panel.setFrame(frame(above: bar.frame, on: screen), display: false)
    panel.makeKeyAndOrderFront(nil)
    // The shadow follows the rounded corners only once the content has been drawn.
    DispatchQueue.main.async { panel.invalidateShadow() }
    installEventMonitors()
  }

  /// Anchored at the bar's left or right end, like Windows 11's Start and calendar, and never
  /// taller than the space between the bar and the menu bar.
  private func frame(above barFrame: NSRect, on screen: NSScreen) -> NSRect {
    let bottom = barFrame.maxY + Self.margin
    let top = screen.visibleFrame.maxY - Self.margin
    let height = max(min(preferredSize.height, top - bottom), 0)
    let width = min(preferredSize.width, barFrame.width - 2 * Self.margin)
    let x: CGFloat
    switch edge {
    case .leading: x = barFrame.minX + Self.margin
    case .trailing: x = barFrame.maxX - Self.margin - width
    }
    return NSRect(x: x, y: bottom, width: width, height: height)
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

  private func makePanel() -> FlyoutPanel {
    let panel = FlyoutPanel()
    panel.delegate = self
    return panel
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

  /// Escape closes the flyout; so does a click on a bar, which never takes keyboard focus and
  /// so would not close it otherwise. Clicks in menus opened from the panel pass through.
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
final class FlyoutPanel: NSPanel {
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
    appearance = TaskbarPanel.barAppearance
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}
