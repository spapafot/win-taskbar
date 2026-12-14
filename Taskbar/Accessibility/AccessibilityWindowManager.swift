import ApplicationServices
import CoreGraphics
import Darwin
import os

/// A failed AX call. Stores the raw code so it can cross threads and be shown in diagnostics.
nonisolated struct AXFailure: Error, Sendable, Equatable {
  let code: Int32

  init(_ error: AXError) {
    code = error.rawValue
  }

  var axError: AXError? { AXError(rawValue: code) }

  var isInvalidElement: Bool { axError == .invalidUIElement }
  var isCannotComplete: Bool { axError == .cannotComplete }
  var isAPIDisabled: Bool { axError == .apiDisabled }

  var name: String {
    switch axError {
    case .success: return "success"
    case .failure: return "failure"
    case .illegalArgument: return "illegalArgument"
    case .invalidUIElement: return "invalidUIElement (window gone)"
    case .invalidUIElementObserver: return "invalidUIElementObserver"
    case .cannotComplete: return "cannotComplete (app busy or not responding)"
    case .attributeUnsupported: return "attributeUnsupported"
    case .actionUnsupported: return "actionUnsupported"
    case .notificationUnsupported: return "notificationUnsupported"
    case .notImplemented: return "notImplemented (app has no AX support)"
    case .notificationAlreadyRegistered: return "notificationAlreadyRegistered"
    case .notificationNotRegistered: return "notificationNotRegistered"
    case .apiDisabled: return "apiDisabled (Accessibility not granted)"
    case .noValue: return "noValue"
    case .parameterizedAttributeUnsupported: return "parameterizedAttributeUnsupported"
    case .notEnoughPrecision: return "notEnoughPrecision"
    case .none: return "code \(code)"
    @unknown default: return "code \(code)"
    }
  }
}

