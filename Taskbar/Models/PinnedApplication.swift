import Foundation

/// An app the user pinned to the bar, persisted locally.
nonisolated struct PinnedApplication: Codable, Sendable, Equatable, Identifiable {
  /// Stable identity. Nil for the rare app bundle without one; the URL identifies it then.
  let bundleIdentifier: String?
  /// Where the app was when pinned. Launching prefers resolving the bundle identifier, so an app
  /// that moved or was updated still opens.
  let url: URL
  let name: String

  var id: String { AppIdentity.make(bundleIdentifier: bundleIdentifier, url: url) }
}

/// One identity rule for pinned and running apps, so a pinned app that is running shows once.
nonisolated enum AppIdentity {
  static func make(bundleIdentifier: String?, url: URL) -> String {
    bundleIdentifier ?? url.standardizedFileURL.path
  }
}
