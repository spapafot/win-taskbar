import Foundation

/// An app bundle found on disk, listed in the Start menu.
nonisolated struct InstalledApplication: Identifiable, Sendable, Equatable {
  /// Same rule as pins and running apps, so the Start menu knows which apps are pinned.
  let id: String
  let name: String
  let bundleIdentifier: String?
  let url: URL

  init(name: String, bundleIdentifier: String?, url: URL) {
    self.id = AppIdentity.make(bundleIdentifier: bundleIdentifier, url: url)
    self.name = name
    self.bundleIdentifier = bundleIdentifier
    self.url = url
  }
}

/// Finds the apps the Start menu lists: the bundles in the standard Applications folders and
/// in their subfolders (Utilities, "Python 3.13", Chrome Apps), like Launchpad.
nonisolated enum InstalledApplicationsScanner {
  /// Earlier roots win when the same app is installed twice.
  static var defaultRoots: [URL] {
    [
      URL(fileURLWithPath: "/Applications"),
      FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
      URL(fileURLWithPath: "/System/Applications"),
    ]
  }

  /// Finder lives outside the Applications folders but belongs in the list, like Explorer.
  static let extraApplications = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]

  /// Reads the disk; call it off the main thread.
  static func scan(
    roots: [URL] = defaultRoots,
    extras: [URL] = extraApplications
  ) -> [InstalledApplication] {
    let bundles = roots.flatMap { applicationBundles(in: $0, subfolderDepth: 1) }
      + extras.filter { FileManager.default.fileExists(atPath: $0.path) }
    return sortedUnique(bundles.compactMap(application(at:)))
  }

  /// One entry per app, the first one found winning, sorted by name the way Finder sorts.
  static func sortedUnique(_ applications: [InstalledApplication]) -> [InstalledApplication] {
    var seen = Set<String>()
    let unique = applications.filter { seen.insert($0.id).inserted }
    return unique.sorted { lhs, rhs in
      lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
  }

  /// Case- and accent-insensitive name match. An empty query matches everything.
  static func filter(_ applications: [InstalledApplication], query: String) -> [InstalledApplication] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return applications }
    let matches = applications.filter { $0.name.localizedStandardContains(trimmed) }
    // Names that start with the query first, so typing "te" puts Terminal before Notes.
    let prefixMatches = matches.filter { startsWith($0.name, trimmed) }
    let otherMatches = matches.filter { !startsWith($0.name, trimmed) }
    return prefixMatches + otherMatches
  }

  private static func startsWith(_ name: String, _ prefix: String) -> Bool {
    name.range(
      of: prefix,
      options: [.anchored, .caseInsensitive, .diacriticInsensitive],
      locale: .current
    ) != nil
  }

  private static func applicationBundles(in folder: URL, subfolderDepth: Int) -> [URL] {
    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
    guard
      let contents = try? FileManager.default.contentsOfDirectory(
        at: folder,
        includingPropertiesForKeys: keys,
        options: [.skipsHiddenFiles]
      )
    else { return [] }

    var bundles: [URL] = []
    for url in contents {
      if url.pathExtension == "app" {
        bundles.append(url)
        continue
      }
      let values = try? url.resourceValues(forKeys: Set(keys))
      // Symlinked folders are skipped so a link back up the tree cannot loop.
      guard subfolderDepth > 0, values?.isDirectory == true, values?.isSymbolicLink != true
      else { continue }
      bundles += applicationBundles(in: url, subfolderDepth: subfolderDepth - 1)
    }
    return bundles
  }

  private static func application(at url: URL) -> InstalledApplication? {
    let bundle = Bundle(url: url)
    // Background-only helpers (URL handlers, updaters) open nothing a user could see.
    if bundle?.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool == true {
      return nil
    }
    var name = FileManager.default.displayName(atPath: url.path)
    if name.hasSuffix(".app") {
      name = String(name.dropLast(4))
    }
    return InstalledApplication(name: name, bundleIdentifier: bundle?.bundleIdentifier, url: url)
  }
}
