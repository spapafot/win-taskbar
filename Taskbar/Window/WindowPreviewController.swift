import AppKit
import SwiftUI
import os

/// Screen location of a taskbar app icon and the bar panel hosting it.
struct TaskbarIconAnchor {
  let iconFrame: NSRect
  let barFrame: NSRect
  let screen: NSScreen
}

/// Manages the non-activating hover/click window preview panel above the taskbar.
@MainActor
final class WindowPreviewController {
  private let apps: TaskbarAppsModel
  private let settings: TaskbarSettings
  private let appState: AppState
  private let thumbnailService: WindowThumbnailService
  private let peekController: WindowPeekController
  private let canShowHoverPreview: () -> Bool

  private var state = WindowPreviewHoverState()
  private var anchorsByItemID: [String: TaskbarIconAnchor] = [:]
  private var panel: WindowPreviewPanel?
  private var currentLayout: WindowPreviewGeometry.Layout?
  private var hoveredWindowID: WindowID?
  private var showTimer: Timer?
  private var hideTimer: Timer?
  private var eventMonitors: [Any] = []
  private var isDraggingPinnedItem = false

  /// A click on the taskbar icon that closed the preview on mouse-down must not immediately
  /// re-open the same item's preview when SwiftUI's tap gesture runs on mouse-up.
  private var dismissingClickNumber: Int?
  private var dismissedItemID: String?

  init(
    apps: TaskbarAppsModel,
    settings: TaskbarSettings,
    appState: AppState,
    thumbnailService: WindowThumbnailService,
    canShowHoverPreview: @escaping () -> Bool
  ) {
    self.apps = apps
    self.settings = settings
    self.appState = appState
    self.thumbnailService = thumbnailService
    self.peekController = WindowPeekController(apps: apps, appState: appState)
    self.canShowHoverPreview = canShowHoverPreview
  }

  var isShown: Bool { panel?.isVisible == true }

  // MARK: Icon events

  func hoverEntered(item: TaskbarItem, anchor: TaskbarIconAnchor?) {
    if let anchor {
      anchorsByItemID[item.id] = anchor
    }
    guard !isDraggingPinnedItem, canShowHoverPreview() else { return }
    let hasWindows = !apps.windows(for: item).isEmpty
    let commands = state.iconHoverEntered(
      itemID: item.id,
      hasWindows: hasWindows,
      hoverEnabled: settings.showWindowPreviews
    )
    execute(commands)
  }

  func hoverExited(item: TaskbarItem) {
    let commands = state.iconHoverExited(itemID: item.id)
    execute(commands)
  }

  /// Handles clicking an app icon with 2+ windows (toggles the preview panel immediately).
  func toggle(for item: TaskbarItem, anchor: TaskbarIconAnchor?) {
    if let anchor {
      anchorsByItemID[item.id] = anchor
    }
    let event = NSApp.currentEvent
    let closedSameItemByThisClick = event?.type == .leftMouseUp
      && event?.eventNumber == dismissingClickNumber
      && dismissedItemID == item.id
    dismissingClickNumber = nil
    dismissedItemID = nil
    if closedSameItemByThisClick {
      return
    }
    let count = apps.windows(for: item).count
    let commands = state.iconClicked(itemID: item.id, windowCount: count)
    execute(commands)
  }

  func setDraggingPinnedItem(_ isDragging: Bool) {
    isDraggingPinnedItem = isDragging
    if isDragging {
      dismiss()
    }
  }

  func dismiss() {
    let commands = state.dismiss()
    execute(commands)
  }

  /// Called when the work-area snapshot changes so open previews drop closed windows, resize
  /// cleanly, or close once the last window disappears.
  func handleWindowsUpdated() {
    guard let itemID = state.visibleItemID else { return }
    guard let item = apps.items.first(where: { $0.id == itemID }) else {
      dismiss()
      return
    }
    let windows = apps.windows(for: item)
    let commands = state.windowsChanged(for: itemID, windowCount: windows.count)
    if !commands.isEmpty {
      execute(commands)
      return
    }
    updatePanelFrameAndContent(for: item, windows: windows)
  }

  func refreshLayoutForSettingsChange() {
    if !settings.peekWindowOnPreviewHover {
      peekController.dismiss()
    }
    guard let itemID = state.visibleItemID,
      let item = apps.items.first(where: { $0.id == itemID })
    else { return }
    let windows = apps.windows(for: item)
    guard !windows.isEmpty else {
      dismiss()
      return
    }
    updatePanelFrameAndContent(for: item, windows: windows)
  }

  // MARK: Command execution

  private func execute(_ commands: [WindowPreviewCommand]) {
    for command in commands {
      switch command {
      case .scheduleShow(let itemID, let delay):
        scheduleShowTimer(itemID: itemID, delay: delay)
      case .cancelShow:
        cancelShowTimer()
      case .scheduleHide(let delay):
        scheduleHideTimer(delay: delay)
      case .cancelHide:
        cancelHideTimer()
      case .show(let itemID):
        showPreview(forItemID: itemID)
      case .hide:
        hidePanel()
      }
    }
  }

