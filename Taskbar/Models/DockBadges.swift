import Foundation

/// An app's tile in the Dock, as its accessibility tree reports it.
nonisolated struct DockItem: Sendable, Equatable {
  let url: URL
  /// The badge the app set on its Dock tile, such as an unread count; nil without one.
  let statusLabel: String?
}

nonisolated enum DockBadges {
  /// Badge text by app identity, the same key as `TaskbarItem.id`, so a badge lands on the
  /// app's button wherever its bundle lives (Safari's Dock URL is inside a system cryptex).
  /// Tiles without a badge are left out; when two tiles share an app, the first wins.
  static func badgesByAppID(
    _ items: [DockItem],
    bundleIdentifier: (URL) -> String?
  ) -> [String: String] {
    var badges: [String: String] = [:]
    for item in items {
      guard let label = item.statusLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
        !label.isEmpty
      else { continue }
      let id = AppIdentity.make(bundleIdentifier: bundleIdentifier(item.url), url: item.url)
      if badges[id] == nil {
        badges[id] = label
      }
    }
    return badges
  }

  /// The highest count a badge shows; larger counts read "99+", as on Windows.
  static let maxShownCount = 99
  /// Longer text labels are cut short with an ellipsis.
  static let maxLabelLength = 3

  /// The text a badge shows on the bar, short enough that the badge stays round instead of
  /// stretching across the icon. Counts may carry grouping separators, such as "1,234".
  static func displayLabel(_ label: String) -> String {
    let separators: Set<Character> = [",", ".", " ", "'", "\u{00A0}", "\u{202F}"]
    let isDigit: (Character) -> Bool = { $0.isASCII && $0.isNumber }
    let digits = label.filter(isDigit)
    let isCount = !digits.isEmpty && label.allSatisfy { isDigit($0) || separators.contains($0) }
    // A count too long for Int is past the cap too.
    if isCount, (Int(digits) ?? .max) > maxShownCount {
      return "\(maxShownCount)+"
    }
    if label.count > maxLabelLength {
      return label.prefix(maxLabelLength - 1) + "…"
    }
    return label
  }
}
