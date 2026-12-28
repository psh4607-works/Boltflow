// SPDX-License-Identifier: MIT

import AppKit

struct Landing: Codable {
  let edge: Edge
  let fraction: Double
  var display: String?
}
final class EdgeDrag {
  var routes: DisplayRoutes?
  var fromServer = false
  var drop: (Target, Landing) -> Void = { _, _ in }
  private var origin: (Target, CGPoint)?
  private var monitor: Any?
  func watch(_ side: Edge) {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    origin = nil
    guard side != .off else { return }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [
      .leftMouseDown, .leftMouseDragged, .leftMouseUp,
    ]) { [weak self] event in
      guard let self, let point = event.cgEvent?.location, let primary = NSScreen.screens.first
      else { return }
      let desktop = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
      let bounds = CGRect(
        x: desktop.minX, y: primary.frame.maxY - desktop.maxY, width: desktop.width,
        height: desktop.height)
      self.observe(event.type, point: point, screen: bounds, side: side, windows: Target.windows)
    }
  }

  func observe(
    _ type: NSEvent.EventType, point: CGPoint, screen: CGRect, side: Edge, windows: () -> [Target]
  ) {
    if type == .leftMouseDown {
      origin = nil
      guard let target = windows().first(where: { $0.layer == 0 && $0.bounds.contains(point) }),
        target.pid != getpid(), point.y - target.bounds.minY < 48
      else { return }
      origin = (target, point)
      return
    }
    defer { if type == .leftMouseUp { origin = nil } }
    guard let (target, start) = origin else { return }
    if let routes {
      guard let crossing = routes.crossing(fromServer: fromServer, point: point, tolerance: 8),
        let end = windows().first(where: { $0.id == target.id && $0.pid == target.pid }),
        crossing.landing.edge.drop(
          start: target.bounds, end: end.bounds, down: start, up: point,
          screen: crossing.screen) != nil
      else { return }
      origin = nil
      drop(target, crossing.landing)
      return
    }
    guard side.near(point, screen: screen),
      let end = windows().first(where: { $0.id == target.id && $0.pid == target.pid }),
      let fraction = side.drop(
        start: target.bounds, end: end.bounds, down: start, up: point, screen: screen)
    else { return }
    origin = nil
    drop(target, Landing(edge: side, fraction: fraction))
  }
}
