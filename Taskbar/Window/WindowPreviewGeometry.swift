import CoreGraphics
import Foundation

/// Layout constants and frame placement math for the hover window preview panel.
nonisolated enum WindowPreviewGeometry {
  static let cardWidth: CGFloat = 220
  static let cardHeaderHeight: CGFloat = 28
  static let cardHeaderToPreviewSpacing: CGFloat = 4
  static let previewImageHeight: CGFloat = 124
  static let cardPadding: CGFloat = 6
  static let cardSpacing: CGFloat = 8
  static let stripPadding: CGFloat = 8
  static let footerHeight: CGFloat = 30
  static let verticalGap: CGFloat = 8
  static let screenMargin: CGFloat = 12
  static let cornerRadius: CGFloat = 8

  static var previewImageWidth: CGFloat { cardWidth - cardPadding * 2 }
  static var previewImageSize: CGSize { CGSize(width: previewImageWidth, height: previewImageHeight) }
  static var cardHeight: CGFloat {
    cardPadding * 2 + cardHeaderHeight + cardHeaderToPreviewSpacing + previewImageHeight
  }

  struct Layout: Equatable, Sendable {
    let frame: CGRect
    let needsHorizontalScroll: Bool
  }

  /// Places the preview strip centered above `anchorRect`, clamped within the bar's display
  /// margins and capped at the display width (scrolling horizontally when an app has many windows).
  static func layout(
    anchorRect: CGRect,
    barFrame: CGRect,
    screenVisibleFrame: CGRect,
    windowCount: Int,
    showsPermissionFooter: Bool
  ) -> Layout {
    let count = max(windowCount, 1)
    let cardsWidth = CGFloat(count) * cardWidth + CGFloat(count - 1) * cardSpacing
    let naturalWidth = cardsWidth + stripPadding * 2
    let availableWidth = max(barFrame.width - screenMargin * 2, 0)
    let needsHorizontalScroll = naturalWidth > availableWidth && availableWidth > 0
    let width = availableWidth > 0 ? min(naturalWidth, availableWidth) : naturalWidth

    let footerSpace = showsPermissionFooter ? footerHeight : 0
    let naturalHeight = cardHeight + stripPadding * 2 + footerSpace
    let bottom = barFrame.maxY + verticalGap
    let availableHeight = max(screenVisibleFrame.maxY - screenMargin - bottom, 0)
    let height = availableHeight > 0 ? min(naturalHeight, availableHeight) : naturalHeight

    let minX = barFrame.minX + screenMargin
    let maxX = max(barFrame.maxX - screenMargin - width, minX)
    let centeredX = anchorRect.midX - width / 2
    let x = min(max(centeredX, minX), maxX)

    return Layout(
      frame: CGRect(x: x.rounded(), y: bottom.rounded(), width: width.rounded(), height: height.rounded()),
      needsHorizontalScroll: needsHorizontalScroll
    )
  }

  /// The gap strip between the top of the bar and the bottom of the preview panel, spanning the
  /// horizontal extent of both the anchor icon and the panel so diagonal pointer movement up into
  /// any preview card never triggers dismissal.
  static func bridgeRect(anchorRect: CGRect, barFrame: CGRect, panelFrame: CGRect) -> CGRect {
    let minX = min(anchorRect.minX, panelFrame.minX)
    let maxX = max(anchorRect.maxX, panelFrame.maxX)
    let minY = min(anchorRect.maxY, barFrame.maxY)
    let maxY = max(panelFrame.minY, minY)
    return CGRect(x: minX, y: minY, width: max(maxX - minX, 0), height: max(maxY - minY, 0))
  }
}
