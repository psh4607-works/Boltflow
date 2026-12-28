// SPDX-License-Identifier: MIT

import AppKit

enum PointerPhase: String, Codable {
  case down, drag, up
  var eventType: CGEventType {
    switch self {
    case .down: return .leftMouseDown
    case .drag: return .leftMouseDragged
    case .up: return .leftMouseUp
    }
  }
}

enum Action: Codable, Equatable {
  case click(CGPoint, Int)
  case pointer(PointerPhase, CGPoint, Int)
  case scroll(CGPoint, Int32, Int32)
  case key(UInt16, UInt64)
  case text(String)
  func events(in rect: CGRect) -> [CGEvent] {
    func map(_ p: CGPoint) -> CGPoint? {
      guard !rect.isEmpty, (0..<1).contains(p.x), (0..<1).contains(p.y) else { return nil }
      return CGPoint(x: rect.minX + rect.width * p.x, y: rect.minY + rect.height * p.y)
    }
    func mouse(_ types: [CGEventType], at point: CGPoint, count: Int) -> [CGEvent] {
      guard let p = map(point), (1...3).contains(count) else { return [] }
      let events = types.compactMap { type in
        let event = CGEvent(
          mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        return event
      }
      return events.count == types.count ? events : []
    }
    switch self {
    case .click(let point, let count):
      return mouse([.leftMouseDown, .leftMouseUp], at: point, count: count)
    case .pointer(let phase, let point, let count):
      return mouse([phase.eventType], at: point, count: count)
    case .scroll(let point, let y, let x):
      guard let p = map(point),
        let wheel = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x,
          wheel3: 0)
      else { return [] }
      wheel.location = p
      return [wheel]
    case .key(let code, let flags):
      guard code < 128 else { return [] }
      return [true, false].compactMap { down in
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = CGEventFlags(rawValue: flags).intersection([
          .maskShift, .maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn,
        ])
        return event
      }
    case .text(let text):
      guard !text.isEmpty, text.utf16.count <= 64 else { return [] }
      let units = Array(text.utf16)
      return [true, false].compactMap { down in
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
        e?.flags = []
        e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        return e
      }
    }
  }
}
enum Control: Codable {
  case layout(Edge)
  case screens([Panel])
  case arrangement(DisplayMap)
  case accept(UUID)
  case open(UUID, String, Landing? = nil)
  case end(UUID)
  case ack(UUID)
  case input(UUID, Action)
  case dismiss(UUID)
}
