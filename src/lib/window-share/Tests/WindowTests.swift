// SPDX-License-Identifier: MIT

import AppKit
import XCTest

@testable import DeskflowWindows

final class WindowTests: XCTestCase {
  func testFrame() {
    let id = UUID()
    let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 640, height: 480))
    let data = Frame.encode(image, id)
    let frame = Frame.decode(data)
    XCTAssertEqual(frame?.id, id)
    XCTAssertEqual(frame?.image.width, 640)
    XCTAssertNil(Frame.decode(data.prefix(40)))
  }
}
extension WindowTests {
  func testInput() {
    let rect = CGRect(x: -800, y: 10, width: 800, height: 600)
    let click = Action.click(CGPoint(x: 0.5, y: 0.2), 1).events(in: rect)
    XCTAssertEqual(click.map(\.type), [.leftMouseDown, .leftMouseUp])
    XCTAssertEqual(click.first?.location, CGPoint(x: -400, y: 130))
    XCTAssertTrue(Action.click(CGPoint(x: 1, y: 0), 1).events(in: rect).isEmpty)
    XCTAssertEqual(Action.scroll(.zero, 10, 1).events(in: rect).first?.type, .scrollWheel)
    XCTAssertEqual(Action.key(36, 0).events(in: rect).map(\.type), [.keyDown, .keyUp])
  }
}
extension WindowTests {
  func testChangingWindowDropsLateFrames() {
    let session = Session()
    let old = UUID()
    let current = UUID()
    var titles = [String]()
    session.display = { _, title in titles.append(title) }
    session.handle(.open(old, "old"))
    session.handle(.open(current, "new"))
    session.handle(.end(old))
    for id in [old, current] {
      let data = Frame.encode(
        CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 80)), id)
      session.show(Frame.decode(data)!)
    }
    XCTAssertEqual(titles, ["new"])
    session.handle(.end(current))
    XCTAssertNil(session.remote)
  }
}
extension WindowTests {
  func testResizedViewer() {
    XCTAssertEqual(
      normalized(CGPoint(x: 300, y: 100), in: CGRect(x: 0, y: 0, width: 400, height: 400)),
      CGPoint(x: 0.75, y: 0.75))
    XCTAssertNil(normalized(.zero, in: .zero))
  }
}
extension WindowTests {
  func testTarget() {
    let a = Target(id: 1, pid: 10, bounds: CGRect(x: 0, y: 0, width: 200, height: 200))
    let b = Target(id: 2, pid: 10, bounds: CGRect(x: 10, y: 10, width: 100, height: 100))
    let point = Action.click(CGPoint(x: 0.25, y: 0.25), 1)
    XCTAssertFalse(a.accepts(point, ordered: [b, a], focused: a.bounds))
    XCTAssertTrue(b.accepts(point, ordered: [b, a], focused: nil))
    XCTAssertFalse(a.accepts(.text("한글"), ordered: [a, b], focused: b.bounds))
    XCTAssertTrue(a.accepts(.text("한글"), ordered: [a, b], focused: a.bounds))
  }
  func testComposedText() {
    let keys = Action.text("한글").events(in: .zero)
    var utf = [UniChar](repeating: 0, count: 32)
    var length = 0
    keys.first?.keyboardGetUnicodeString(
      maxStringLength: 32, actualStringLength: &length, unicodeString: &utf)
    XCTAssertEqual(String(decoding: utf.prefix(length), as: UTF16.self), "한글")
  }
}
extension WindowTests {
  func testEdgeRequiresRealWindowMove() {
    let screen = CGRect(x: -1200, y: 0, width: 1200, height: 900)
    let start = CGRect(x: -800, y: 100, width: 600, height: 500)
    let down = CGPoint(x: -780, y: 115)
    func drag(_ end: CGRect, _ point: CGPoint, _ side: Edge = .right) -> Double? {
      side.drop(start: start, end: end, down: down, up: point, screen: screen)
    }
    let up = CGPoint(x: -1, y: 450)
    XCTAssertNil(drag(start, up))
    XCTAssertNil(drag(start.offsetBy(dx: 779, dy: 335), up, .off))
    XCTAssertNil(drag(start.offsetBy(dx: 779, dy: 335), up, .left))
    XCTAssertEqual(drag(start.offsetBy(dx: 779, dy: 335), up), 0.5)
    XCTAssertEqual(drag(start.offsetBy(dx: -420, dy: 335), CGPoint(x: -1200, y: 450), .left), 0.5)
  }
}

