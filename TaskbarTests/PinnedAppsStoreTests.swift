import Foundation
import Testing
@testable import Taskbar

private func pin(_ bundleID: String) -> PinnedApplication {
  PinnedApplication(
    bundleIdentifier: bundleID,
    url: URL(fileURLWithPath: "/Applications/\(bundleID).app"),
    name: bundleID
  )
}

/// Keeps pins in memory, so tests never touch the user's defaults or leave files behind.
@MainActor
private final class InMemoryStorage: PinnedAppsStorage {
  var values: [String: Any] = [:]

  func data(forKey key: String) -> Data? {
    values[key] as? Data
  }

  func integer(forKey key: String) -> Int {
    values[key] as? Int ?? 0
  }

  func set(_ value: Any?, forKey key: String) {
    values[key] = value
  }
}

@MainActor
struct PinnedAppsStoreTests {
  private let storage = InMemoryStorage()

  private let defaults = [
    DefaultPin(addedInVersion: 1, application: pin("com.apple.finder")),
    DefaultPin(addedInVersion: 2, application: pin("com.raycast.macos")),
    DefaultPin(addedInVersion: 2, application: pin("com.apple.systempreferences")),
  ]

  private func makeStore(defaultPins: [DefaultPin] = []) -> PinnedAppsStore {
    PinnedAppsStore(storage: storage, defaultPins: defaultPins)
  }

  /// Pins as the version without default-pin versioning saved them.
  private func saveUnversionedPins(_ ids: [String]) throws {
    storage.set(try JSONEncoder().encode(ids.map(pin)), forKey: "pinnedApplications")
  }

  @Test func shouldStartWithTheDefaultPinsWhenNothingWasSaved() {
    let store = makeStore(defaultPins: defaults)

    #expect(
      store.pinned.map(\.id)
        == ["com.apple.finder", "com.raycast.macos", "com.apple.systempreferences"]
    )
  }

  @Test func shouldKeepAnEmptyListOnceTheUserUnpinnedEverything() {
    let store = makeStore(defaultPins: defaults)
    for id in store.pinned.map(\.id) {
      store.unpin(id)
    }

    let reloaded = makeStore(defaultPins: defaults)

    #expect(reloaded.pinned.isEmpty)
  }

  @Test func shouldAddNewDefaultPinsAfterTheUsersOwnPins() throws {
    try saveUnversionedPins(["com.apple.finder", "com.a"])

    let store = makeStore(defaultPins: defaults)

    #expect(
      store.pinned.map(\.id)
        == ["com.apple.finder", "com.a", "com.raycast.macos", "com.apple.systempreferences"]
    )
  }

  @Test func shouldNotBringBackAnOlderDefaultTheUserUnpinned() throws {
    // Finder came with version 1; this user had unpinned it.
    try saveUnversionedPins(["com.a"])

    let store = makeStore(defaultPins: defaults)

    #expect(!store.isPinned("com.apple.finder"))
  }

  @Test func shouldNotBringBackANewDefaultOnceUnpinned() throws {
    try saveUnversionedPins(["com.apple.finder"])
    makeStore(defaultPins: defaults).unpin("com.raycast.macos")

    let reloaded = makeStore(defaultPins: defaults)

    #expect(!reloaded.isPinned("com.raycast.macos"))
  }

  @Test func shouldNotDuplicateADefaultTheUserAlreadyPinned() throws {
    try saveUnversionedPins(["com.apple.systempreferences"])

    let store = makeStore(defaultPins: defaults)

    #expect(store.pinned.filter { $0.id == "com.apple.systempreferences" }.count == 1)
  }

  @Test func shouldPersistPinsAcrossInstances() {
    let store = makeStore()
    store.pin(pin("com.a"))
    store.pin(pin("com.b"))

    let reloaded = makeStore()

    #expect(reloaded.pinned.map(\.id) == ["com.a", "com.b"])
  }

  @Test func shouldIgnorePinningAnAppTwice() {
    let store = makeStore()

    store.pin(pin("com.a"))
    store.pin(pin("com.a"))

    #expect(store.pinned.count == 1)
  }

  @Test func shouldMoveRightToTheTargetsPosition() {
    let store = makeStore()
    for id in ["com.a", "com.b", "com.c", "com.d"] {
      store.pin(pin(id))
    }

    store.move("com.a", to: "com.c")

    #expect(store.pinned.map(\.id) == ["com.b", "com.c", "com.a", "com.d"])
  }

  @Test func shouldMoveLeftToTheTargetsPosition() {
    let store = makeStore()
    for id in ["com.a", "com.b", "com.c", "com.d"] {
      store.pin(pin(id))
    }

    store.move("com.d", to: "com.b")

    #expect(store.pinned.map(\.id) == ["com.a", "com.d", "com.b", "com.c"])
  }

  @Test func shouldPersistTheNewOrderAfterMove() {
    let store = makeStore()
    store.pin(pin("com.a"))
    store.pin(pin("com.b"))

    store.move("com.b", to: "com.a")

    #expect(makeStore().pinned.map(\.id) == ["com.b", "com.a"])
  }

  @Test func shouldStartEmptyWhenSavedDataIsUnreadable() {
    storage.set(Data("not json".utf8), forKey: "pinnedApplications")

    let store = makeStore(defaultPins: defaults)

    #expect(store.pinned.isEmpty)
  }
}
