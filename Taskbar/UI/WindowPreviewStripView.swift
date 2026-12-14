import AppKit
import SwiftUI

/// Horizontal strip of window preview cards shown above a hovered (or clicked) taskbar icon.
struct WindowPreviewStripView: View {
  let itemID: String
  let apps: TaskbarAppsModel
  let settings: TaskbarSettings
  let thumbnailService: WindowThumbnailService
  let needsHorizontalScroll: Bool
  let showsPermissionFooter: Bool
  let onSelectWindow: (TaskbarWindow, TaskbarItem) -> Void
  let onCloseWindow: (TaskbarWindow) -> Void
  let onHoverWindow: (WindowID?) -> Void
  let onRequestThumbnails: () -> Void
  let onDismissThumbnailPrompt: () -> Void

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let item = apps.items.first { $0.id == itemID }

    VStack(spacing: 0) {
      if let item {
        let windows = apps.windows(for: item)
        cardsContainer(item: item, windows: windows, appIcon: apps.icon(for: item))
          .padding(WindowPreviewGeometry.stripPadding)
      }
      if showsPermissionFooter {
        Divider()
        permissionFooter
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(colorScheme == .dark ? Color.startMenuBackgroundDark : .startMenuBackgroundLight)
    .clipShape(RoundedRectangle(cornerRadius: WindowPreviewGeometry.cornerRadius))
    .overlay(
      RoundedRectangle(cornerRadius: WindowPreviewGeometry.cornerRadius)
        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
    )
  }

  @ViewBuilder
  private func cardsContainer(
    item: TaskbarItem,
    windows: [TaskbarWindow],
    appIcon: NSImage
  ) -> some View {
    let row = HStack(spacing: WindowPreviewGeometry.cardSpacing) {
      ForEach(windows) { window in
        WindowPreviewCardView(
          item: item,
          window: window,
          appIcon: appIcon,
          thumbnail: thumbnailService.thumbnail(for: window.id),
          apps: apps,
          onSelect: { onSelectWindow(window, item) },
          onClose: { onCloseWindow(window) },
          onHoverChanged: { hovered in
            onHoverWindow(hovered ? window.id : nil)
          }
        )
      }
    }
    if needsHorizontalScroll {
      ScrollView(.horizontal, showsIndicators: true) {
        row
      }
    } else {
      row
    }
  }

  private var permissionFooter: some View {
    HStack(spacing: 6) {
      Button(action: onRequestThumbnails) {
        HStack(spacing: 5) {
          Image(systemName: "photo.on.rectangle.angled")
            .font(.system(size: 11))
          Text("Enable live window thumbnails…")
            .font(.system(size: 11))
            .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      Spacer(minLength: 4)

      Button(action: onDismissThumbnailPrompt) {
        Image(systemName: "xmark")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.secondary)
          .frame(width: 18, height: 18)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Dismiss live thumbnails hint")
    }
    .padding(.horizontal, 10)
    .frame(height: WindowPreviewGeometry.footerHeight - 1)
  }
}

/// One window preview card: header (app icon, title, close button) over a thumbnail or icon card.
private struct WindowPreviewCardView: View {
  let item: TaskbarItem
  let window: TaskbarWindow
  let appIcon: NSImage
  let thumbnail: NSImage?
  let apps: TaskbarAppsModel
  let onSelect: () -> Void
  let onClose: () -> Void
  let onHoverChanged: (Bool) -> Void

  @State private var isCardHovered = false
  @State private var isCloseHovered = false

  var body: some View {
    let title = window.displayTitle(appName: item.name)
    VStack(spacing: WindowPreviewGeometry.cardHeaderToPreviewSpacing) {
      header(title: title)
      previewBody(title: title)
    }
    .padding(WindowPreviewGeometry.cardPadding)
    .frame(
      width: WindowPreviewGeometry.cardWidth,
      height: WindowPreviewGeometry.cardHeight,
      alignment: .top
    )
    .background(
      RoundedRectangle(cornerRadius: 6)
        .fill(isCardHovered ? Color.primary.opacity(0.08) : Color.clear)
    )
    .contentShape(Rectangle())
    .onTapGesture(perform: onSelect)
    .onHover { hovering in
      isCardHovered = hovering
      onHoverChanged(hovering)
    }
    .contextMenu { cardContextMenu }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title), \(item.name)")
    .accessibilityValue(window.isMinimized ? "Minimized" : "")
    .accessibilityAction(named: "Show", onSelect)
    .accessibilityAction(named: "Close") {
      if window.canClose {
        onClose()
      }
    }
  }

  private func header(title: String) -> some View {
    HStack(spacing: 6) {
      Image(nsImage: appIcon)
        .resizable()
        .interpolation(.high)
        .frame(width: 16, height: 16)

      Text(title)
        .font(.system(size: 12))
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)

      if window.canClose {
        Button(action: onClose) {
          Image(systemName: "xmark")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(isCloseHovered ? Color.white : Color.primary.opacity(isCardHovered ? 0.85 : 0.55))
            .frame(width: 24, height: 24)
            .background(
              RoundedRectangle(cornerRadius: 4)
                .fill(isCloseHovered ? Color.windowsCloseRed : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isCloseHovered = $0 }
        .accessibilityLabel("Close \(title)")
      }
    }
    .frame(height: WindowPreviewGeometry.cardHeaderHeight)
  }

  private func previewBody(title: String) -> some View {
    ZStack {
      RoundedRectangle(cornerRadius: 4)
        .fill(Color.black.opacity(0.28))

      if let thumbnail {
        Image(nsImage: thumbnail)
          .resizable()
          .interpolation(.high)
          .aspectRatio(contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 3))
          .padding(2)
          .opacity(window.isMinimized ? 0.55 : 1)
      } else {
        fallbackContent
      }

      if window.isMinimized {
        VStack {
          Spacer()
          HStack {
            Text("Minimized")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(.white)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Capsule().fill(Color.black.opacity(0.65)))
            Spacer()
          }
          .padding(6)
        }
      }
    }
    .frame(
      width: WindowPreviewGeometry.previewImageWidth,
      height: WindowPreviewGeometry.previewImageHeight
    )
    .clipShape(RoundedRectangle(cornerRadius: 4))
    .overlay(
      RoundedRectangle(cornerRadius: 4)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
    )
  }

  private var fallbackContent: some View {
    VStack(spacing: 6) {
      Image(nsImage: appIcon)
        .resizable()
        .interpolation(.high)
        .frame(width: 44, height: 44)
        .opacity(window.isMinimized ? 0.65 : 0.9)
    }
  }

  @ViewBuilder
  private var cardContextMenu: some View {
    Button("Show", action: onSelect)
    if window.isMinimized {
      Button("Restore") { apps.restore(window) }
        .disabled(!window.canMinimize)
    } else {
      Button("Minimize") { apps.minimize(window) }
        .disabled(!window.canMinimize)
    }
    Button("Close", action: onClose)
      .disabled(!window.canClose)
  }
}