extension WindowTests {
  func testFrameTelemetry() {
    var sample = StreamMeter()
    XCTAssertNil(sample.record(bytes: 125000, sent: 1, ack: 1.02))
    let summary = sample.record(bytes: 125000, sent: 1.98, ack: 2)
    XCTAssertEqual(summary, "2.0 fps · 2.0 Mbps · 20 ms ACK")
    XCTAssertNil(sample.record(bytes: 125000, sent: 2.1, ack: 2.12))
  }
}

extension WindowTests {
  func testVerticalLayout() throws {
    let above = try XCTUnwrap(Edge(rawValue: 3))
    let below = try XCTUnwrap(Edge(rawValue: 4))
    let screen = CGRect(x: 0, y: 0, width: 1200, height: 900)
    let start = CGRect(x: 100, y: 200, width: 600, height: 500)
    let down = CGPoint(x: 300, y: 215)
    let up = CGPoint(x: 300, y: 0)
    let end = start.offsetBy(dx: 0, dy: -175)
    XCTAssertEqual(above.drop(start: start, end: end, down: down, up: up, screen: screen), 0.25)
    XCTAssertNil(above.drop(start: start, end: start, down: down, up: up, screen: screen))
    XCTAssertNil(below.drop(start: start, end: end, down: down, up: up, screen: screen))
    XCTAssertEqual(
      below.drop(
        start: start, end: start.offsetBy(dx: 0, dy: 650), down: down, up: CGPoint(x: 300, y: 899),
        screen: screen), 0.25)
  }
}

extension WindowTests {
  func testHeldDragTransfersOnceAndIgnoresTextSelection() {
    let monitor = EdgeDrag()
    let screen = CGRect(x: 0, y: 0, width: 1200, height: 900)
    let start = Target(id: 1, pid: 42, bounds: CGRect(x: 100, y: 300, width: 500, height: 400))
    let end = Target(id: 1, pid: 42, bounds: start.bounds.offsetBy(dx: 0, dy: -275))
    var shares = 0
    monitor.drop = { _, landing in
      shares += 1
      XCTAssertEqual(landing.edge, .top)
    }
    func down(_ y: Double) {
      monitor.observe(
        .leftMouseDown, point: CGPoint(x: 250, y: y), screen: screen, side: .top,
        windows: { [start] })
    }
    func move(_ window: Target) {
      monitor.observe(
        .leftMouseDragged, point: CGPoint(x: 250, y: 0), screen: screen, side: .top,
        windows: { [window] })
    }
    down(420)
    move(end)
    down(316)
    move(start)
    XCTAssertEqual(shares, 0)
    move(end)
    XCTAssertEqual(shares, 1)
    move(end)
    XCTAssertEqual(shares, 1)
  }
}

extension WindowTests {
  func testDockOverlayDoesNotConsumeDrag() {
    let monitor = EdgeDrag()
    let screen = CGRect(x: 0, y: 0, width: 2056, height: 1329)
    let overlay = Target(id: 2, pid: 23, bounds: screen, layer: 20)
    let start = Target(id: 1, pid: 42, bounds: CGRect(x: 534, y: 292, width: 330, height: 198))
    let end = Target(id: 1, pid: 42, bounds: start.bounds.offsetBy(dx: 0, dy: -253))
    var shared: CGWindowID?
    monitor.drop = { target, _ in shared = target.id }
    monitor.observe(.leftMouseDown, point: CGPoint(x: 699, y: 306), screen: screen, side: .top) {
      [overlay, start]
    }
    monitor.observe(.leftMouseDragged, point: CGPoint(x: 699, y: 3), screen: screen, side: .top) {
      [overlay, end]
    }
    XCTAssertEqual(shared, start.id)
  }
}

extension WindowTests {
  func testFiveKRetinaFrame() throws {
    let size = CGSize(width: 5120, height: 2880)
    let image = CIImage(color: .blue).cropped(to: CGRect(origin: .zero, size: size))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    XCTAssertEqual(CGSize(width: frame.image.width, height: frame.image.height), size)
  }
}

