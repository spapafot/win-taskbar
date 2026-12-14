import AppKit
import CoreGraphics
import Observation
import ScreenCaptureKit
import os

/// Captures and caches window thumbnails using ScreenCaptureKit when Screen Recording permission
/// is granted. Cached images provide instant previews on re-hover and preserve a last-known
/// preview when a window is minimized.
@MainActor
@Observable
final class WindowThumbnailService {
  /// Target preview box in points; captures are scaled to fit this box at the display's backing
  /// scale so screenshots stay crisp and cheap.
  static let maxThumbnailPointSize = WindowPreviewGeometry.previewImageSize

  private(set) var thumbnails: [WindowID: NSImage] = [:]

  @ObservationIgnored private var captureTask: Task<Void, Never>?
  @ObservationIgnored private var captureGeneration: UInt64 = 0

  func thumbnail(for windowID: WindowID) -> NSImage? {
    thumbnails[windowID]
  }

  /// Starts an asynchronous refresh of thumbnails for `windows`. Any prior in-flight capture is
  /// cancelled. Returns immediately without prompting if Screen Recording is not granted.
  func refreshThumbnails(
    for windows: [TaskbarWindow],
    framesByID: [WindowID: CGRect],
    scale: CGFloat
  ) {
    cancelCapture()
    guard ScreenRecordingPermission.isGranted else { return }

    let capturable = windows.filter { !$0.isMinimized }
    guard !capturable.isEmpty else { return }

    captureGeneration &+= 1
    let generation = captureGeneration
    let maxPointSize = Self.maxThumbnailPointSize

    captureTask = Task { [weak self] in
      let captured = await Self.captureThumbnails(
        for: capturable,
        framesByID: framesByID,
        maxPointSize: maxPointSize,
        scale: scale
      )
      guard !Task.isCancelled, let self, self.captureGeneration == generation else { return }
      for (windowID, cgImage) in captured {
        let pointSize = NSSize(
          width: CGFloat(cgImage.width) / max(scale, 1),
          height: CGFloat(cgImage.height) / max(scale, 1)
        )
        self.thumbnails[windowID] = NSImage(cgImage: cgImage, size: pointSize)
      }
    }
  }

  func cancelCapture() {
    captureTask?.cancel()
    captureTask = nil
  }

  /// Drops cached images for windows that no longer exist.
  func pruneCache(keeping validIDs: Set<WindowID>) {
    guard !thumbnails.isEmpty else { return }
    let staleIDs = thumbnails.keys.filter { !validIDs.contains($0) }
    for id in staleIDs {
      thumbnails[id] = nil
    }
  }

  /// Captures a single full-resolution peek screenshot for one non-minimized window. Returns nil
  /// without caching if Screen Recording is unavailable, the window cannot be matched, or the
  /// task is cancelled.
  nonisolated static func capturePeekImage(
    for window: TaskbarWindow,
    frameAX: CGRect?,
    scale: CGFloat
  ) async -> CGImage? {
    guard !window.isMinimized, !Task.isCancelled else { return nil }
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: false
      )
    } catch {
      Log.previews.error(
        "Listing shareable windows for peek failed: \(error.localizedDescription, privacy: .public)"
      )
      return nil
    }
    guard !Task.isCancelled else { return nil }

    var scWindowsByID: [CGWindowID: SCWindow] = [:]
    var descriptors: [CaptureWindowDescriptor] = []
    descriptors.reserveCapacity(content.windows.count)

    for scWindow in content.windows {
      guard let pid = scWindow.owningApplication?.processID else { continue }
      scWindowsByID[scWindow.windowID] = scWindow
      descriptors.append(
        CaptureWindowDescriptor(
          windowID: scWindow.windowID,
          pid: pid,
          frame: scWindow.frame,
          title: scWindow.title,
          isOnScreen: scWindow.isOnScreen
        )
      )
    }

    guard
      let matched = WindowThumbnailMatcher.match(
        window: window,
        frameAX: frameAX,
        in: descriptors
      ),
      let scWindow = scWindowsByID[matched.windowID],
      scWindow.frame.width > 1,
      scWindow.frame.height > 1,
      !Task.isCancelled
    else { return nil }

    let pixelSize = WindowThumbnailMatcher.peekPixelSize(
      for: scWindow.frame.size,
      scale: scale
    )
    let filter = SCContentFilter(desktopIndependentWindow: scWindow)
    let config = SCStreamConfiguration()
    config.width = pixelSize.width
    config.height = pixelSize.height
    config.scalesToFit = true
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true

    do {
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: filter,
        configuration: config
      )
      return Task.isCancelled ? nil : image
    } catch {
      Log.previews.debug(
        "Peek capture failed for window \(window.id): \(error.localizedDescription, privacy: .public)"
      )
      return nil
    }
  }

  // MARK: ScreenCaptureKit capture (off-main-actor)

  nonisolated private static func captureThumbnails(
    for windows: [TaskbarWindow],
    framesByID: [WindowID: CGRect],
    maxPointSize: CGSize,
    scale: CGFloat
  ) async -> [WindowID: CGImage] {
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: false
      )
    } catch {
      Log.previews.error(
        "Listing shareable windows failed: \(error.localizedDescription, privacy: .public)"
      )
      return [:]
    }
    guard !Task.isCancelled else { return [:] }

    var scWindowsByID: [CGWindowID: SCWindow] = [:]
    var descriptors: [CaptureWindowDescriptor] = []
    descriptors.reserveCapacity(content.windows.count)

    for scWindow in content.windows {
      guard let pid = scWindow.owningApplication?.processID else { continue }
      scWindowsByID[scWindow.windowID] = scWindow
      descriptors.append(
        CaptureWindowDescriptor(
          windowID: scWindow.windowID,
          pid: pid,
          frame: scWindow.frame,
          title: scWindow.title,
          isOnScreen: scWindow.isOnScreen
        )
      )
    }

    var targets: [(WindowID, SCWindow)] = []
    for window in windows {
      guard let matched = WindowThumbnailMatcher.match(
        window: window,
        frameAX: framesByID[window.id],
        in: descriptors
      ),
        let scWindow = scWindowsByID[matched.windowID],
        scWindow.frame.width > 1,
        scWindow.frame.height > 1
      else { continue }
      targets.append((window.id, scWindow))
    }

    guard !targets.isEmpty, !Task.isCancelled else { return [:] }

    var results: [WindowID: CGImage] = [:]
    for (windowID, scWindow) in targets {
      guard !Task.isCancelled else { break }
      let pixelSize = WindowThumbnailMatcher.pixelSize(
        for: scWindow.frame.size,
        maxPointSize: maxPointSize,
        scale: scale
      )
      let filter = SCContentFilter(desktopIndependentWindow: scWindow)
      let config = SCStreamConfiguration()
      config.width = pixelSize.width
      config.height = pixelSize.height
      config.scalesToFit = true
      config.showsCursor = false

      do {
        let image = try await SCScreenshotManager.captureImage(
          contentFilter: filter,
          configuration: config
        )
        results[windowID] = image
      } catch {
        Log.previews.debug(
          "Thumbnail capture failed for window \(windowID): \(error.localizedDescription, privacy: .public)"
        )
      }
    }
    return results
  }
}
