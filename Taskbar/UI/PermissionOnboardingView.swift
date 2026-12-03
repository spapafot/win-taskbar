import SwiftUI

struct PermissionOnboardingView: View {
  let permissionManager: AccessibilityPermissionManager
  let actions: TaskbarActions

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Accessibility access needed", systemImage: "hand.raised.fill")
        .font(.title2.bold())

      Text(
        "Taskbar keeps other apps' windows above the bar. To do that it reads each window's role, "
          + "title, position and size, and moves or resizes windows that would go under the bar, "
          + "through the macOS Accessibility API. It does not record the screen or keystrokes and "
          + "sends nothing over the network."
      )

      Text(
        "Without this access the bar still shows, but it cannot stop windows from going under "
          + "it. The tray shows a red shield until access is granted."
      )
      .foregroundStyle(.secondary)

      HStack {
        Button("Request Access", action: actions.requestAccessibility)
          .buttonStyle(.borderedProminent)
        Button("Open Accessibility Settings", action: actions.openAccessibilitySettings)
      }

      Text(
        permissionManager.isTrusted
          ? "Access granted."
          : "Waiting for access. This window updates on its own."
      )
      .font(.callout)
      .foregroundStyle(permissionManager.isTrusted ? Color.green : Color.secondary)

      Text(
        "If Taskbar is already listed and switched on but this still waits, remove it with the "
          + "minus button and add it again. Rebuilt copies can leave a stale entry."
      )
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .padding(24)
    .frame(width: 540, alignment: .leading)
  }
}
