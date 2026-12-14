import Foundation
import os

/// Central loggers. View with: `log stream --predicate 'subsystem == "com.spapafot.Taskbar"'`.
nonisolated enum Log {
  static let subsystem = Bundle.main.bundleIdentifier ?? "com.spapafot.Taskbar"

  static let app = Logger(subsystem: subsystem, category: "app")
  static let ax = Logger(subsystem: subsystem, category: "ax")
  static let workArea = Logger(subsystem: subsystem, category: "workarea")
  static let geometry = Logger(subsystem: subsystem, category: "geometry")
  static let apps = Logger(subsystem: subsystem, category: "apps")
  static let previews = Logger(subsystem: subsystem, category: "previews")
  static let trash = Logger(subsystem: subsystem, category: "trash")
}

nonisolated enum RuntimeEnvironment {
  /// Unit tests are hosted inside the app. The host must not start the bar or touch other apps'
  /// windows while tests run.
  static var isRunningTests: Bool {
    let environment = ProcessInfo.processInfo.environment
    return environment["XCTestConfigurationFilePath"] != nil
      || environment["XCTestBundlePath"] != nil
      || environment["XCTestSessionIdentifier"] != nil
  }
}
