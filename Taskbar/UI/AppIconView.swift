import SwiftUI

/// One app button: the icon, a Windows 11-style pill (short when running, long and accented when
/// active) and the context menu.
struct AppIconView: View {
  private static let runningPillWidth: Double = 6
  private static let activePillWidth: Double = 16
  private static let pillHeight: Double = 3

  let item: TaskbarItem
  let icon: NSImage
  let metrics: TaskbarMetrics
  let apps: TaskbarAppsModel

  @State private var isHovered = false

  var body: some View {
    // A tap gesture rather than a Button: Button's mouse tracking competes with `.onDrag`.
    Image(nsImage: icon)
      .resizable()
      .interpolation(.high)
      .frame(width: metrics.iconSize, height: metrics.iconSize)
      .opacity(item.isLaunching ? 0.5 : 1)
      .frame(width: metrics.buttonWidth, height: metrics.buttonHeight)
      .background(RoundedRectangle(cornerRadius: 4).fill(backgroundFill))
      .overlay(alignment: .bottom) { indicator }
      .contentShape(Rectangle())
      .onTapGesture { apps.click(item) }
      .onHover { isHovered = $0 }
      .help(item.name)
      .contextMenu { menu }
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(item.name)
      .accessibilityValue(stateDescription)
      .accessibilityAction { apps.click(item) }
  }

  private var indicator: some View {
    Capsule()
      .fill(item.isActive ? Color.windowsBlue : Color.secondary)
      .frame(
        width: item.isActive ? Self.activePillWidth : Self.runningPillWidth,
        height: Self.pillHeight
      )
      .opacity(item.isRunning ? 1 : 0)
      .padding(.bottom, 1)
      .animation(.easeOut(duration: 0.15), value: item.isActive)
  }

  private var backgroundFill: Color {
    switch (item.isActive, isHovered) {
    case (true, true): return Color.primary.opacity(0.14)
    case (true, false): return Color.primary.opacity(0.10)
    case (false, true): return Color.primary.opacity(0.07)
    case (false, false): return Color.clear
    }
  }

  private func menuTitle(for window: TaskbarWindow) -> String {
    let title = window.displayTitle(appName: item.name)
    return window.isMinimized ? "\(title) (minimized)" : title
  }

  private var keepsWindowsAboveTaskbar: Binding<Bool> {
    Binding(
      get: { apps.keepsWindowsAboveTaskbar(item) },
      set: { apps.setKeepsWindowsAboveTaskbar($0, for: item) }
    )
  }

  private var stateDescription: String {
    if item.isLaunching { return "Launching" }
    if item.isActive { return "Active" }
    return item.isRunning ? "Running" : "Not running"
  }

  /// Windows first, like the Dock menu. Actions a window does not offer are shown disabled.
  @ViewBuilder private var menu: some View {
    let windows = apps.windows(for: item)
    if !windows.isEmpty {
      ForEach(windows) { window in
        Menu(menuTitle(for: window)) {
          Button("Show") { apps.focus(window, of: item) }
          if window.isMinimized {
            Button("Restore") { apps.restore(window) }
              .disabled(!window.canMinimize)
          } else {
            Button("Minimize") { apps.minimize(window) }
              .disabled(!window.canMinimize)
          }
          Button("Close") { apps.close(window) }
            .disabled(!window.canClose)
        }
      }
      Divider()
    }
    Button(item.isPinned ? "Unpin from Taskbar" : "Pin to Taskbar") { apps.togglePin(item) }
      .disabled(item.url == nil)
    Button("Show in Finder") { apps.showInFinder(item) }
      .disabled(item.url == nil)
    if item.bundleIdentifier != nil {
      Toggle("Keep Windows Above Taskbar", isOn: keepsWindowsAboveTaskbar)
    }
    if item.isRunning {
      Divider()
      Button("Hide") { apps.hide(item) }
      Button("Quit") { apps.quit(item) }
    }
  }
}
