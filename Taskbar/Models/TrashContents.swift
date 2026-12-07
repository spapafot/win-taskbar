import Foundation

/// Whether the user's Trash holds anything, decided without listing it: listing the Trash needs
/// Full Disk Access, but its entry count and a lookup by name do not (checked on macOS 26).
nonisolated enum TrashContents {
  /// Finder can leave its view settings file behind in an emptied Trash.
  static let finderSettingsFileName = ".DS_Store"

  static func isEmpty(entryCount: Int, hasFinderSettingsFile: Bool) -> Bool {
    entryCount == 0 || (entryCount == 1 && hasFinderSettingsFile)
  }
}
