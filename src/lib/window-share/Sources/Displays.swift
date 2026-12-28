// SPDX-License-Identifier: MIT
import AppKit

// All wire coordinates are integer macOS points, with Y increasing downwards.
struct Panel: Codable, Equatable {
  let id: String
  let name: String
  let x, y, w, h: Int
  var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

struct DisplayPosition: Codable, Equatable {
  let x, y: Int
}

struct DisplayMap: Codable, Equatable {
  let server, client: [Panel]
  let x, y: Int
  var positions: [String: DisplayPosition]?

  func offset(_ panel: Panel) -> CGPoint {
    if let location = positions?[panel.id] {
      return CGPoint(
        x: CGFloat(location.x) - panel.rect.minX, y: CGFloat(location.y) - panel.rect.minY)
    }
    return CGPoint(x: x, y: y)
  }

  func placed(_ panel: Panel) -> CGRect {
    let delta = offset(panel)
    return panel.rect.offsetBy(dx: delta.x, dy: delta.y)
  }
}

extension NSScreen {
  var panelID: String? {
    guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
      let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
    else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
  }
}

extension Panel {
  @MainActor static var current: [Panel] {
    let screens = NSScreen.screens
    guard let top = screens.first?.frame.maxY else { return [] }
    return screens.compactMap { screen in
      guard let id = screen.panelID else { return nil }
      let frame = screen.frame
      return Panel(
        id: id, name: String(screen.localizedName.prefix(48)), x: Int(frame.minX),
        y: Int(top - frame.maxY), w: Int(frame.width), h: Int(frame.height))
    }
  }
}

extension DisplayMap {
  static func valid(_ panels: [Panel]) -> Bool {
    guard (1...16).contains(panels.count), Set(panels.map(\.id)).count == panels.count else {
      return false
    }
    return panels.allSatisfy { panel in
      (1...64).contains(panel.id.utf8.count) && panel.name.utf8.count <= 256
        && (-32768...32767).contains(panel.x) && (-32768...32767).contains(panel.y)
        && (4...32767).contains(panel.w) && (4...32767).contains(panel.h)
    }
  }

  static func automatic(server: [Panel], client: [Panel], edge: Edge) -> DisplayMap? {
    guard valid(server), valid(client), edge != .off else { return nil }
    func extreme(_ panels: [Panel], _ side: Edge) -> CGRect {
      func distance(_ r: CGRect) -> CGFloat {
        switch side {
        case .top: return -r.minY
        case .bottom: return r.maxY
        case .left: return -r.minX
        case .right: return r.maxX
        case .off: return 0
        }
      }
      return panels.map(\.rect).max { distance($0) < distance($1) }!
    }
    let a = extreme(server, edge)
    let b = extreme(client, edge.opposite)
    var x = a.midX - b.midX
    var y = a.midY - b.midY
    switch edge {
    case .left: x = a.minX - b.maxX
    case .right: x = a.maxX - b.minX
    case .top: y = a.minY - b.maxY
    case .bottom: y = a.maxY - b.minY
    case .off: return nil
    }
    return DisplayMap(server: server, client: client, x: Int(x), y: Int(y))
  }

