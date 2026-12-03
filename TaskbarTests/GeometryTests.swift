import CoreGraphics
import Testing
@testable import Taskbar

/// Primary display used across tests: 1440x900 points with a 25 pt menu bar.
private let primaryHeight: CGFloat = 900
private let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

struct AXCoordinateConverterTests {
  @Test func shouldMapPrimaryDisplayFrameToItself() {
    let converted = AXCoordinateConverter.axRect(
      fromAppKit: primaryFrame,
      primaryScreenHeight: primaryHeight
    )

    #expect(converted == primaryFrame)
  }

  @Test func shouldFlipWindowFrameAroundPrimaryHeight() {
    let appKit = CGRect(x: 100, y: 50, width: 400, height: 300)

    let ax = AXCoordinateConverter.axRect(fromAppKit: appKit, primaryScreenHeight: primaryHeight)

    // Top edge in AppKit is y=350, which is 550 points below the primary top.
    #expect(ax == CGRect(x: 100, y: 550, width: 400, height: 300))
  }

  @Test func shouldRoundTripBetweenSpaces() {
    let appKit = CGRect(x: -2560, y: -300, width: 1200, height: 700)

    let ax = AXCoordinateConverter.axRect(fromAppKit: appKit, primaryScreenHeight: primaryHeight)
    let back = AXCoordinateConverter.appKitRect(fromAX: ax, primaryScreenHeight: primaryHeight)

    #expect(back == appKit)
  }

  @Test func shouldPlaceDisplayAbovePrimaryAtNegativeAXY() {
    let secondaryAbove = CGRect(x: 0, y: 900, width: 2560, height: 1440)

    let ax = AXCoordinateConverter.axRect(
      fromAppKit: secondaryAbove,
      primaryScreenHeight: primaryHeight
    )

    #expect(ax == CGRect(x: 0, y: -1440, width: 2560, height: 1440))
  }

  @Test func shouldPlaceDisplayLeftOfPrimaryAtNegativeX() {
    let secondaryLeft = CGRect(x: -2560, y: 0, width: 2560, height: 1440)

    let ax = AXCoordinateConverter.axRect(
      fromAppKit: secondaryLeft,
      primaryScreenHeight: primaryHeight
    )

    // Bottom-aligned with the primary, so its top sits 540 points above the primary top.
    #expect(ax == CGRect(x: -2560, y: -540, width: 2560, height: 1440))
  }
}

struct DisplayGeometryTests {
  @Test func shouldPlaceBarFlushAtBottomWhenDockIsHidden() {
    // An auto-hidden Dock leaves a few points of inset.
    let display = DisplayDescriptor(
      displayID: 1,
      frame: primaryFrame,
      visibleFrame: CGRect(x: 0, y: 4, width: 1440, height: 871)
    )

    let bar = DisplayGeometry.barFrame(for: display, barHeight: 44)

    #expect(bar == CGRect(x: 0, y: 0, width: 1440, height: 44))
  }

  @Test func shouldPlaceBarAboveDockWhenDockIsPinnedAtBottom() {
    let display = DisplayDescriptor(
      displayID: 1,
      frame: primaryFrame,
      visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805)
    )

    let bar = DisplayGeometry.barFrame(for: display, barHeight: 44)

    #expect(bar == CGRect(x: 0, y: 70, width: 1440, height: 44))
  }

  @Test func shouldKeepBarFullWidthWhenDockIsOnTheSide() {
    let display = DisplayDescriptor(
      displayID: 1,
      frame: primaryFrame,
      visibleFrame: CGRect(x: 60, y: 0, width: 1380, height: 875)
    )

    let bar = DisplayGeometry.barFrame(for: display, barHeight: 44)

    #expect(bar == CGRect(x: 0, y: 0, width: 1440, height: 44))
  }

  @Test func shouldRemoveBarStripFromVisibleFrame() {
    let visible = CGRect(x: 0, y: 4, width: 1440, height: 871)
    let bar = CGRect(x: 0, y: 0, width: 1440, height: 44)

    let usable = DisplayGeometry.usableFrame(visibleFrame: visible, barFrame: bar)

    #expect(usable == CGRect(x: 0, y: 44, width: 1440, height: 831))
  }

  @Test func shouldConvertUsableAreaToAXCoordinates() {
    let reserved = DisplayGeometry.reservedArea(
      displayID: 1,
      visibleFrame: CGRect(x: 0, y: 4, width: 1440, height: 871),
      actualBarFrame: CGRect(x: 0, y: 0, width: 1440, height: 44),
      primaryScreenHeight: primaryHeight
    )

    // Top is just under the 25 pt menu bar; bottom is 44 pt above the display bottom.
    #expect(reserved.usableFrameAX == CGRect(x: 0, y: 25, width: 1440, height: 831))
    #expect(reserved.usableFrameAX.maxY == 856)
  }

  @Test func shouldComputeReservedAreaForDisplayBelowPrimary() {
    let reserved = DisplayGeometry.reservedArea(
      displayID: 2,
      visibleFrame: CGRect(x: 0, y: -1440, width: 2560, height: 1415),
      actualBarFrame: CGRect(x: 0, y: -1440, width: 2560, height: 44),
      primaryScreenHeight: primaryHeight
    )

    #expect(reserved.usableFrame == CGRect(x: 0, y: -1396, width: 2560, height: 1371))
    #expect(reserved.usableFrameAX == CGRect(x: 0, y: 925, width: 2560, height: 1371))
    #expect(reserved.usableFrameAX.maxY == primaryHeight + 1440 - 44)
  }

  @Test func shouldReturnEmptyUsableAreaWhenBarIsTallerThanVisibleFrame() {
    let visible = CGRect(x: 0, y: 0, width: 100, height: 30)
    let bar = CGRect(x: 0, y: 0, width: 100, height: 44)

    let usable = DisplayGeometry.usableFrame(visibleFrame: visible, barFrame: bar)

    #expect(usable.height == 0)
  }
}

struct HostDisplayTests {
  private let left = DisplayInfo(
    displayID: 1,
    boundsAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
    reservedArea: nil
  )
  private let right = DisplayInfo(
    displayID: 2,
    boundsAX: CGRect(x: 1440, y: -540, width: 2560, height: 1440),
    reservedArea: nil
  )

  @Test func shouldPickDisplayWithLargestIntersection() {
    // 140 points on the left display, 660 on the right one.
    let window = CGRect(x: 1300, y: 100, width: 800, height: 500)

    let host = DisplayGeometry.hostDisplay(forWindowFrameAX: window, displays: [left, right])

    #expect(host?.displayID == 2)
  }

  @Test func shouldReturnNilForWindowOutsideAllDisplays() {
    let window = CGRect(x: -5000, y: -5000, width: 100, height: 100)

    let host = DisplayGeometry.hostDisplay(forWindowFrameAX: window, displays: [left, right])

    #expect(host == nil)
  }
}
