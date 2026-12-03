import Foundation
import Testing
@testable import Taskbar

private func app(_ name: String, _ bundleID: String? = nil) -> InstalledApplication {
  InstalledApplication(
    name: name,
    bundleIdentifier: bundleID ?? "test.\(name)",
    url: URL(fileURLWithPath: "/Applications/\(name).app")
  )
}

/// A throwaway folder tree of minimal app bundles, deleted when the test ends.
private final class FakeApplicationsFolder {
  let root: URL

  init() throws {
    root = FileManager.default.temporaryDirectory
      .appending(path: "InstalledApplicationsScannerTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
  }

  @discardableResult
  func addApp(
    _ relativePath: String,
    bundleID: String,
    isBackgroundOnly: Bool = false
  ) throws -> URL {
    let bundle = root.appending(path: relativePath)
    let contents = bundle.appending(path: "Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    var info: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL"]
    if isBackgroundOnly {
      info["LSBackgroundOnly"] = true
    }
    let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try data.write(to: contents.appending(path: "Info.plist"))
    return bundle
  }

  func folder(_ relativePath: String) throws -> URL {
    let url = root.appending(path: relativePath)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}

struct InstalledApplicationsScannerTests {
  // MARK: Sorting and duplicates

  @Test func sortsByNameLikeFinder() {
    let sorted = InstalledApplicationsScanner.sortedUnique([
      app("Zoom"), app("calendar"), app("App 10"), app("App 9"),
    ])

    #expect(sorted.map(\.name) == ["App 9", "App 10", "calendar", "Zoom"])
  }

  @Test func keepsFirstCopyWhenAnAppIsInstalledTwice() {
    let first = InstalledApplication(
      name: "Safari",
      bundleIdentifier: "com.apple.Safari",
      url: URL(fileURLWithPath: "/Applications/Safari.app")
    )
    let second = InstalledApplication(
      name: "Safari",
      bundleIdentifier: "com.apple.Safari",
      url: URL(fileURLWithPath: "/System/Applications/Safari.app")
    )

    let unique = InstalledApplicationsScanner.sortedUnique([first, second])

    #expect(unique == [first])
  }

  // MARK: Search

  @Test func emptyOrBlankQueryReturnsEveryApp() {
    let applications = [app("Notes"), app("Terminal")]

    #expect(InstalledApplicationsScanner.filter(applications, query: "") == applications)
    #expect(InstalledApplicationsScanner.filter(applications, query: "   ") == applications)
  }

  @Test func matchesIgnoreCaseAndAccents() {
    let applications = [app("Café Menu"), app("Terminal")]

    let results = InstalledApplicationsScanner.filter(applications, query: "CAFE")

    #expect(results.map(\.name) == ["Café Menu"])
  }

  @Test func namesStartingWithQueryComeFirst() {
    let applications = [app("Notes"), app("TextEdit"), app("Terminal")]

    let results = InstalledApplicationsScanner.filter(applications, query: "te")

    #expect(results.map(\.name) == ["TextEdit", "Terminal", "Notes"])
  }

  @Test func returnsNothingWhenNoNameMatches() {
    #expect(InstalledApplicationsScanner.filter([app("Notes")], query: "xyz").isEmpty)
  }

  // MARK: Scanning

  @Test func findsAppsInRootAndOneSubfolderLevel() throws {
    let folder = try FakeApplicationsFolder()
    try folder.addApp("Alpha.app", bundleID: "test.alpha")
    try folder.addApp("Utilities/Beta.app", bundleID: "test.beta")
    try folder.addApp("Deep/Deeper/Gamma.app", bundleID: "test.gamma")

    let applications = InstalledApplicationsScanner.scan(roots: [folder.root], extras: [])

    #expect(applications.map(\.name) == ["Alpha", "Beta"])
    #expect(applications.map(\.bundleIdentifier) == ["test.alpha", "test.beta"])
  }

  @Test func skipsBackgroundOnlyHelpers() throws {
    let folder = try FakeApplicationsFolder()
    try folder.addApp("Visible.app", bundleID: "test.visible")
    try folder.addApp("Handler.app", bundleID: "test.handler", isBackgroundOnly: true)

    let applications = InstalledApplicationsScanner.scan(roots: [folder.root], extras: [])

    #expect(applications.map(\.name) == ["Visible"])
  }

  @Test func doesNotFollowSymlinkedFolders() throws {
    let folder = try FakeApplicationsFolder()
    try folder.addApp("Elsewhere/Linked.app", bundleID: "test.linked")
    let root = try folder.folder("Root")
    try folder.addApp("Root/Own.app", bundleID: "test.own")
    try FileManager.default.createSymbolicLink(
      at: root.appending(path: "Link"),
      withDestinationURL: folder.root.appending(path: "Elsewhere")
    )

    let applications = InstalledApplicationsScanner.scan(roots: [root], extras: [])

    #expect(applications.map(\.name) == ["Own"])
  }

  @Test func earlierRootWinsForTheSameBundleIdentifier() throws {
    let folder = try FakeApplicationsFolder()
    let preferred = try folder.addApp("User/Tool.app", bundleID: "test.tool")
    try folder.addApp("System/Tool.app", bundleID: "test.tool")

    let applications = InstalledApplicationsScanner.scan(
      roots: [folder.root.appending(path: "User"), folder.root.appending(path: "System")],
      extras: []
    )

    #expect(applications.count == 1)
    #expect(applications.first?.url.standardizedFileURL == preferred.standardizedFileURL)
  }

  @Test func addsExtraAppsThatExistAndSkipsMissingOnes() throws {
    let folder = try FakeApplicationsFolder()
    let extra = try folder.addApp("Outside/Finder.app", bundleID: "test.finder")
    let missing = folder.root.appending(path: "Missing.app")
    let root = try folder.folder("Empty")

    let applications = InstalledApplicationsScanner.scan(roots: [root], extras: [extra, missing])

    #expect(applications.map(\.name) == ["Finder"])
  }
}