  // MARK: Timers

  private func scheduleShowTimer(itemID: String, delay: TimeInterval) {
    cancelShowTimer()
    showTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.showTimer = nil
        guard !self.isDraggingPinnedItem, self.canShowHoverPreview() else {
          self.dismiss()
          return
        }
        let hasWindows = self.apps.items.first { $0.id == itemID }
          .map { !self.apps.windows(for: $0).isEmpty } ?? false
        let commands = self.state.showTimerFired(itemID: itemID, hasWindows: hasWindows)
        self.execute(commands)
      }
    }
  }

  private func cancelShowTimer() {
    showTimer?.invalidate()
    showTimer = nil
  }

  private func scheduleHideTimer(delay: TimeInterval) {
    cancelHideTimer()
    hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.hideTimer = nil
        let commands = self.state.hideTimerFired(
          pointerInsideKeepZone: self.isPointerInsideKeepZone()
        )
        self.execute(commands)
      }
    }
  }

  private func cancelHideTimer() {
    hideTimer?.invalidate()
    hideTimer = nil
  }

  private func isPointerInsideKeepZone() -> Bool {
    guard let panel, panel.isVisible else { return false }
    let pointer = NSEvent.mouseLocation
    if panel.frame.contains(pointer) {
      return true
    }
    guard let itemID = state.visibleItemID, let anchor = anchorsByItemID[itemID] else {
      return false
    }
    if anchor.iconFrame.contains(pointer) {
      return true
    }
    let bridge = WindowPreviewGeometry.bridgeRect(
      anchorRect: anchor.iconFrame,
      barFrame: anchor.barFrame,
      panelFrame: panel.frame
    )
    return bridge.contains(pointer)
  }

  // MARK: Panel presentation

  private func showPreview(forItemID itemID: String) {
    peekController.dismiss()
    hoveredWindowID = nil
    guard let item = apps.items.first(where: { $0.id == itemID }) else {
      dismiss()
      return
    }
    let windows = apps.windows(for: item)
    guard !windows.isEmpty else {
      dismiss()
      return
    }
    updatePanelFrameAndContent(for: item, windows: windows)
    installEventMonitors()

    let scale = resolveAnchor(for: itemID)?.screen.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    let framesByID = Dictionary(
      uniqueKeysWithValues: appState.snapshot.windows.compactMap { diagnostic -> (WindowID, CGRect)? in
        guard let frame = diagnostic.frameAX else { return nil }
        return (diagnostic.id, frame)
      }
    )
    thumbnailService.refreshThumbnails(for: windows, framesByID: framesByID, scale: scale)
  }

  private func updatePanelFrameAndContent(for item: TaskbarItem, windows: [TaskbarWindow]) {
    guard let anchor = resolveAnchor(for: item.id) else {
      hidePanel()
      return
    }

    let showsFooter = !ScreenRecordingPermission.isGranted && !settings.dismissedThumbnailPrompt
    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor.iconFrame,
      barFrame: anchor.barFrame,
      screenVisibleFrame: anchor.screen.visibleFrame,
      windowCount: windows.count,
      showsPermissionFooter: showsFooter
    )
    currentLayout = layout

    let rootView = WindowPreviewStripView(
      itemID: item.id,
      apps: apps,
      settings: settings,
      thumbnailService: thumbnailService,
      needsHorizontalScroll: layout.needsHorizontalScroll,
      showsPermissionFooter: showsFooter,
      onSelectWindow: { [weak self] window, currentItem in
        self?.dismiss()
        self?.apps.focus(window, of: currentItem)
      },
      onCloseWindow: { [weak self] window in
        self?.peekController.dismiss()
        self?.apps.close(window)
      },
      onHoverWindow: { [weak self] windowID, hovered in
        self?.handleCardHover(windowID: windowID, hovered: hovered)
      },
      onRequestThumbnails: { [weak self] in
        self?.dismiss()
        if !ScreenRecordingPermission.requestAccess() {
          ScreenRecordingPermission.openSystemSettings()
        }
      },
      onDismissThumbnailPrompt: { [weak self] in
        self?.settings.dismissedThumbnailPrompt = true
        self?.refreshLayoutForSettingsChange()
      }
    )

    let targetPanel = panel ?? makePanel()
    panel = targetPanel

    if let container = targetPanel.contentView as? PreviewPanelContainerView {
      container.updateRootView(rootView)
    } else {
      let container = PreviewPanelContainerView(
        rootView: rootView,
        onHoverChanged: { [weak self] inside in
          guard let self else { return }
          if !inside {
            self.hoveredWindowID = nil
            self.peekController.hoverChanged(
              windowID: nil,
              peekEnabled: self.settings.peekWindowOnPreviewHover
            )
          }
          let commands = inside ? self.state.panelHoverEntered() : self.state.panelHoverExited()
          self.execute(commands)
        }
      )
      targetPanel.contentView = container
    }

    let wasVisible = targetPanel.isVisible
    if targetPanel.frame != layout.frame {
      targetPanel.setFrame(layout.frame, display: wasVisible)
    }
    if !wasVisible {
      targetPanel.orderFrontRegardless()
    }
    DispatchQueue.main.async { targetPanel.invalidateShadow() }
  }

  private func handleCardHover(windowID: WindowID, hovered: Bool) {
    if hovered {
      hoveredWindowID = windowID
    } else if hoveredWindowID == windowID {
      hoveredWindowID = nil
    }
    peekController.hoverChanged(
      windowID: hoveredWindowID,
      peekEnabled: settings.peekWindowOnPreviewHover
    )
  }

  private func hidePanel() {
    cancelShowTimer()
    cancelHideTimer()
    removeEventMonitors()
    thumbnailService.cancelCapture()
    peekController.dismiss()
    currentLayout = nil
    hoveredWindowID = nil
    guard let panel else { return }
    self.panel = nil
    panel.orderOut(nil)
  }

  private func makePanel() -> WindowPreviewPanel {
    WindowPreviewPanel()
  }

  /// Resolves the anchor for `itemID`, falling back to the bar on the screen containing the
  /// pointer if invoked without a recent hover anchor (e.g. via Accessibility action).
  private func resolveAnchor(for itemID: String) -> TaskbarIconAnchor? {
    if let anchor = anchorsByItemID[itemID] {
      return anchor
    }
    let pointer = NSEvent.mouseLocation
    let bars = NSApp.windows.compactMap { $0 as? TaskbarPanel }.filter(\.isVisible)
    guard let bar = bars.first(where: { $0.screen?.frame.contains(pointer) == true }) ?? bars.first,
      let screen = bar.screen ?? NSScreen.main
    else { return nil }
    let syntheticIcon = NSRect(x: pointer.x - 24, y: bar.frame.minY, width: 48, height: bar.frame.height)
    return TaskbarIconAnchor(iconFrame: syntheticIcon, barFrame: bar.frame, screen: screen)
  }

  // MARK: Dismissal event monitors

  private func installEventMonitors() {
    guard eventMonitors.isEmpty else { return }
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
      self?.dismiss()
    }) {
      eventMonitors.append(monitor)
    }
    if let monitor = NSEvent.addLocalMonitorForEvents(
      matching: clicks,
      handler: { [weak self] event in self?.handleLocalClick(event) ?? event }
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

  private func handleLocalClick(_ event: NSEvent) -> NSEvent? {
    // Clicks inside the preview panel itself are handled by the preview cards; middle-click closes
    // the hovered window card, just like Windows 11.
    if event.window === panel {
      if event.type == .otherMouseDown, event.buttonNumber == 2,
        let windowID = hoveredWindowID,
        let itemID = state.visibleItemID,
        let item = apps.items.first(where: { $0.id == itemID }),
        let window = apps.windows(for: item).first(where: { $0.id == windowID }),
        window.canClose
      {
        peekController.dismiss()
        apps.close(window)
        return nil
      }
      return event
    }
    if event.window is TaskbarPanel, event.type == .leftMouseDown {
      dismissingClickNumber = event.eventNumber
      dismissedItemID = state.visibleItemID
    }
    dismiss()
    return event
  }
}

