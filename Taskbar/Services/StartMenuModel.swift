import AppKit
import Observation
import UniformTypeIdentifiers
import os

/// What the Start menu shows: the installed apps, the search text and their icons.
///
/// Apps are rescanned each time Start opens, so a newly installed app shows up without a
/// restart. The scan and the icon rendering run off the main thread: drawing about 85 app icons
/// the first time takes a few hundred milliseconds, which would make Start stutter.
@MainActor
@Observable
final class StartMenuModel {
  static let iconSize: Double = 40

  private(set) var applications: [InstalledApplication] = []
  var query = ""

  /// The apps matching the search, best matches first.
  var results: [InstalledApplication] {
    InstalledApplicationsScanner.filter(applications, query: query)
  }

  var isSearching: Bool {
    !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// The app Return opens: the best match while searching, none otherwise.
  var highlighted: InstalledApplication? {
    isSearching ? results.first : nil
  }

  private var icons: [String: NSImage] = [:]
  @ObservationIgnored private var isReloading = false
  @ObservationIgnored private let placeholderIcon = NSWorkspace.shared.icon(for: .application)

  func icon(for application: InstalledApplication) -> NSImage {
    icons[application.id] ?? placeholderIcon
  }

  func reload() {
    guard !isReloading else { return }
    isReloading = true
    let knownIconIDs = Set(icons.keys)
    let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
    let pixelSize = Int(Self.iconSize * scale)
    Task {
      let scan = await Task.detached(priority: .userInitiated) {
        let applications = InstalledApplicationsScanner.scan()
        let missing = applications.filter { !knownIconIDs.contains($0.id) }
        return ScanResult(
          applications: applications,
          icons: StartMenuIconRenderer.render(missing, pixelSize: pixelSize)
        )
      }.value
      apply(scan)
      isReloading = false
    }
  }

  private func apply(_ scan: ScanResult) {
    let size = NSSize(width: Self.iconSize, height: Self.iconSize)
    for (id, image) in scan.icons.images {
      icons[id] = NSImage(cgImage: image, size: size)
    }
    let currentIDs = Set(scan.applications.map(\.id))
    if icons.keys.contains(where: { !currentIDs.contains($0) }) {
      icons = icons.filter { currentIDs.contains($0.key) }
    }
    if scan.applications != applications {
      applications = scan.applications
      Log.apps.info("Start menu lists \(scan.applications.count) apps")
    }
  }
}

private nonisolated struct ScanResult: Sendable {
  let applications: [InstalledApplication]
  let icons: RenderedIcons
}

/// CGImage is immutable and safe to hand between threads; the SDK just does not mark it Sendable.
nonisolated struct RenderedIcons: @unchecked Sendable {
  let images: [String: CGImage]
}

nonisolated enum StartMenuIconRenderer {
  /// Draws each app icon into its own bitmap, so the main thread only wraps finished images.
  static func render(_ applications: [InstalledApplication], pixelSize: Int) -> RenderedIcons {
    var images: [String: CGImage] = [:]
    for application in applications {
      let icon = NSWorkspace.shared.icon(forFile: application.url.path)
      if let image = draw(icon, pixelSize: pixelSize) {
        images[application.id] = image
      }
    }
    return RenderedIcons(images: images)
  }

  private static func draw(_ icon: NSImage, pixelSize: Int) -> CGImage? {
    guard
      let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else { return nil }
    let previous = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    icon.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.current = previous
    return context.makeImage()
  }
}
