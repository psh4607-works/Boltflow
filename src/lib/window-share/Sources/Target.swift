// SPDX-License-Identifier: MIT

import AppKit
import ScreenCaptureKit

struct Target {
  let id: CGWindowID
  let pid: pid_t
  let bounds: CGRect
  var layer: Int = 0
  func accepts(_ action: Action, ordered: [Target], focused: CGRect?, controls: CGRect? = nil)
    -> Bool
  {
    let siblings = ordered.filter { $0.pid == pid }
    switch action {
    case .click, .scroll, .pointer:
      guard let point = action.events(in: bounds).first?.location else { return false }
      return siblings.first { $0.bounds.contains(point) }?.id == id
    case .key, .text:
      guard focused == bounds, let index = siblings.firstIndex(where: { $0.id == id }),
        siblings.filter({ $0.bounds == bounds }).count == 1
      else { return false }
      if index == 0 { return true }
      // macOS can composite the three title-bar buttons as their own layer-0
      // window. Match all three AX buttons before ignoring a single decoration.
      guard index == 1, let controls, bounds.contains(controls),
        siblings[0].layer == 0
      else { return false }
      let overlay = siblings[0].bounds
      return overlay.contains(controls) && controls.insetBy(dx: -3, dy: -3).contains(overlay)
    }
  }

  static func windows() -> [Target] {
    let list =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    return list.compactMap { row in
      guard let id = row[kCGWindowNumber as String] as? CGWindowID,
        let pid = row[kCGWindowOwnerPID as String] as? pid_t,
        let dict = row[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: dict),
        (row[kCGWindowAlpha as String] as? Double ?? 1) > 0
      else { return nil }
      return Target(
        id: id, pid: pid, bounds: rect, layer: row[kCGWindowLayer as String] as? Int ?? -1)
    }
  }
  static func focusedWindow(_ pid: pid_t) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.1)
    var window: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window)
        == .success, let window, CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return nil }
    return (window as! AXUIElement)
  }

  private static func windowControls(_ element: AXUIElement) -> CGRect? {
    var buttons = CGRect.null
    for key in [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute] {
      var value: CFTypeRef?
      guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
        let value, CFGetTypeID(value) == AXUIElementGetTypeID(),
        let rect = bounds(of: value as! AXUIElement), !rect.isEmpty
      else { return nil }
      buttons = buttons.union(rect)
    }
    return buttons
  }
  static func bounds(of element: AXUIElement) -> CGRect? {
    var result = CGRect.zero
    var position: CFTypeRef?
    var size: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position)
        == .success,
      AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
      let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
      CFGetTypeID(size) == AXValueGetTypeID(),
      AXValueGetValue(position as! AXValue, .cgPoint, &result.origin),
      AXValueGetValue(size as! AXValue, .cgSize, &result.size)
    else { return nil }
    return result
  }
  static func resolve(_ action: Action, for window: SCWindow) -> Target? {
    let ordered = windows()
    guard AXIsProcessTrusted(), let pid = window.owningApplication?.processID,
      pid > 0, pid != getpid(),
      let target = ordered.first(where: { $0.pid == pid && $0.id == window.windowID })
    else { return nil }
    var focused: CGRect?
    var controls: CGRect?
    switch action {
    case .key, .text:
      guard let element = focusedWindow(pid) else { return nil }
      focused = bounds(of: element)
      if ordered.first(where: { $0.pid == pid })?.id != target.id {
        controls = windowControls(element)
      }
    default: break
    }
    return target.accepts(action, ordered: ordered, focused: focused, controls: controls)
      ? target : nil
  }

  func events(for action: Action) -> [CGEvent] {
    let raw = action.events(in: bounds)
    switch action {
    case .text, .key: return raw
    case .click, .scroll, .pointer:
      let routed = raw.compactMap(pointerEvent)
      // Avoid sending only half of a click.
      return routed.count == raw.count ? routed : []
    }
  }

  // postToPid bypasses WindowServer hit-testing. The two "under mouse"
  // fields alone leave NSEvent.windowNumber at zero. Build the AppKit
  // envelope for the captured window, then supply both coordinate systems.
  private func pointerEvent(_ event: CGEvent) -> CGEvent? {
    guard let setWindowLocation = Self.setWindowLocation, id != kCGNullWindowID else { return nil }
    let point = CGPoint(x: event.location.x - bounds.minX, y: event.location.y - bounds.minY)
    let type: NSEvent.EventType
    switch event.type {
    case .leftMouseDown: type = .leftMouseDown
    case .leftMouseDragged: type = .leftMouseDragged
    case .leftMouseUp: type = .leftMouseUp
    case .scrollWheel: type = .mouseMoved
    default: return nil
    }
    let count =
      event.type == .scrollWheel ? 0 : Int(event.getIntegerValueField(.mouseEventClickState))
    guard
      let routed = NSEvent.mouseEvent(
        with: type, location: CGPoint(x: point.x, y: bounds.height - point.y),
        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(id),
        context: nil, eventNumber: 0, clickCount: count,
        pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
      )?.cgEvent
    else { return nil }
    if event.type == .scrollWheel {
      routed.type = .scrollWheel
      for field: CGEventField in [
        .scrollWheelEventIsContinuous, .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
        .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
        .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
      ] {
        routed.setIntegerValueField(field, value: event.getIntegerValueField(field))
      }
    } else {
      routed.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(id))
      routed.setIntegerValueField(
        .mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(id))
    }
    routed.location = event.location
    setWindowLocation(routed, point)
    return routed
  }

  // This CoreGraphics SPI isn't guaranteed to exist on every macOS release.
  // Without it a process-directed event can land at (-1, -1). Fail closed.
  private typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
  private static let setWindowLocation: SetWindowLocation? = {
    let defaultScope = UnsafeMutableRawPointer(bitPattern: -2)
    guard let symbol = dlsym(defaultScope, "CGEventSetWindowLocation") else { return nil }
    return unsafeBitCast(symbol, to: SetWindowLocation.self)
  }()
}

// A held button belongs to one outgoing window stream. Keep a release ready
// for a disconnect, a rejected pointer position or a change of source.
final class WindowInput {
  private var held: (target: Target, up: CGEvent)?
  private let post: (CGEvent, pid_t) -> Void

  init(post: @escaping (CGEvent, pid_t) -> Void = { $0.postToPid($1) }) {
    self.post = post
  }

  func release() {
    guard let press = held else { return }
    held = nil
    press.up.timestamp = DispatchTime.now().uptimeNanoseconds
    post(press.up, press.target.pid)
  }

  func deliver(_ action: Action, to target: Target?) {
    guard case .pointer(let phase, let point, let count) = action else {
      if case .click = action { release() }
      guard let target else { return }
      for event in target.events(for: action) { post(event, target.pid) }
      return
    }
    if phase == .down { release() }
    guard let target, let event = target.events(for: action).first else {
      release()
      return
    }
    if phase != .down {
      guard let press = held, press.target.pid == target.pid, press.target.id == target.id else {
        release()
        return
      }
      if phase == .drag {
        let delta = CGPoint(
          x: event.location.x - press.up.location.x, y: event.location.y - press.up.location.y)
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.x.rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.y.rounded()))
      }
    }
    if phase == .up {
      held = nil
    } else {
      guard let up = target.events(for: .pointer(.up, point, count)).first else {
        release()
        return
      }
      held = (target, up)
    }
    post(event, target.pid)
  }
}
