import AppKit
import SwiftUI

struct SettingsView: View {
  @Bindable var settings: TaskbarSettings
  @State private var isScreenRecordingGranted = ScreenRecordingPermission.isGranted

  var body: some View {
    Form {
      Section("Work area") {
        Toggle("Keep windows above taskbar", isOn: $settings.keepWindowsAboveTaskbar)
        Toggle("Pause window adjustment", isOn: $settings.isPaused)
        Text(
          "Turning \"Keep windows above taskbar\" off puts back windows Taskbar moved, "
            + "unless they were moved since. Pause lasts until Taskbar quits."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Section("Size") {
        LabeledContent("Bar height: \(Int(settings.barHeight)) pt") {
          Slider(value: $settings.barHeight, in: TaskbarSettings.barHeightRange, step: 2)
        }
        LabeledContent("Icon size: \(Int(settings.iconSize)) pt") {
          Slider(value: $settings.iconSize, in: TaskbarSettings.iconSizeRange, step: 2)
        }
      }

      Section("Window previews") {
        Toggle("Show window previews on hover", isOn: $settings.showWindowPreviews)
        Toggle("Peek window when hovering a preview", isOn: $settings.peekWindowOnPreviewHover)
        LabeledContent("Live window thumbnails") {
          if isScreenRecordingGranted {
            Text("Enabled")
              .foregroundStyle(.secondary)
          } else {
            HStack(spacing: 8) {
              Button("Enable…") {
                isScreenRecordingGranted = ScreenRecordingPermission.requestAccess()
                if !isScreenRecordingGranted {
                  ScreenRecordingPermission.openSystemSettings()
                }
              }
              Button("Open Settings") {
                ScreenRecordingPermission.openSystemSettings()
              }
            }
          }
        }
        Text(
          "Live thumbnails and window peek are optional and use macOS Screen Recording permission. "
            + "Without it, hover previews still show app icons, window titles and close buttons. "
            + "After granting Screen Recording for the first time, quit and reopen Taskbar."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Section("macOS Dock") {
        Toggle("Hide the macOS Dock", isOn: $settings.hidesSystemDock)
        Text(
          "Sets the Dock to auto-hide with a delay so long it never appears, then restarts it. "
            + "Your own Dock settings come back when this is off or Taskbar quits. "
            + "Cmd-Option-D shows the Dock at any time."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Section("Apps excluded from window management") {
        if settings.excludedBundleIDs.isEmpty {
          Text("None").foregroundStyle(.secondary)
        }
        ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
          HStack {
            Text(bundleID)
            Spacer()
            Button("Remove") {
              settings.excludedBundleIDs.removeAll { $0 == bundleID }
            }
          }
        }
        Menu("Add Running App") {
          ForEach(addableApps, id: \.bundleID) { app in
            Button(app.name) { settings.excludedBundleIDs.append(app.bundleID) }
          }
        }
        .disabled(addableApps.isEmpty)
      }
    }
    .formStyle(.grouped)
    .frame(minWidth: 460, minHeight: 420)
    .onAppear {
      isScreenRecordingGranted = ScreenRecordingPermission.isGranted
    }
  }

  private var addableApps: [(bundleID: String, name: String)] {
    let excluded = Set(settings.excludedBundleIDs)
    let ownBundleID = Bundle.main.bundleIdentifier
    let apps = NSWorkspace.shared.runningApplications.compactMap { app -> (String, String)? in
      guard app.activationPolicy == .regular,
        let bundleID = app.bundleIdentifier,
        bundleID != ownBundleID,
        !excluded.contains(bundleID)
      else { return nil }
      return (bundleID, app.localizedName ?? bundleID)
    }
    return apps
      .map { (bundleID: $0.0, name: $0.1) }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }
}