extension WindowTests {
  func testReturnDragUsesPeerEdgeAndRequiresIntent() {
    let screen = CGRect(x: -1200, y: -400, width: 1200, height: 900)
    let start = CGPoint(x: -400, y: 310)
    let up = CGPoint(x: -400, y: 498)
    XCTAssertTrue(Edge.top.returnsViewer(from: start, to: up, desktop: screen))
    XCTAssertFalse(Edge.bottom.returnsViewer(from: start, to: up, desktop: screen))
    XCTAssertFalse(Edge.top.returnsViewer(from: CGPoint(x: -400, y: 491), to: up, desktop: screen))
    XCTAssertFalse(Edge.off.returnsViewer(from: start, to: up, desktop: screen))
    XCTAssertTrue(
      Edge.right.returnsViewer(from: start, to: CGPoint(x: -2, y: 300), desktop: screen))
  }

  func testParkingRequiresUsableVisibleHandle() {
    let screen = CGRect(x: 0, y: 0, width: 1600, height: 900)
    let start = CGRect(x: 100, y: 100, width: 600, height: 400)
    let parked = CGRect(x: 1560, y: 860, width: 600, height: 400)
    XCTAssertTrue(WindowParking.canPark(parked, on: [screen]))
    XCTAssertFalse(WindowParking.canPark(start, on: [screen]))
    XCTAssertFalse(WindowParking.canPark(parked, on: [screen, screen.offsetBy(dx: 1600, dy: 0)]))
    XCTAssertFalse(WindowParking.canPark(parked.offsetBy(dx: 100, dy: 100), on: [screen]))
  }
}

extension WindowTests {
  func testToolbarControlsDoNotBlockFocusedSafariInput() {
    let window = Target(id: 1, pid: 5, bounds: CGRect(x: 116, y: 148, width: 1180, height: 720))
    let controls = CGRect(x: 134, y: 166, width: 62, height: 16)
    let decoration = Target(id: 2, pid: 5, bounds: controls.insetBy(dx: -2, dy: -2))
    let dialog = Target(id: 3, pid: 5, bounds: CGRect(x: 130, y: 162, width: 600, height: 450))
    func accepts(_ others: [Target], _ focused: CGRect?, controls: CGRect?) -> Bool {
      window.accepts(.text("d"), ordered: others + [window], focused: focused, controls: controls)
    }
    XCTAssertTrue(accepts([decoration], window.bounds, controls: controls))
    XCTAssertFalse(accepts([decoration], window.bounds, controls: nil))
    XCTAssertFalse(accepts([decoration], dialog.bounds, controls: controls))
    XCTAssertFalse(accepts([decoration, dialog], window.bounds, controls: controls))
    XCTAssertFalse(accepts([decoration, window], window.bounds, controls: controls))
  }

  func testSafariParkingCoversClampedTitleBar() {
    let screen = CGRect(x: 0, y: 39, width: 2056, height: 1196)
    let rect = CGRect(x: 2016, y: 1183, width: 1180, height: 720)
    let handle = WindowParking.handleFrame(for: rect, on: screen)
    XCTAssertTrue(handle?.contains(screen.intersection(rect)) == true)
    XCTAssertNil(WindowParking.handleFrame(for: rect.offsetBy(dx: 0, dy: -60), on: screen))
    XCTAssertNil(WindowParking.handleFrame(for: rect.offsetBy(dx: -500, dy: 0), on: screen))
  }
}