/// Typed wrappers around the public Accessibility C API. Every failure is returned explicitly;
/// nothing is swallowed. Call only from the AX thread.
nonisolated enum AXClient {
  /// Public attribute name; there is no exported constant for it.
  static let fullScreenAttribute = "AXFullScreen"
  /// Public attribute name, no exported constant. Set by VoiceOver and some assistive tools;
  /// while on, apps such as Chrome animate AX frame changes.
  static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface"

  private static let windowAttributeNames: [String] = [
    kAXRoleAttribute,
    kAXSubroleAttribute,
    kAXTitleAttribute,
    kAXMinimizedAttribute,
    fullScreenAttribute,
    kAXModalAttribute,
    kAXPositionAttribute,
    kAXSizeAttribute,
    // The buttons come back in the same round trip, so knowing whether a window can be closed
    // or minimized costs no extra AX call.
    kAXCloseButtonAttribute,
    kAXMinimizeButtonAttribute,
  ]

  private static let frameAttributeNames: [String] = [kAXPositionAttribute, kAXSizeAttribute]

  private typealias AXUIElementGetWindowFunction = @convention(c) (
    AXUIElement, UnsafeMutablePointer<CGWindowID>
  ) -> AXError

  private static let getWindowFunction: AXUIElementGetWindowFunction? = {
    // RTLD_DEFAULT, which Swift does not import: search every loaded image.
    let allLoadedImages = UnsafeMutableRawPointer(bitPattern: -2)
    guard let symbol = dlsym(allLoadedImages, "_AXUIElementGetWindow") else {
      Log.ax.notice("_AXUIElementGetWindow unavailable; window thumbnails will match by frame")
      return nil
    }
    return unsafeBitCast(symbol, to: AXUIElementGetWindowFunction.self)
  }()

  /// WindowServer id for an AX window, via the private `_AXUIElementGetWindow` function looked up
  /// at run time so a future macOS without it still launches and falls back to frame matching.
  static func cgWindowID(of window: AXUIElement) -> CGWindowID? {
    guard let getWindowFunction else { return nil }
    var windowID: CGWindowID = kCGNullWindowID
    let error = getWindowFunction(window, &windowID)
    guard error == .success, windowID != kCGNullWindowID else { return nil }
    return windowID
  }

  static func setMessagingTimeout(_ element: AXUIElement, seconds: Float) {
    let error = AXUIElementSetMessagingTimeout(element, seconds)
    if error != .success {
      let reason = AXFailure(error).name
      Log.ax.error("Setting AX messaging timeout failed: \(reason, privacy: .public)")
    }
  }

  static func windows(ofApplication application: AXUIElement) -> Result<[AXUIElement], AXFailure> {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(
      application,
      kAXWindowsAttribute as CFString,
      &value
    )
    guard error == .success else { return .failure(AXFailure(error)) }
    guard let windows = value as? [AXUIElement] else { return .failure(AXFailure(.failure)) }
    return .success(windows)
  }

  /// Reads all policy-relevant attributes in one round trip, plus the two settable flags.
  static func readWindowAttributes(_ window: AXUIElement) -> Result<WindowAttributes, AXFailure> {
    let values: [AnyObject]
    switch copyMultipleValues(window, names: windowAttributeNames) {
    case .success(let result): values = result
    case .failure(let failure): return .failure(failure)
    }

    var frame: CGRect?
    if let origin = AXDecode.point(values[6]), let size = AXDecode.size(values[7]) {
      frame = CGRect(origin: origin, size: size)
    }

    return .success(
      WindowAttributes(
        role: AXDecode.string(values[0]),
        subrole: AXDecode.string(values[1]),
        title: AXDecode.string(values[2]),
        isMinimized: AXDecode.bool(values[3]) ?? false,
        isFullScreen: AXDecode.bool(values[4]) ?? false,
        isModal: AXDecode.bool(values[5]) ?? false,
        frame: frame,
        isPositionSettable: isSettable(window, kAXPositionAttribute),
        isSizeSettable: isSettable(window, kAXSizeAttribute),
        hasCloseButton: AXDecode.isElement(values[8]),
        hasMinimizeButton: AXDecode.isElement(values[9])
      )
    )
  }

  static func readFrame(_ window: AXUIElement) -> Result<CGRect, AXFailure> {
    switch copyMultipleValues(window, names: frameAttributeNames) {
    case .failure(let failure):
      return .failure(failure)
    case .success(let values):
      guard let origin = AXDecode.point(values[0]), let size = AXDecode.size(values[1]) else {
        return .failure(AXFailure(.noValue))
      }
      return .success(CGRect(origin: origin, size: size))
    }
  }

  static func setPosition(_ window: AXUIElement, _ point: CGPoint) -> AXFailure? {
    var point = point
    guard let value = AXValueCreate(.cgPoint, &point) else { return AXFailure(.failure) }
    let error = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    return error == .success ? nil : AXFailure(error)
  }

  static func setSize(_ window: AXUIElement, _ size: CGSize) -> AXFailure? {
    var size = size
    guard let value = AXValueCreate(.cgSize, &size) else { return AXFailure(.failure) }
    let error = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
    return error == .success ? nil : AXFailure(error)
  }

  // MARK: Window actions

  static func setMinimized(_ window: AXUIElement, _ minimized: Bool) -> AXFailure? {
    guard isSettable(window, kAXMinimizedAttribute) else { return AXFailure(.attributeUnsupported) }
    return setBool(window, kAXMinimizedAttribute, minimized)
  }

  static func raise(_ window: AXUIElement) -> AXFailure? {
    let error = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    return error == .success ? nil : AXFailure(error)
  }

  static func makeMain(_ window: AXUIElement) -> AXFailure? {
    setBool(window, kAXMainAttribute, true)
  }

  /// Closing goes through the window's own close button, so the app runs its normal close path
  /// (including "save changes?" prompts).
  static func pressCloseButton(_ window: AXUIElement) -> AXFailure? {
    var button: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button)
    guard error == .success, let button, CFGetTypeID(button) == AXUIElementGetTypeID() else {
      return AXFailure(error == .success ? .attributeUnsupported : error)
    }
    // Safe: the type id was checked above.
    let element = unsafeDowncast(button, to: AXUIElement.self)
    let pressError = AXUIElementPerformAction(element, kAXPressAction as CFString)
    return pressError == .success ? nil : AXFailure(pressError)
  }

  static func isEnhancedUserInterfaceOn(_ application: AXUIElement) -> Bool {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(
      application,
      enhancedUserInterfaceAttribute as CFString,
      &value
    )
    return error == .success && (value as? NSNumber)?.boolValue == true
  }

  static func setEnhancedUserInterface(_ application: AXUIElement, _ enabled: Bool) -> AXFailure? {
    setBool(application, enhancedUserInterfaceAttribute, enabled)
  }

  // MARK: Dock

  /// Public attribute name of Dock tiles, no exported constant: the badge an app set on its
  /// Dock tile, such as an unread count.
  static let statusLabelAttribute = "AXStatusLabel"
  private static let dockApplicationItemSubrole = "AXApplicationDockItem"
  private static let dockItemAttributeNames = [
    kAXSubroleAttribute,
    kAXURLAttribute,
    statusLabelAttribute,
  ]

  /// The Dock's app tiles, running apps included, with their bundle URL and badge: one round
  /// trip per tile. The Dock keeps them in its accessibility tree while it is hidden. A tile
  /// that goes away during the read is skipped.
  static func dockApplicationItems(of dock: AXUIElement) -> Result<[DockItem], AXFailure> {
    let lists: [AXUIElement]
    switch children(of: dock) {
    case .success(let result): lists = result
    case .failure(let failure): return .failure(failure)
    }
    var items: [DockItem] = []
    for list in lists {
      guard case .success(let tiles) = children(of: list) else { continue }
      for tile in tiles {
        guard case .success(let values) = copyMultipleValues(tile, names: dockItemAttributeNames),
          AXDecode.string(values[0]) == dockApplicationItemSubrole,
          let url = AXDecode.url(values[1])
        else { continue }
        items.append(DockItem(url: url, statusLabel: AXDecode.string(values[2])))
      }
    }
    return .success(items)
  }

  private static func children(of element: AXUIElement) -> Result<[AXUIElement], AXFailure> {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
    guard error == .success else { return .failure(AXFailure(error)) }
    guard let children = value as? [AXUIElement] else { return .failure(AXFailure(.failure)) }
    return .success(children)
  }

  private static func setBool(
    _ element: AXUIElement,
    _ attribute: String,
    _ value: Bool
  ) -> AXFailure? {
    let flag: CFBoolean = value ? kCFBooleanTrue : kCFBooleanFalse
    let error = AXUIElementSetAttributeValue(element, attribute as CFString, flag)
    return error == .success ? nil : AXFailure(error)
  }

  private static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
    var settable = DarwinBoolean(false)
    let error = AXUIElementIsAttributeSettable(element, attribute as CFString, &settable)
    return error == .success && settable.boolValue
  }

  /// Missing attributes come back as AXValues of type `.axError`; callers treat them as nil.
  private static func copyMultipleValues(
    _ element: AXUIElement,
    names: [String]
  ) -> Result<[AnyObject], AXFailure> {
    var values: CFArray?
    let error = AXUIElementCopyMultipleAttributeValues(
      element,
      names as CFArray,
      AXCopyMultipleAttributeOptions(rawValue: 0),
      &values
    )
    guard error == .success else { return .failure(AXFailure(error)) }
    guard let array = values as? [AnyObject], array.count == names.count else {
      return .failure(AXFailure(.failure))
    }
    return .success(array)
  }
}

