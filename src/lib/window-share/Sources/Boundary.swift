// SPDX-License-Identifier: MIT

import CoreGraphics

enum Edge: Int, Codable {
  case off, left, right, top, bottom

  var opposite: Edge {
    switch self {
    case .off: return .off
    case .left: return .right
    case .right: return .left
    case .top: return .bottom
    case .bottom: return .top
    }
  }

  func near(_ point: CGPoint, screen: CGRect) -> Bool {
    switch self {
    case .off: return false
    case .left: return abs(point.x - screen.minX) <= 8
    case .right: return abs(point.x - screen.maxX) <= 8
    case .top: return abs(point.y - screen.minY) <= 8
    case .bottom: return abs(point.y - screen.maxY) <= 8
    }
  }
  func drop(start: CGRect, end: CGRect, down: CGPoint, up: CGPoint, screen: CGRect) -> Double? {
    guard self != .off, !screen.isEmpty, start.contains(down), down.y - start.minY < 48,
      start.size == end.size
    else { return nil }
    let horizontal = self == .left || self == .right
    let advance = horizontal ? up.x - down.x : up.y - down.y
    let movement = horizontal ? end.minX - start.minX : end.minY - start.minY
    let positive = self == .right || self == .bottom
    let sign: CGFloat = positive ? 1 : -1
    guard near(up, screen: screen), sign * advance > 20, sign * movement > 15 else { return nil }
    let fraction =
      horizontal ? (up.y - screen.minY) / screen.height : (up.x - screen.minX) / screen.width
    return max(0, min(1, fraction))
  }
}

extension Edge {
  // Viewer drags use AppKit coordinates, with positive Y pointing up.
  func returnsViewer(from start: CGPoint, to end: CGPoint, desktop: CGRect) -> Bool {
    guard !desktop.isEmpty else { return false }
    switch self {
    case .off: return false
    case .top: return end.y >= desktop.maxY - 8 && end.y - start.y > 20
    case .bottom: return end.y <= desktop.minY + 8 && start.y - end.y > 20
    case .left: return end.x <= desktop.minX + 8 && start.x - end.x > 20
    case .right: return end.x >= desktop.maxX - 8 && end.x - start.x > 20
    }
  }
}
