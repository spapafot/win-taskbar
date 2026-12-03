import SwiftUI

/// Every detected window with its frames, target display, overlap, settable flags and status.
struct DiagnosticsView: View {
  let appState: AppState
  let settings: TaskbarSettings
  let actions: TaskbarActions

  @State private var showsProblemsOnly = false

  private var rows: [WindowDiagnostic] {
    showsProblemsOnly ? appState.problemWindows : appState.snapshot.windows
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      header
      if !appState.snapshot.appIssues.isEmpty {
        appIssues
      }
      table
    }
    .padding()
    .frame(minWidth: 900, minHeight: 360)
  }

  private var header: some View {
    HStack(alignment: .firstTextBaseline, spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Engine: \(appState.snapshot.engineState.rawValue)").font(.headline)
        Text(summary).font(.subheadline).foregroundStyle(.secondary)
        if !appState.isAccessibilityTrusted {
          Text("Accessibility access is off. Windows cannot be managed.")
            .foregroundStyle(.red)
        }
        if !appState.isCoordinateConversionVerified {
          Text("Coordinate conversion mismatch on a display. See Console (category geometry).")
            .foregroundStyle(.red)
        }
      }
      Spacer()
      Toggle("Problems only", isOn: $showsProblemsOnly)
      Button(settings.isPaused ? "Resume" : "Pause", action: actions.togglePause)
      Button("Retry All") { actions.retry(nil) }
    }
  }

  private var appIssues: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(appState.snapshot.appIssues, id: \.self) { issue in
        Label(issue, systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
          .font(.caption)
      }
    }
  }

  private var table: some View {
    Table(rows) {
      TableColumn("App") { (row: WindowDiagnostic) in
        Text(row.appName).foregroundStyle(row.isProblem ? Color.orange : Color.primary)
      }
      TableColumn("Title") { row in Text(row.title).lineLimit(1) }
      TableColumn("Subrole") { row in Text(row.subrole ?? "-") }
      TableColumn("Display") { row in Text(row.displayID.map { String($0) } ?? "-") }
      TableColumn("AX frame") { row in Text(Self.format(row.frameAX)).monospacedDigit() }
      TableColumn("AppKit frame") { row in Text(Self.format(row.frameAppKit)).monospacedDigit() }
      TableColumn("Overlaps bar") { row in Text(row.overlapsReservedStrip ? "Yes" : "No") }
      TableColumn("Settable pos/size") { row in
        Text("\(Self.yesNo(row.isPositionSettable)) / \(Self.yesNo(row.isSizeSettable))")
      }
      TableColumn("Status") { row in
        Text(Self.statusText(row))
          .foregroundStyle(row.isProblem ? Color.orange : Color.primary)
          .help(Self.statusText(row))
      }
      TableColumn("") { row in rowActions(row) }
    }
  }

  @ViewBuilder
  private func rowActions(_ row: WindowDiagnostic) -> some View {
    HStack(spacing: 4) {
      if row.isProblem {
        Button("Retry") { actions.retry(row.id) }
      }
      if let bundleID = row.bundleIdentifier, row.status != .excluded,
        !settings.excludedBundleIDs.contains(bundleID)
      {
        Button("Exclude App") { actions.excludeApp(bundleID) }
      }
    }
    .controlSize(.small)
  }

  private var summary: String {
    let windows = appState.snapshot.windows
    let managed = windows.filter {
      if case .ineligible = $0.status { return false }
      return true
    }
    return "\(windows.count) windows detected, \(managed.count) eligible or excluded, "
      + "\(appState.problemWindows.count) overlapping the bar unmanaged"
  }

  private static func statusText(_ row: WindowDiagnostic) -> String {
    guard let error = row.lastError, row.status.isUnmanaged else { return row.status.description }
    if case .failed(.axError) = row.status { return row.status.description }
    return "\(row.status.description) (last AX error: \(error.name))"
  }

  private static func format(_ rect: CGRect?) -> String {
    guard let rect else { return "-" }
    return "\(Int(rect.minX)), \(Int(rect.minY))  \(Int(rect.width))x\(Int(rect.height))"
  }

  private static func yesNo(_ value: Bool) -> String { value ? "Yes" : "No" }
}
