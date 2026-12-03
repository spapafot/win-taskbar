import SwiftUI

extension Color {
  /// Windows blue (#0078D4): the Start logo and the active-app indicator.
  static let windowsBlue = Color(.sRGB, red: 0, green: 0x78 / 255, blue: 0xD4 / 255)

  /// Windows 11's base background (WinUI SolidBackgroundFillColorBase), the solid color its
  /// taskbar shows with transparency effects off: #202020 dark, #F3F3F3 light.
  static let windowsBackgroundDark = Color(.sRGB, white: 0x20 / 255)
  static let windowsBackgroundLight = Color(.sRGB, white: 0xF3 / 255)
}
