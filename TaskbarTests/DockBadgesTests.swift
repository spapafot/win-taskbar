import Foundation
import Testing
@testable import Taskbar

struct DockBadgesTests {
  private let slackURL = URL(fileURLWithPath: "/Applications/Slack.app")
  private let mailURL = URL(fileURLWithPath: "/System/Applications/Mail.app")

  private func bundleIdentifiers(_ table: [URL: String]) -> (URL) -> String? {
    { table[$0] }
  }

  @Test func keysBadgesByBundleIdentifierLikeTheBarButtons() {
    let items = [DockItem(url: slackURL, statusLabel: "3")]

    let badges = DockBadges.badgesByAppID(
      items,
      bundleIdentifier: bundleIdentifiers([slackURL: "com.tinyspeck.slackmacgap"])
    )

    let buttonID = AppIdentity.make(bundleIdentifier: "com.tinyspeck.slackmacgap", url: slackURL)
    #expect(badges == [buttonID: "3"])
  }

  @Test func matchesAButtonWhoseCopyLivesElsewhere() {
    // The Dock reports Safari inside the system cryptex; a pin points at /Applications.
    let dockURL = URL(
      fileURLWithPath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
    )
    let items = [DockItem(url: dockURL, statusLabel: "1")]

    let badges = DockBadges.badgesByAppID(
      items,
      bundleIdentifier: bundleIdentifiers([dockURL: "com.apple.Safari"])
    )

    let pinnedID = AppIdentity.make(
      bundleIdentifier: "com.apple.Safari",
      url: URL(fileURLWithPath: "/Applications/Safari.app")
    )
    #expect(badges[pinnedID] == "1")
  }

  @Test func fallsBackToThePathWithoutABundleIdentifier() {
    let items = [DockItem(url: slackURL, statusLabel: "2")]

    let badges = DockBadges.badgesByAppID(items, bundleIdentifier: bundleIdentifiers([:]))

    #expect(badges == [slackURL.standardizedFileURL.path: "2"])
  }

  @Test func leavesOutTilesWithoutABadgeAndTrimsLabels() {
    let items = [
      DockItem(url: slackURL, statusLabel: nil),
      DockItem(url: mailURL, statusLabel: "  12 \n"),
      DockItem(url: URL(fileURLWithPath: "/Applications/Notes.app"), statusLabel: "   "),
    ]

    let badges = DockBadges.badgesByAppID(items, bundleIdentifier: bundleIdentifiers([:]))

    #expect(badges == [mailURL.standardizedFileURL.path: "12"])
  }

  @Test func firstTileWinsWhenTwoShareAnApp() {
    let otherCopy = URL(fileURLWithPath: "/Users/test/Applications/Slack.app")
    let items = [
      DockItem(url: slackURL, statusLabel: "5"),
      DockItem(url: otherCopy, statusLabel: "9"),
    ]
    let identifier = "com.tinyspeck.slackmacgap"

    let badges = DockBadges.badgesByAppID(
      items,
      bundleIdentifier: bundleIdentifiers([slackURL: identifier, otherCopy: identifier])
    )

    #expect(badges == [identifier: "5"])
  }

  @Test func showsCountsUpToNinetyNineAsTheyAre() {
    #expect(DockBadges.displayLabel("3") == "3")
    #expect(DockBadges.displayLabel("99") == "99")
    #expect(DockBadges.displayLabel("007") == "007")
  }

  @Test func capsLargerCountsAtNinetyNinePlus() {
    #expect(DockBadges.displayLabel("100") == "99+")
    #expect(DockBadges.displayLabel("1,234") == "99+")
    #expect(DockBadges.displayLabel("1.234") == "99+")
    #expect(DockBadges.displayLabel("99999999999999999999999") == "99+")
  }

  @Test func shortensLongTextLabels() {
    #expect(DockBadges.displayLabel("!") == "!")
    #expect(DockBadges.displayLabel("New") == "New")
    #expect(DockBadges.displayLabel("Update") == "Up…")
  }
}
