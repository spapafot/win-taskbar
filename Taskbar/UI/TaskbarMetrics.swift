import CoreGraphics

/// Button geometry shared by Start and the app buttons, so they line up and never grow taller
/// than the bar.
struct TaskbarMetrics: Equatable {
  /// Space above and below a button inside the bar.
  private static let verticalInset: Double = 4

  let iconSize: Double
  let barHeight: Double

  var buttonWidth: Double { iconSize + 20 }
  var buttonHeight: Double { min(iconSize + 12, barHeight - Self.verticalInset) }
}
