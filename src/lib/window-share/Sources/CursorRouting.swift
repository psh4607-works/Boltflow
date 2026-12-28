// SPDX-License-Identifier: MIT
import Foundation

// The input worker must never wait for AppKit, disk I/O or frame delivery.
final class CursorRouting {
  static let shared = CursorRouting()
  private let lock = NSLock()
  private var snapshot: (UInt, DisplayRoutes)?

  func set(_ token: UInt, _ routes: DisplayRoutes) {
    lock.withLock { snapshot = (token, routes) }
  }

  func clear(_ token: UInt) {
    lock.withLock { if snapshot?.0 == token { snapshot = nil } }
  }

  func move(
    _ token: UInt, _ primary: Bool, _ oldX: Int32, _ oldY: Int32,
    _ x: inout Int32, _ y: inout Int32, _ tx: inout Int32, _ ty: inout Int32
  ) -> Int32 {
    guard let (owner, routes) = lock.withLock({ snapshot }), owner == token else { return -1 }
    let requested = CGPoint(x: Int(x), y: Int(y))
    var point = requested
    var direction: Edge?
    if !primary {
      (point, direction) = routes.clientMotion(
        from: CGPoint(x: Int(oldX), y: Int(oldY)), to: requested)
      x = Int32(point.x)
      y = Int32(point.y)
      if direction == nil { return 0 }
    }
    guard let contact = routes.crossing(fromServer: primary, point: point, direction: direction)
    else { return 0 }
    tx = Int32(contact.point.x)
    ty = Int32(contact.point.y)
    return Int32(contact.landing.edge.rawValue)
  }
}

@_cdecl("deskflowDisplayMove")
public func deskflowDisplayMove(
  _ token: UInt, _ primary: Int32, _ oldX: Int32, _ oldY: Int32,
  _ x: UnsafeMutablePointer<Int32>, _ y: UnsafeMutablePointer<Int32>,
  _ tx: UnsafeMutablePointer<Int32>, _ ty: UnsafeMutablePointer<Int32>
) -> Int32 {
  CursorRouting.shared.move(
    token, primary != 0, oldX, oldY, &x.pointee, &y.pointee, &tx.pointee, &ty.pointee)
}
