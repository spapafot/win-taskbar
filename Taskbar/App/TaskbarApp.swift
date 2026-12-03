//
//  TaskbarApp.swift
//  Taskbar
//
//  Created by Stratos Papafotiou on 3/12/26.
//

import SwiftUI

@main
struct TaskbarApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  var body: some Scene {
    // The bar, Settings and Diagnostics windows are AppKit-managed by AppDelegate, because SwiftUI
    // scene actions are not reachable from a hosting view inside an AppKit panel. SwiftUI still
    // requires one scene.
    Settings {
      EmptyView()
    }
  }
}