  var routes: DisplayRoutes? {
    guard Self.valid(server), Self.valid(client), (-65536...65536).contains(x),
      (-65536...65536).contains(y)
    else { return nil }
    if let positions {
      guard Set(positions.keys) == Set(client.map(\.id)),
        positions.values.allSatisfy({
          (-65536...65536).contains($0.x) && (-65536...65536).contains($0.y)
        })
      else { return nil }
    }
    var seams = [Seam]()
    for local in server {
      for remote in client {
        let a = local.rect
        let b = placed(remote)
        guard a.intersection(b).isEmpty else { return nil }
        let side: Edge
        if min(a.maxX, b.maxX) > max(a.minX, b.minX) && (a.maxY == b.minY || a.minY == b.maxY) {
          side = a.maxY == b.minY ? .bottom : .top
        } else if min(a.maxY, b.maxY) > max(a.minY, b.minY)
          && (a.maxX == b.minX || a.minX == b.maxX)
        {
          side = a.maxX == b.minX ? .right : .left
        } else {
          continue
        }
        seams.append(Seam(server: local, client: remote, edge: side))
      }
    }
    guard !seams.isEmpty else { return nil }
    var reachable = Set(seams.map { $0.client.id })
    for (index, panel) in client.enumerated() {
      for other in client.dropFirst(index + 1)
      where !placed(panel).intersection(placed(other)).isEmpty {
        return nil
      }
    }
    while reachable.count < client.count {
      let before = reachable.count
      for panel in client where !reachable.contains(panel.id) {
        let a = placed(panel)
        if client.contains(where: { other in
          guard reachable.contains(other.id) else { return false }
          let b = placed(other)
          let w = min(a.maxX, b.maxX) - max(a.minX, b.minX)
          let h = min(a.maxY, b.maxY) - max(a.minY, b.minY)
          return (w == 0 && h > 0) || (h == 0 && w > 0)
        }) {
          reachable.insert(panel.id)
        }
      }
      if reachable.count == before { return nil }
    }
    return DisplayRoutes(map: self, seams: seams)
  }
}

private struct Seam {
  let server, client: Panel
  let edge: Edge
}

struct Crossing {
  let screen: CGRect
  let landing: Landing
  let point: CGPoint
}

struct DisplayRoutes {
  let map: DisplayMap
  fileprivate let seams: [Seam]

  // Keep the original coordinate along the shared segment. Only the perpendicular
  // coordinate moves one point inside the destination to avoid an immediate bounce.
  func crossing(fromServer: Bool, point p: CGPoint, tolerance: CGFloat = 1, direction: Edge? = nil)
    -> Crossing?
  {
    for seam in seams {
      let side = fromServer ? seam.edge : seam.edge.opposite
      if let direction, direction != side { continue }
      let a = (fromServer ? seam.server : seam.client).rect
      let target = fromServer ? seam.client : seam.server
      let b = target.rect
      guard a.contains(p) else { continue }
      let sign: CGFloat = fromServer ? -1 : 1
      let delta = map.offset(seam.client)
      var q = CGPoint(x: p.x + sign * delta.x, y: p.y + sign * delta.y)
      let distance: CGFloat
      switch side {
      case .top:
        distance = p.y - a.minY
        q.y = b.maxY - 2
      case .bottom:
        distance = a.maxY - 1 - p.y
        q.y = b.minY + 1
      case .left:
        distance = p.x - a.minX
        q.x = b.maxX - 2
      case .right:
        distance = a.maxX - 1 - p.x
        q.x = b.minX + 1
      case .off: continue
      }
      guard distance < tolerance, b.contains(q) else { continue }
      let fraction =
        side == .left || side == .right ? (q.y - b.minY) / b.height : (q.x - b.minX) / b.width
      return Crossing(
        screen: a, landing: Landing(edge: side, fraction: fraction, display: target.id), point: q)
    }
    return nil
  }

  // An adjacent macOS screen may be elsewhere in Deskflow. Test the edge
  // of the original display before accepting a move to any other screen.
  func clientMotion(from old: CGPoint, to p: CGPoint) -> (point: CGPoint, exit: Edge?) {
    let panel = map.client.first { $0.rect.contains(old) } ?? map.client[0]
    let r = panel.rect
    if r.contains(p) { return (p, nil) }
    let boundary = CGPoint(
      x: min(r.maxX - 1, max(r.minX, p.x)), y: min(r.maxY - 1, max(r.minY, p.y)))
    let delta = map.offset(panel)
    var probe = CGPoint(x: boundary.x + delta.x, y: boundary.y + delta.y)
    let direction: Edge
    if p.x != boundary.x {
      direction = p.x < boundary.x ? .left : .right
      probe.x += direction == .left ? -1 : 1
    } else {
      direction = p.y < boundary.y ? .top : .bottom
      probe.y += direction == .top ? -1 : 1
    }
    guard let neighbor = map.client.first(where: { map.placed($0).contains(probe) })
    else { return (boundary, direction) }
    let offset = map.offset(neighbor)
    let b = neighbor.rect
    let x = min(b.maxX - 1, max(b.minX, p.x + delta.x - offset.x))
    let y = min(b.maxY - 1, max(b.minY, p.y + delta.y - offset.y))
    return (CGPoint(x: x, y: y), nil)
  }
}
