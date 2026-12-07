import AppKit
import CoreServices
import Observation
import os

/// The tray's Trash: whether it holds anything, and opening, filling and emptying it.
///
/// The Trash folder cannot be opened for change notifications without Full Disk Access, but its
/// entry count can be read, so it is polled: one metadata read every 2 seconds. Only the home
/// folder's Trash is read, not the Trash folders of other volumes.
@MainActor
@Observable
final class TrashModel {
  private static let pollInterval: TimeInterval = 2
  nonisolated private static let finderBundleIdentifier = "com.apple.finder"
  /// Finder's scripting suite, 'fndr'. The named constant is only in Carbon's FinderRegistry.h.
  nonisolated private static let finderSuite: AEEventClass = 0x666E_6472
  private static let automationSettingsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
  )

  private(set) var isEmpty = true

  @ObservationIgnored private let trashURL: URL?
  @ObservationIgnored private var timer: Timer?
  /// Logged once rather than every poll.
  @ObservationIgnored private var hasLoggedReadFailure = false

  init() {
    trashURL = try? FileManager.default.url(
      for: .trashDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )
  }

  func start() {
    guard timer == nil else { return }
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }

  func refresh() {
    guard let trashURL else { return }
    // A new URL every time, because a URL object caches the resource values it has read.
    let url = URL(filePath: trashURL.path, directoryHint: .isDirectory)
    do {
      let entryCount = try url.resourceValues(forKeys: [.directoryEntryCountKey])
        .directoryEntryCount ?? 0
      let settingsFile = url.appending(path: TrashContents.finderSettingsFileName).path
      let newIsEmpty = TrashContents.isEmpty(
        entryCount: entryCount,
        hasFinderSettingsFile: FileManager.default.fileExists(atPath: settingsFile)
      )
      if newIsEmpty != isEmpty {
        isEmpty = newIsEmpty
      }
      hasLoggedReadFailure = false
    } catch {
      guard !hasLoggedReadFailure else { return }
      hasLoggedReadFailure = true
      Log.trash.error("Cannot read the Trash: \(error.localizedDescription, privacy: .public)")
    }
  }

  func open() {
    guard let trashURL else { return }
    NSWorkspace.shared.open(trashURL)
  }

  /// Same as dragging onto the Dock's Trash: Finder's Put Back still works for these items.
  func moveToTrash(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    NSWorkspace.shared.recycle(urls) { [weak self] _, error in
      let failure = error?.localizedDescription
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          if let failure {
            Log.trash.error("Moving to the Trash failed: \(failure, privacy: .public)")
            NSSound.beep()
          }
          self?.refresh()
        }
      }
    }
  }

  /// Has Finder empty the Trash, like the Dock's Empty Trash. Finder shows its own warning
  /// unless the user turned it off in Finder's settings. The first time, macOS asks the user
  /// whether Taskbar may control Finder.
  func emptyTrash() {
    // Sending waits while macOS shows its Automation prompt, so it never runs on main.
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let status = Self.sendEmptyTrashEvent()
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.didSendEmptyTrash(status: status) }
      }
    }
  }

  // MARK: Emptying

  /// Returns 0 or the Apple Event error code.
  nonisolated private static func sendEmptyTrashEvent() -> Int {
    let finder = NSAppleEventDescriptor(bundleIdentifier: finderBundleIdentifier)
    let event = NSAppleEventDescriptor.appleEvent(
      withEventClass: finderSuite,
      eventID: AEEventID(kAEEmptyTrash),
      targetDescriptor: finder,
      returnID: AEReturnID(kAutoGenerateReturnID),
      transactionID: AETransactionID(kAnyTransactionID)
    )
    do {
      // No reply: Finder's warning waits for the user, and a large Trash takes long to empty.
      _ = try event.sendEvent(options: [.noReply], timeout: TimeInterval(kAEDefaultTimeout))
      return 0
    } catch {
      return (error as NSError).code
    }
  }

  private func didSendEmptyTrash(status: Int) {
    switch status {
    case 0:
      // Finder empties in the background; the next poll shows the result.
      Log.trash.info("Asked Finder to empty the Trash")
    case Int(errAEEventNotPermitted):
      Log.trash.error("Not allowed to control Finder, so the Trash was not emptied")
      showAutomationDenied()
    default:
      Log.trash.error("Emptying the Trash failed: Apple Event error \(status)")
      NSSound.beep()
    }
  }

  private func showAutomationDenied() {
    let alert = NSAlert()
    alert.messageText = "Taskbar can’t empty the Trash"
    alert.informativeText = "Allow Taskbar to control Finder in System Settings > Privacy & "
      + "Security > Automation, then try again."
    alert.addButton(withTitle: "Open Privacy Settings")
    alert.addButton(withTitle: "Cancel")
    guard runInFront(alert) == .alertFirstButtonReturn, let url = Self.automationSettingsURL
    else { return }
    NSWorkspace.shared.open(url)
  }

  /// Taskbar is never the active app, so it comes forward for the alert and then gives the
  /// focus back to the app the user was in.
  private func runInFront(_ alert: NSAlert) -> NSApplication.ModalResponse {
    let previousApp = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    let response = alert.runModal()
    previousApp?.activate(options: [])
    return response
  }
}
