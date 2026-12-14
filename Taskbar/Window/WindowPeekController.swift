import AppKit
import CoreGraphics
import Foundation

/// Displays an Aero Peek-style click-through floating overlay of a window at its exact screen
/// frame when hovering its card in the taskbar preview strip, without altering real window focus
/// or z-order.
@MainActor
final class WindowPeekController {
  private static let fadeInDuration: TimeInterval = 0.12
  private static let backdropAlpha: CGFloat = 0.32

  /// Strictly above normal/floating/modal windows and strictly below the menu bar, Taskbar
  /// panels (`.statusBar`), and preview strip (`.popUpMenu`).
  private static let backdropLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 2)
  private static let peekWindowLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)

  private let apps: TaskbarAppsModel
  private let appState: AppState

  private var state = WindowPeekState()
  private var peekTimer: Timer?
  private var hideTimer: Timer?
  private var captureTask: Task<Void, Never>?
  private var captureGeneration: UInt64 = 0
  private var backdropPanels: [PeekOverlayPanel] = []
  private var peekPanel: PeekWindowPanel?

  init(apps: TaskbarAppsModel, appState: AppState) {
    self.apps = apps
    self.appState = appState
  }

  func hoverChanged(windowID: WindowID?, peekEnabled: Bool) {
    let canPeek = peekEnabled
      && ScreenRecordingPermission.isGranted
      && windowID.flatMap(resolveTarget(for:)) != nil
    let commands = state.hoverChanged(windowID: windowID, canPeek: canPeek)
    execute(commands)
  }

  func dismiss() {
    let commands = state.dismiss()
    execute(commands)
  }

  // MARK: Command execution

  private func execute(_ commands: [WindowPeekCommand]) {
    for command in commands {
      switch command {
      case .schedulePeek(let windowID, let delay):
        schedulePeekTimer(windowID: windowID, delay: delay)
      case .cancelPeek:
        cancelPeekTimer()
      case .scheduleHide(let delay):
        scheduleHideTimer(delay: delay)
      case .cancelHide:
        cancelHideTimer()
      case .showPeek(let windowID):
        startPeekCapture(for: windowID)
      case .hidePeek:
        hideOverlay()
      }
    }
  }

  // MARK: Timers

  private func schedulePeekTimer(windowID: WindowID, delay: TimeInterval) {
    cancelPeekTimer()
    peekTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.peekTimer = nil
        let canPeek = ScreenRecordingPermission.isGranted && self.resolveTarget(for: windowID) != nil
        let commands = self.state.peekTimerFired(windowID: windowID, canPeek: canPeek)
        self.execute(commands)
      }
    }
  }

  private func cancelPeekTimer() {
    peekTimer?.invalidate()
    peekTimer = nil
  }

  private func scheduleHideTimer(delay: TimeInterval) {
    cancelHideTimer()
    hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.hideTimer = nil
        let commands = self.state.hideTimerFired()
        self.execute(commands)
      }
    }
  }

  private func cancelHideTimer() {
    hideTimer?.invalidate()
    hideTimer = nil
  }

  // MARK: Capture & overlay presentation

  private struct PeekTarget {
    let window: TaskbarWindow
    let frameAX: CGRect
    let frameAppKit: CGRect
    let scale: CGFloat
  }

  private func resolveTarget(for windowID: WindowID) -> PeekTarget? {
    guard
      let diagnostic = appState.snapshot.windows.first(where: { $0.id == windowID }),
      !diagnostic.isMinimized,
      let frameAX = diagnostic.frameAX,
      let frameAppKit = diagnostic.frameAppKit,
      frameAppKit.width > 1,
      frameAppKit.height > 1
    else { return nil }

    let window = apps.windowsByPID[diagnostic.pid]?.first { $0.id == windowID }
      ?? TaskbarWindow(
        id: diagnostic.id,
        pid: diagnostic.pid,
        cgWindowID: diagnostic.cgWindowID,
        title: diagnostic.title,
        isMinimized: diagnostic.isMinimized,
        canMinimize: diagnostic.canMinimize,
        canClose: diagnostic.canClose
      )

    let screen = diagnostic.displayID.flatMap { displayID in
      NSScreen.screens.first { ScreenManager.displayID(of: $0) == displayID }
    } ?? NSScreen.main
    let scale = screen?.backingScaleFactor ?? 2

    return PeekTarget(window: window, frameAX: frameAX, frameAppKit: frameAppKit, scale: scale)
  }

  private func startPeekCapture(for windowID: WindowID) {
    captureTask?.cancel()
    captureTask = nil

    guard let target = resolveTarget(for: windowID) else {
      dismiss()
      return
    }

    captureGeneration &+= 1
    let generation = captureGeneration

    captureTask = Task { [weak self] in
      let cgImage = await WindowThumbnailService.capturePeekImage(
        for: target.window,
        frameAX: target.frameAX,
        scale: target.scale
      )
      guard !Task.isCancelled, let self, self.captureGeneration == generation else { return }
      guard self.state.activeWindowID == windowID else { return }
      guard let cgImage else {
        self.hideOverlay()
        return
      }
      let image = NSImage(cgImage: cgImage, size: target.frameAppKit.size)
      self.presentOverlay(image: image, frame: target.frameAppKit)
    }
  }

  private func presentOverlay(image: NSImage, frame: NSRect) {
    let wasShowing = peekPanel?.isVisible == true
    showBackdrops(animate: !wasShowing)

    let panel = peekPanel ?? PeekWindowPanel(level: Self.peekWindowLevel)
    peekPanel = panel
    panel.imageView.image = image
    panel.setFrame(frame, display: true)

    if !wasShowing {
      panel.alphaValue = 0
      panel.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { context in
        context.duration = Self.fadeInDuration
        panel.animator().alphaValue = 1
      }
    } else {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
    DispatchQueue.main.async { panel.invalidateShadow() }
  }

  private func showBackdrops(animate: Bool) {
    let screens = NSScreen.screens
    if backdropPanels.count != screens.count {
      for panel in backdropPanels {
        panel.orderOut(nil)
      }
      backdropPanels = screens.map { _ in
        let panel = PeekOverlayPanel(level: Self.backdropLevel)
        panel.backgroundColor = NSColor.black.withAlphaComponent(Self.backdropAlpha)
        return panel
      }
    }

    for (panel, screen) in zip(backdropPanels, screens) {
      if panel.frame != screen.frame {
        panel.setFrame(screen.frame, display: false)
      }
      if animate {
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
          context.duration = Self.fadeInDuration
          panel.animator().alphaValue = 1
        }
      } else {
        panel.alphaValue = 1
        panel.orderFrontRegardless()
      }
    }
  }

  private func hideOverlay() {
    cancelPeekTimer()
    cancelHideTimer()
    captureTask?.cancel()
    captureTask = nil

    if let peekPanel {
      peekPanel.orderOut(nil)
      // Release the full-size transient bitmap immediately when peek ends.
      peekPanel.imageView.image = nil
    }
    for panel in backdropPanels {
      panel.orderOut(nil)
    }
  }
}

/// Click-through, borderless, non-activating panel used for the Aero Peek dim backdrop.
private final class PeekOverlayPanel: NSPanel {
  init(level: NSWindow.Level) {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
    self.level = level
    collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    hidesOnDeactivate = false
    isMovable = false
    hasShadow = false
    isOpaque = false
    backgroundColor = .clear
    ignoresMouseEvents = true
    isReleasedWhenClosed = false
    animationBehavior = .none
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// Click-through, borderless, non-activating panel that renders the peeked window screenshot at
/// its exact screen frame.
private final class PeekWindowPanel: NSPanel {
  let imageView = NSImageView()

  init(level: NSWindow.Level) {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
    self.level = level
    collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    hidesOnDeactivate = false
    isMovable = false
    hasShadow = true
    isOpaque = false
    backgroundColor = .clear
    ignoresMouseEvents = true
    isReleasedWhenClosed = false
    animationBehavior = .none

    imageView.imageScaling = .scaleAxesIndependently
    imageView.imageAlignment = .alignCenter
    contentView = imageView
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}
