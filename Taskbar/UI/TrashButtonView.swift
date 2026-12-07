import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Tray Trash, next to the clock. Click to open it in Finder, drop files on it to move them to
/// the Trash, right-click to empty it.
struct TrashButtonView: View {
  private static let iconSize: Double = 28

  let trash: TrashModel

  @State private var isHovered = false
  @State private var isDropTarget = false

  var body: some View {
    Button(action: trash.open) {
      icon
        .resizable()
        .frame(width: Self.iconSize, height: Self.iconSize)
        .padding(4)
        .background(
          RoundedRectangle(cornerRadius: 4)
            .fill(Color.primary.opacity(highlightOpacity))
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .onDrop(of: [.fileURL], delegate: TrashDropDelegate(trash: trash, isTarget: $isDropTarget))
    .contextMenu {
      Button("Open") { trash.open() }
      Divider()
      Button("Empty Trash…") { trash.emptyTrash() }
        .disabled(trash.isEmpty)
    }
    .help(trash.isEmpty ? "Trash (empty)" : "Trash")
    .accessibilityLabel("Trash")
    .accessibilityValue(trash.isEmpty ? "Empty" : "Contains items")
  }

  private var icon: Image {
    let name = trash.isEmpty ? NSImage.trashEmptyName : NSImage.trashFullName
    guard let image = NSImage(named: name) else {
      return Image(systemName: trash.isEmpty ? "trash" : "trash.fill")
    }
    return Image(nsImage: image)
  }

  private var highlightOpacity: Double {
    if isDropTarget { return 0.18 }
    return isHovered ? 0.07 : 0
  }
}

/// Takes files dragged from Finder or any other app and moves them to the Trash.
private struct TrashDropDelegate: DropDelegate {
  let trash: TrashModel
  @Binding var isTarget: Bool

  func validateDrop(info: DropInfo) -> Bool {
    info.hasItemsConforming(to: [.fileURL])
  }

  func dropEntered(info: DropInfo) {
    isTarget = true
  }

  func dropExited(info: DropInfo) {
    isTarget = false
  }

  /// A move, so the pointer shows no "+" badge, as over the Dock's Trash.
  func dropUpdated(info: DropInfo) -> DropProposal? {
    DropProposal(operation: .move)
  }

  func performDrop(info: DropInfo) -> Bool {
    isTarget = false
    let providers = info.itemProviders(for: [.fileURL])
    guard !providers.isEmpty else { return false }
    Task {
      var urls: [URL] = []
      for provider in providers {
        if let url = await provider.loadFileURL() {
          urls.append(url)
        }
      }
      trash.moveToTrash(urls)
    }
    return true
  }
}

extension NSItemProvider {
  fileprivate func loadFileURL() async -> URL? {
    await withCheckedContinuation { continuation in
      _ = loadObject(ofClass: URL.self) { url, _ in
        continuation.resume(returning: url)
      }
    }
  }
}
