import SwiftUI

/// Tray shield: whether the bar is currently keeping windows out from under it.
struct WorkAreaStatusView: View {
  let status: TrayStatus
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 2) {
        Image(systemName: symbolName)
          .foregroundStyle(color)
        if case .problems(let count) = status {
          Text("\(count)")
            .font(.system(size: 10, weight: .semibold))
            .monospacedDigit()
        }
      }
      .padding(.horizontal, 6)
      .padding(.vertical, 4)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(helpText)
    // Otherwise VoiceOver reads the raw symbol name, such as "checkmark.shield.fill".
    .accessibilityLabel("Window status")
    .accessibilityValue(helpText)
  }

  private var symbolName: String {
    switch status {
    case .ok: return "checkmark.shield.fill"
    case .problems: return "exclamationmark.shield.fill"
    case .notTrusted: return "xmark.shield.fill"
    case .paused, .disabled, .stopped: return "shield.slash"
    }
  }

  private var color: Color {
    switch status {
    case .ok: return .green
    case .problems: return .yellow
    case .notTrusted: return .red
    case .paused, .disabled, .stopped: return .secondary
    }
  }

  private var helpText: String {
    switch status {
    case .ok:
      return "Windows are kept above the taskbar."
    case .problems(let count):
      return "\(count) window(s) overlap the taskbar and cannot be adjusted. Click for details."
    case .notTrusted:
      return "Accessibility access is off: windows cannot be kept above the taskbar."
    case .paused:
      return "Window adjustment is paused."
    case .disabled:
      return "\"Keep windows above taskbar\" is off."
    case .stopped:
      return "Window management is not running."
    }
  }
}
