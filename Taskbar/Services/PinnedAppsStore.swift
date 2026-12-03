import Foundation
import os

/// The UserDefaults calls the store makes. Lets tests keep pins in memory: a UserDefaults
/// suite always leaves a plist behind, even after `removePersistentDomain`.
protocol PinnedAppsStorage: AnyObject {
  func data(forKey key: String) -> Data?
  func integer(forKey key: String) -> Int
  func set(_ value: Any?, forKey key: String)
}

/// An app pinned by default, with the defaults version that introduced it.
struct DefaultPin {
  let addedInVersion: Int
  let application: PinnedApplication
}

extension UserDefaults: PinnedAppsStorage {}

/// The pinned apps, in the user's order, persisted as JSON in UserDefaults.
@MainActor
final class PinnedAppsStore {
  private static let key = "pinnedApplications"
  private static let defaultsVersionKey = "pinnedDefaultsVersion"
  /// Raise when adding a default pin, so users who already have pins get it once.
  static let defaultsVersion = 2

  /// Finder starts pinned like Explorer on Windows, plus Raycast as the app launcher (it runs in
  /// the background, so it would never get a button to pin) and System Settings.
  static let defaultPins = [
    DefaultPin(
      addedInVersion: 1,
      application: PinnedApplication(
        bundleIdentifier: "com.apple.finder",
        url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
        name: "Finder"
      )
    ),
    DefaultPin(
      addedInVersion: 2,
      application: PinnedApplication(
        bundleIdentifier: "com.raycast.macos",
        url: URL(fileURLWithPath: "/Applications/Raycast.app"),
        name: "Raycast"
      )
    ),
    DefaultPin(
      addedInVersion: 2,
      application: PinnedApplication(
        bundleIdentifier: "com.apple.systempreferences",
        url: URL(fileURLWithPath: "/System/Applications/System Settings.app"),
        name: "System Settings"
      )
    ),
  ]

  static var installedDefaultPins: [DefaultPin] {
    defaultPins.filter { FileManager.default.fileExists(atPath: $0.application.url.path) }
  }

  private(set) var pinned: [PinnedApplication]
  private let storage: PinnedAppsStorage

  init(
    storage: PinnedAppsStorage = UserDefaults.standard,
    defaultPins: [DefaultPin] = installedDefaultPins
  ) {
    self.storage = storage
    guard let data = storage.data(forKey: Self.key) else {
      pinned = defaultPins.map(\.application)
      save()
      return
    }
    do {
      pinned = try JSONDecoder().decode([PinnedApplication].self, from: data)
    } catch {
      // Starting empty beats failing to launch; the unreadable data is overwritten on the next
      // change, so log it for diagnosis.
      Log.apps.error("Pinned apps unreadable, starting empty: \(error, privacy: .public)")
      pinned = []
      return
    }
    addNewDefaultPins(defaultPins)
  }

  /// Adds the default pins introduced since the user's pins were last saved, after their own
  /// pins. Each is added once, so unpinning one sticks.
  private func addNewDefaultPins(_ defaultPins: [DefaultPin]) {
    // Pins saved before defaults were versioned came from version 1 (Finder only).
    let seenVersion = max(storage.integer(forKey: Self.defaultsVersionKey), 1)
    guard seenVersion < Self.defaultsVersion else { return }
    let newPins = defaultPins.filter { defaultPin in
      defaultPin.addedInVersion > seenVersion && !isPinned(defaultPin.application.id)
    }
    pinned += newPins.map(\.application)
    save()
  }

  func isPinned(_ id: String) -> Bool {
    pinned.contains { $0.id == id }
  }

  func pin(_ application: PinnedApplication) {
    guard !isPinned(application.id) else { return }
    pinned.append(application)
    save()
  }

  func unpin(_ id: String) {
    pinned.removeAll { $0.id == id }
    save()
  }

  /// Moves `id` to the position of `targetID`, so dragging onto a neighbor swaps past it.
  func move(_ id: String, to targetID: String) {
    guard id != targetID,
      let from = pinned.firstIndex(where: { $0.id == id }),
      let to = pinned.firstIndex(where: { $0.id == targetID })
    else { return }
    let application = pinned.remove(at: from)
    pinned.insert(application, at: to)
    save()
  }

  private func save() {
    do {
      storage.set(try JSONEncoder().encode(pinned), forKey: Self.key)
      storage.set(Self.defaultsVersion, forKey: Self.defaultsVersionKey)
    } catch {
      Log.apps.error("Saving pinned apps failed: \(error, privacy: .public)")
    }
  }
}
