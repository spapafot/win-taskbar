import Foundation

/// What the bar needs from one running process, copied out of `NSRunningApplication`.
nonisolated struct RunningApplicationInfo: Sendable, Equatable {
  let pid: pid_t
  let bundleIdentifier: String?
  let url: URL?
  let name: String
  let launchDate: Date?
  let isFinishedLaunching: Bool

  /// Processes without a bundle (rare GUI tools) are told apart by pid.
  var identity: String {
    guard let url else { return bundleIdentifier ?? "pid:\(pid)" }
    return AppIdentity.make(bundleIdentifier: bundleIdentifier, url: url)
  }
}

/// One button on the bar: a pinned app, a running app, or both.
nonisolated struct TaskbarItem: Identifiable, Sendable, Equatable {
  let id: String
  let name: String
  let bundleIdentifier: String?
  /// Nil only for a running process without a bundle; such an item cannot be pinned or launched.
  let url: URL?
  let isPinned: Bool
  /// Running instances, oldest first. Empty for a pinned app that is not running.
  let pids: [pid_t]
  /// One of its instances is the frontmost app.
  let isActive: Bool
  /// Started but not finished launching.
  let isLaunching: Bool

  var isRunning: Bool { !pids.isEmpty }
}

nonisolated enum TaskbarItemsBuilder {
  /// Pinned apps first, in the user's order, running or not. Then running apps that are not
  /// pinned, oldest launch first, so a newly started app appears at the end as on Windows.
  /// Several instances of one app share a button.
  static func build(
    pinned: [PinnedApplication],
    running: [RunningApplicationInfo],
    frontmostPID: pid_t?
  ) -> [TaskbarItem] {
    let byLaunch = running.sorted { lhs, rhs in
      (lhs.launchDate ?? .distantPast, lhs.pid) < (rhs.launchDate ?? .distantPast, rhs.pid)
    }
    var instancesByID: [String: [RunningApplicationInfo]] = [:]
    var runningOrder: [String] = []
    for app in byLaunch {
      if instancesByID[app.identity] == nil {
        runningOrder.append(app.identity)
      }
      instancesByID[app.identity, default: []].append(app)
    }

    var items = pinned.map { pin in
      let instances = instancesByID[pin.id] ?? []
      return makeItem(
        id: pin.id,
        // The running name follows the user's language; the stored one is a fallback.
        name: instances.first?.name ?? pin.name,
        bundleIdentifier: pin.bundleIdentifier,
        url: pin.url,
        isPinned: true,
        instances: instances,
        frontmostPID: frontmostPID
      )
    }

    let pinnedIDs = Set(pinned.map(\.id))
    for id in runningOrder where !pinnedIDs.contains(id) {
      guard let instances = instancesByID[id], let first = instances.first else { continue }
      items.append(
        makeItem(
          id: id,
          name: first.name,
          bundleIdentifier: first.bundleIdentifier,
          url: first.url,
          isPinned: false,
          instances: instances,
          frontmostPID: frontmostPID
        )
      )
    }
    return items
  }

  private static func makeItem(
    id: String,
    name: String,
    bundleIdentifier: String?,
    url: URL?,
    isPinned: Bool,
    instances: [RunningApplicationInfo],
    frontmostPID: pid_t?
  ) -> TaskbarItem {
    TaskbarItem(
      id: id,
      name: name,
      bundleIdentifier: bundleIdentifier,
      url: url,
      isPinned: isPinned,
      pids: instances.map(\.pid),
      isActive: frontmostPID.map { pid in instances.contains { $0.pid == pid } } ?? false,
      isLaunching: instances.contains { !$0.isFinishedLaunching }
    )
  }
}
