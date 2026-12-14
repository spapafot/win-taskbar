import CoreGraphics
import Testing
@testable import Taskbar

struct WindowPreviewGeometryTests {
  private let barFrame = CGRect(x: 0, y: 0, width: 1440, height: 66)
  private let screenVisibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 875)

  @Test func shouldCenterPreviewAboveAnchorIcon() {
    let anchor = CGRect(x: 500, y: 0, width: 48, height: 66)

    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 2,
      showsPermissionFooter: false
    )

    let expectedWidth =
      WindowPreviewGeometry.cardWidth * 2
      + WindowPreviewGeometry.cardSpacing
      + WindowPreviewGeometry.stripPadding * 2
    let expectedHeight = WindowPreviewGeometry.cardHeight + WindowPreviewGeometry.stripPadding * 2
    #expect(layout.needsHorizontalScroll == false)
    #expect(layout.frame.width == expectedWidth)
    #expect(layout.frame.height == expectedHeight)
    #expect(layout.frame.midX == anchor.midX)
    #expect(layout.frame.minY == barFrame.maxY + WindowPreviewGeometry.verticalGap)
  }

  @Test func shouldClampToLeftEdgeMargin() {
    let anchor = CGRect(x: 10, y: 0, width: 48, height: 66)

    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 2,
      showsPermissionFooter: false
    )

    #expect(layout.frame.minX == barFrame.minX + WindowPreviewGeometry.screenMargin)
  }

  @Test func shouldClampToRightEdgeMargin() {
    let anchor = CGRect(x: 1380, y: 0, width: 48, height: 66)

    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 2,
      showsPermissionFooter: false
    )

    #expect(layout.frame.maxX == barFrame.maxX - WindowPreviewGeometry.screenMargin)
  }

  @Test func shouldCapWidthAndEnableHorizontalScrollWhenManyWindows() {
    let anchor = CGRect(x: 700, y: 0, width: 48, height: 66)

    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 10,
      showsPermissionFooter: false
    )

    #expect(layout.needsHorizontalScroll == true)
    #expect(layout.frame.width == barFrame.width - WindowPreviewGeometry.screenMargin * 2)
    #expect(layout.frame.minX == barFrame.minX + WindowPreviewGeometry.screenMargin)
  }

  @Test func shouldAddFooterHeightWhenPermissionPromptIsShown() {
    let anchor = CGRect(x: 500, y: 0, width: 48, height: 66)

    let withoutFooter = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 1,
      showsPermissionFooter: false
    )
    let withFooter = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: barFrame,
      screenVisibleFrame: screenVisibleFrame,
      windowCount: 1,
      showsPermissionFooter: true
    )

    #expect(withFooter.frame.height == withoutFooter.frame.height + WindowPreviewGeometry.footerHeight)
  }

  @Test func shouldWorkOnSecondaryDisplayWithNonZeroOrigin() {
    let secondaryBar = CGRect(x: 1440, y: 100, width: 1920, height: 66)
    let secondaryVisible = CGRect(x: 1440, y: 100, width: 1920, height: 1055)
    let anchor = CGRect(x: 1450, y: 100, width: 48, height: 66)

    let layout = WindowPreviewGeometry.layout(
      anchorRect: anchor,
      barFrame: secondaryBar,
      screenVisibleFrame: secondaryVisible,
      windowCount: 2,
      showsPermissionFooter: false
    )

    #expect(layout.frame.minX == secondaryBar.minX + WindowPreviewGeometry.screenMargin)
    #expect(layout.frame.minY == secondaryBar.maxY + WindowPreviewGeometry.verticalGap)
  }

  @Test func shouldSpanGapBetweenAnchorAndPanelInBridgeRect() {
    let anchor = CGRect(x: 500, y: 0, width: 48, height: 66)
    let panelFrame = CGRect(x: 400, y: 74, width: 248, height: 184)

    let bridge = WindowPreviewGeometry.bridgeRect(
      anchorRect: anchor,
      barFrame: barFrame,
      panelFrame: panelFrame
    )

    #expect(bridge.minX == 400)
    #expect(bridge.maxX == 648)
    #expect(bridge.minY == 66)
    #expect(bridge.maxY == 74)
  }
}