extension WindowTests {
  @MainActor func testParkedWindowEventsCarryWindowAndLocalPosition() throws {
    // Inspection only. Never post these events to the desktop.
    let target = Target(
      id: 24927, pid: 42, bounds: CGRect(x: 2520, y: 1310, width: 2100, height: 1320))
    let point = CGPoint(x: 0.45, y: 0.4)
    let click = target.events(for: .click(point, 2))
    let scroll = target.events(for: .scroll(point, -100, 36))
    XCTAssertEqual(click.map(\.type), [.leftMouseDown, .leftMouseUp])
    XCTAssertEqual(scroll.map(\.type), [.scrollWheel])
    let symbol = try XCTUnwrap(
      dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventGetWindowLocation"))
    let localPoint = unsafeBitCast(symbol, to: (@convention(c) (CGEvent) -> CGPoint).self)
    for event in click + scroll {
      XCTAssertEqual(NSEvent(cgEvent: event)?.windowNumber, Int(target.id))
      XCTAssertEqual(event.location, CGPoint(x: 3465, y: 1838))
      XCTAssertEqual(localPoint(event), CGPoint(x: 945, y: 528))
    }
    for event in click {
      XCTAssertEqual(event.getIntegerValueField(.mouseEventClickState), 2)
      XCTAssertEqual(
        event.getIntegerValueField(.mouseEventWindowUnderMousePointer), Int64(target.id))
      XCTAssertEqual(
        event.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent),
        Int64(target.id))
    }
    let wheel = try XCTUnwrap(scroll.first)
    XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -100)
    XCTAssertEqual(wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), 36)
    XCTAssertTrue(target.events(for: .click(CGPoint(x: 1, y: 0), 1)).isEmpty)
    XCTAssertEqual(target.events(for: .text("한글")).map(\.type), [.keyDown, .keyUp])
  }
}

extension WindowTests {
  @MainActor func testPointerReleaseIsBoundToAcceptedSource() {
    let source = Target(id: 100, pid: 42, bounds: CGRect(x: 0, y: 0, width: 400, height: 200))
    let other = Target(id: 101, pid: 42, bounds: source.bounds)
    let down = Action.pointer(.down, CGPoint(x: 0.25, y: 0.5), 2)
    let drag = Action.pointer(.drag, CGPoint(x: 0.75, y: 0.25), 2)
    let up = Action.pointer(.up, CGPoint(x: 0.75, y: 0.25), 2)
    var events = [CGEvent]()
    let input = WindowInput { event, pid in
      XCTAssertEqual(pid, source.pid)
      XCTAssertEqual(NSEvent(cgEvent: event)?.windowNumber, Int(source.id))
      events.append(event)
    }
    XCTAssertFalse(source.accepts(down, ordered: [other, source], focused: nil))
    input.deliver(down, to: nil)
    input.deliver(drag, to: source)
    input.deliver(up, to: source)
    XCTAssertTrue(events.isEmpty)
    input.deliver(down, to: source)
    input.deliver(drag, to: source)
    input.release()
    input.release()
    input.deliver(up, to: source)
    XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
    XCTAssertEqual(events.last?.location, CGPoint(x: 300, y: 50))
    XCTAssertEqual(
      events.first { $0.type == .leftMouseDragged }?.getIntegerValueField(.mouseEventDeltaX), 200)
    XCTAssertTrue(events.allSatisfy { $0.getIntegerValueField(.mouseEventClickState) == 2 })
    events.removeAll()
    input.deliver(down, to: source)
    input.deliver(drag, to: other)
    input.deliver(up, to: other)
    XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
    XCTAssertEqual(events.last?.location, CGPoint(x: 100, y: 100))
    events.removeAll()
    input.deliver(down, to: source)
    input.deliver(up, to: nil)
    XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
  }
}

extension WindowTests {
  func testBottomDockCannotExposeParkedSafariContent() throws {
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let visible = CGRect(x: 0, y: 30, width: 2560, height: 1320)
    let origin = WindowParking.parkingOrigin(in: visible)
    XCTAssertEqual(origin, CGPoint(x: 2559, y: 1310))
    for x in [origin.x, 2520] {
      let safari = CGRect(x: x, y: 1298, width: 2100, height: 1320)
      let exposed = safari.intersection(screen)
      let handle = try XCTUnwrap(WindowParking.handleFrame(for: safari, on: visible))
      let cover = try XCTUnwrap(
        WindowParking.dockCover(for: safari, visible: visible, screen: screen))
      XCTAssertTrue(handle.contains(safari.intersection(visible)))
      XCTAssertEqual(cover, CGRect(x: x, y: 1350, width: 2560 - x, height: 90))
      XCTAssertEqual(cover.height + handle.intersection(exposed).height, exposed.height)
      XCTAssertNil(WindowParking.dockCover(for: safari, visible: screen, screen: screen))
    }
  }
}
