import AppKit
import SwiftUI
import os

/// Owns one bar panel per display (keyed by display id, so there are never duplicates) and the
/// reserved area each one defines. The panel's actual frame is the source of truth for the strip.
@MainActor
final class TaskbarWindowController {
  private let makeRootView: () -> TaskbarView
  private var panels: [CGDirectDisplayID: TaskbarPanel] = [:]
  private(set) var reservedAreas: [CGDirectDisplayID: ReservedArea] = [:]
  /// Displays showing a full-screen window. Their panel is hidden but keeps its frame, so the
  /// reserved strip stays in force for the normal windows behind the full-screen Space.
  private var fullScreenDisplayIDs: Set<CGDirectDisplayID> = []

  init(makeRootView: @escaping () -> TaskbarView) {
    self.makeRootView = makeRootView
  }

  /// Creates, moves or removes panels so every display has one bar. Runs again whenever displays
  /// are added, removed or rearranged.
  func layout(barHeight: CGFloat) {
    guard let primary = ScreenManager.primaryScreen else {
      removeAll()
      return
    }
    let primaryHeight = primary.frame.height
    let targetScreens = NSScreen.screens
    let targetIDs = Set(targetScreens.compactMap(ScreenManager.displayID(of:)))

    for (displayID, panel) in panels where !targetIDs.contains(displayID) {
      panel.orderOut(nil)
      panels[displayID] = nil
      reservedAreas[displayID] = nil
    }

    for screen in targetScreens {
      guard let displayID = ScreenManager.displayID(of: screen) else { continue }
      let descriptor = DisplayDescriptor(
        displayID: displayID,
        frame: screen.frame,
        visibleFrame: screen.visibleFrame
      )
      let barFrame = DisplayGeometry.barFrame(for: descriptor, barHeight: barHeight)
      let panel = panels[displayID] ?? makePanel()
      panels[displayID] = panel
      if panel.frame != barFrame {
        panel.setFrame(barFrame, display: true)
      }
      updateVisibility(of: panel, on: displayID)

      let reserved = DisplayGeometry.reservedArea(
        displayID: displayID,
        visibleFrame: screen.visibleFrame,
        actualBarFrame: panel.frame,
        primaryScreenHeight: primaryHeight
      )
      reservedAreas[displayID] = reserved
      let message = "Display \(displayID): frame \(screen.frame), visible \(screen.visibleFrame), "
        + "bar \(panel.frame), usable AX \(reserved.usableFrameAX)"
      Log.geometry.info("\(message, privacy: .public)")
    }
  }

  func removeAll() {
    for panel in panels.values {
      panel.orderOut(nil)
    }
    panels.removeAll()
    reservedAreas.removeAll()
  }

  /// Hides the bar on displays that show a full-screen window and shows it everywhere else.
  /// Returns true when the set of full-screen displays changed.
  @discardableResult
  func setFullScreenDisplays(_ displayIDs: Set<CGDirectDisplayID>) -> Bool {
    guard displayIDs != fullScreenDisplayIDs else { return false }
    fullScreenDisplayIDs = displayIDs
    for (displayID, panel) in panels {
      updateVisibility(of: panel, on: displayID)
    }
    return true
  }

  private func updateVisibility(of panel: TaskbarPanel, on displayID: CGDirectDisplayID) {
    let shouldShow = !fullScreenDisplayIDs.contains(displayID)
    if shouldShow {
      panel.orderFrontRegardless()
    } else {
      panel.orderOut(nil)
    }
    let state = shouldShow ? "shown" : "hidden for a full-screen window"
    Log.geometry.info("Bar on display \(displayID) \(state, privacy: .public)")
  }

  private func makePanel() -> TaskbarPanel {
    let panel = TaskbarPanel()

    // TaskbarView paints the bar's solid Windows background itself.
    let container = ArrowCursorView()
    let hostingView = FirstMouseHostingView(rootView: makeRootView())
    // The panel's size comes from the display, never from the SwiftUI content.
    hostingView.sizingOptions = []
    hostingView.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(hostingView)
    NSLayoutConstraint.activate([
      hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      hostingView.topAnchor.constraint(equalTo: container.topAnchor),
      hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    panel.contentView = container
    return panel
  }
}
