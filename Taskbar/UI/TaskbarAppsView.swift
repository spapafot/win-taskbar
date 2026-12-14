import SwiftUI
import UniformTypeIdentifiers

/// The middle zone: pinned apps, then running apps, at a fixed icon size. Scrolls sideways when
/// they do not fit instead of shrinking the icons. Pinned apps reorder by dragging.
struct TaskbarAppsView: View {
  let apps: TaskbarAppsModel
  let settings: TaskbarSettings
  let metrics: TaskbarMetrics
  let previewController: WindowPreviewController

  @State private var draggedID: String?

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      buttons
    }
    .frame(height: metrics.buttonHeight)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var buttons: some View {
    HStack(spacing: 2) {
      ForEach(apps.items) { item in
        if item.isPinned {
          iconView(item)
            .onDrag {
              draggedID = item.id
              previewController.dismiss()
              return NSItemProvider(object: item.id as NSString)
            }
            .onDrop(
              of: [.plainText],
              delegate: PinnedReorderDropDelegate(
                targetID: item.id,
                draggedID: $draggedID,
                apps: apps
              )
            )
        } else {
          iconView(item)
        }
      }
    }
  }

  private func iconView(_ item: TaskbarItem) -> AppIconView {
    AppIconView(
      item: item,
      icon: apps.icon(for: item),
      badge: apps.badge(for: item),
      metrics: metrics,
      apps: apps,
      settings: settings,
      onHoverChanged: { hovering, anchor in
        if hovering {
          previewController.hoverEntered(item: item, anchor: anchor)
        } else {
          previewController.hoverExited(item: item)
        }
      }
    )
  }
}

/// Moves the dragged pinned app into each pinned slot it passes over. The store saves the order.
private struct PinnedReorderDropDelegate: DropDelegate {
  let targetID: String
  @Binding var draggedID: String?
  let apps: TaskbarAppsModel

  /// Only drags that started on a pinned button; files or text from other apps are refused.
  func validateDrop(info: DropInfo) -> Bool {
    draggedID != nil
  }

  func dropEntered(info: DropInfo) {
    guard let draggedID, draggedID != targetID else { return }
    withAnimation(.easeOut(duration: 0.15)) {
      apps.movePinned(draggedID, to: targetID)
    }
  }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    DropProposal(operation: .move)
  }

  func performDrop(info: DropInfo) -> Bool {
    draggedID = nil
    return true
  }
}