/// Borderless, non-activating, non-key panel for hover window previews. Never takes focus from
/// the user's frontmost window.
private final class WindowPreviewPanel: NSPanel {
  init() {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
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

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Wraps the preview SwiftUI content with arrow-cursor handling, first-mouse click support, and
/// reliable enter/exit hover tracking even while another app is active.
private final class PreviewPanelContainerView: NSView {
  private let hostingView: FirstMouseHostingView<WindowPreviewStripView>
  private let onHoverChanged: (Bool) -> Void

  init(rootView: WindowPreviewStripView, onHoverChanged: @escaping (Bool) -> Void) {
    self.hostingView = FirstMouseHostingView(rootView: rootView)
    self.onHoverChanged = onHoverChanged
    super.init(frame: .zero)

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    let cursorView = ArrowCursorView()
    cursorView.translatesAutoresizingMaskIntoConstraints = false
    hostingView.sizingOptions = []
    hostingView.translatesAutoresizingMaskIntoConstraints = false
    cursorView.addSubview(hostingView)
    addSubview(cursorView)

    NSLayoutConstraint.activate([
      cursorView.leadingAnchor.constraint(equalTo: leadingAnchor),
      cursorView.trailingAnchor.constraint(equalTo: trailingAnchor),
      cursorView.topAnchor.constraint(equalTo: topAnchor),
      cursorView.bottomAnchor.constraint(equalTo: bottomAnchor),
      hostingView.leadingAnchor.constraint(equalTo: cursorView.leadingAnchor),
      hostingView.trailingAnchor.constraint(equalTo: cursorView.trailingAnchor),
      hostingView.topAnchor.constraint(equalTo: cursorView.topAnchor),
      hostingView.bottomAnchor.constraint(equalTo: cursorView.bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("PreviewPanelContainerView is created in code only")
  }

  func updateRootView(_ rootView: WindowPreviewStripView) {
    hostingView.rootView = rootView
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    onHoverChanged(true)
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    onHoverChanged(false)
  }
}