/// Decoding helpers for values returned by `AXUIElementCopyMultipleAttributeValues`.
nonisolated private enum AXDecode {
  static func axValue(_ object: AnyObject) -> AXValue? {
    guard CFGetTypeID(object) == AXValueGetTypeID() else { return nil }
    // Safe: the type id was checked above.
    return unsafeDowncast(object, to: AXValue.self)
  }

  static func isElement(_ object: AnyObject) -> Bool {
    CFGetTypeID(object) == AXUIElementGetTypeID()
  }

  static func isAXError(_ object: AnyObject) -> Bool {
    guard let value = axValue(object) else { return false }
    return AXValueGetType(value) == .axError
  }

  static func string(_ object: AnyObject) -> String? {
    isAXError(object) ? nil : object as? String
  }

  static func url(_ object: AnyObject) -> URL? {
    isAXError(object) ? nil : object as? URL
  }

  static func bool(_ object: AnyObject) -> Bool? {
    isAXError(object) ? nil : (object as? NSNumber)?.boolValue
  }

  static func point(_ object: AnyObject) -> CGPoint? {
    guard let value = axValue(object), AXValueGetType(value) == .cgPoint else { return nil }
    var point = CGPoint.zero
    return AXValueGetValue(value, .cgPoint, &point) ? point : nil
  }

  static func size(_ object: AnyObject) -> CGSize? {
    guard let value = axValue(object), AXValueGetType(value) == .cgSize else { return nil }
    var size = CGSize.zero
    return AXValueGetValue(value, .cgSize, &size) ? size : nil
  }
}
