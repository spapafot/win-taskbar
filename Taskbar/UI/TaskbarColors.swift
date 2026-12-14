import SwiftUI

extension Color {
  /// Windows blue (#0078D4): the Start logo and the active-app indicator.
  static let windowsBlue = Color(.sRGB, red: 0, green: 0x78 / 255, blue: 0xD4 / 255)

  /// Windows 11's base background (WinUI SolidBackgroundFillColorBase), the solid color its
  /// taskbar shows with transparency effects off: #202020 dark, #F3F3F3 light.
  static let windowsBackgroundDark = Color(.sRGB, white: 0x20 / 255)
  static let windowsBackgroundLight = Color(.sRGB, white: 0xF3 / 255)
}

extension Color {
  /// The Start menu body, a step lighter than the bar in dark mode and a step brighter in light
  /// mode, as Windows 11's Start sits above its taskbar. Chosen by eye, not WinUI tokens.
  static let startMenuBackgroundDark = Color(.sRGB, white: 0x2B / 255)
  static let startMenuBackgroundLight = Color(.sRGB, white: 0xFB / 255)

  /// Windows 11 close-button hover fill (#C42B1C).
  static let windowsCloseRed = Color(.sRGB, red: 0xC4 / 255, green: 0x2B / 255, blue: 0x1C / 255)
}
