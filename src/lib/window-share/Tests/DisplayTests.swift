// SPDX-License-Identifier: MIT
import XCTest

@testable import DeskflowWindows

final class DisplayTests: XCTestCase {
  func testPeerCanAdvertiseSeparateDisplayFrames() throws {
    let packet =
      #"{"screens":{"_0":[{"id":"external","name":"External","x":0,"y":0,"w":2560,"h":1440},{"id":"builtIn","name":"Internal","x":-1512,"y":0,"w":1512,"h":982}]}}"#
    let command = try JSONDecoder().decode(Control.self, from: Data(packet.utf8))
    let encoded = try JSONEncoder().encode(command)
    XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("builtIn"))
  }

  func testLandingPreservesSpecificMonitor() throws {
    let packet = #"{"edge":3,"fraction":0.25,"display":"builtIn"}"#
    let landing = try JSONDecoder().decode(Landing.self, from: Data(packet.utf8))
    let encoded = try JSONEncoder().encode(landing)
    XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("builtIn"))
  }
}

extension DisplayTests {
  @MainActor func testClientReportsDisplaysOnConnection() async throws {
    let host = Cable()
    let peer = Cable()
    let key = UUID().uuidString
    defer {
      host.stop()
      peer.stop()
    }
    let received = expectation(description: "client display list")
    host.prepare = { session in
      session.screens = { list in
        XCTAssertFalse(list.isEmpty)
        received.fulfill()
      }
    }
    host.start(local: "127.0.0.1", host: nil, key: key, edge: .top, port: 34872)
    peer.start(local: "127.0.0.1", host: "127.0.0.1", key: key, edge: .off, port: 34872)
    await fulfillment(of: [received], timeout: 2)
  }
}

extension DisplayTests {
  static let server = [Panel(id: "S", name: "Server", x: 0, y: 0, w: 2056, h: 1329)]
  static let client = [
    Panel(id: "C1", name: "External", x: 0, y: 0, w: 2560, h: 1440),
    Panel(id: "C2", name: "Internal", x: -1512, y: 0, w: 1512, h: 982),
  ]
  func testSteppedBoundaryAndReverseTravel() throws {
    let map = DisplayMap(server: Self.server, client: Self.client, x: 2056, y: -982)
    let routes = try XCTUnwrap(map.routes)
    let up = try XCTUnwrap(routes.crossing(fromServer: true, point: CGPoint(x: 600, y: 0)))
    XCTAssertEqual(up.landing.display, "C2")
    XCTAssertEqual(up.point, CGPoint(x: -1456, y: 980))
    XCTAssertEqual(up.landing.fraction, 56.0 / 1512, accuracy: 0.0001)
    XCTAssertNil(routes.crossing(fromServer: true, point: CGPoint(x: 543, y: 0)))
    let right = try XCTUnwrap(routes.crossing(fromServer: true, point: CGPoint(x: 2055, y: 100)))
    XCTAssertEqual(right.landing.display, "C1")
    XCTAssertEqual(right.point, CGPoint(x: 1, y: 1082))
    XCTAssertNil(routes.crossing(fromServer: true, point: CGPoint(x: 2055, y: 458)))
    let down = try XCTUnwrap(routes.crossing(fromServer: false, point: CGPoint(x: -1456, y: 981)))
    XCTAssertEqual(down.point, CGPoint(x: 600, y: 1))
    XCTAssertEqual(down.landing.display, "S")
    XCTAssertNil(routes.crossing(fromServer: false, point: CGPoint(x: 50, y: 1439)))
    XCTAssertEqual(
      routes.clientMotion(from: CGPoint(x: -200, y: 975), to: CGPoint(x: -201, y: 990)).point,
      CGPoint(x: -201, y: 981))
    XCTAssertEqual(
      routes.clientMotion(from: CGPoint(x: -2, y: 340), to: CGPoint(x: 8, y: 342)).point,
      CGPoint(x: 8, y: 342))
  }

  func testInvalidLayoutsAndDisplayRemoval() {
    for (x, y) in [(0, 0), (2056 + 1512, 1329), (0, 1400)] {
      XCTAssertNil(DisplayMap(server: Self.server, client: Self.client, x: x, y: y).routes)
    }
    let single = DisplayMap.automatic(server: Self.server, client: [Self.client[0]], edge: .top)
    XCTAssertEqual(single?.x, -252)
    XCTAssertEqual(single?.y, -1440)
    XCTAssertNil(DisplayMap.automatic(server: Self.server, client: [], edge: .top))
  }

  func testDragOnlyAcrossContact() {
    let map = DisplayMap(server: Self.server, client: Self.client, x: 2056, y: -982)
    let drag = EdgeDrag()
    drag.routes = map.routes
    drag.fromServer = true
    var destinations: [String] = []
    drag.drop = { _, landing in destinations.append(landing.display ?? "unknown") }
    for x in [530, 600] {
      let start = Target(id: 1, pid: 42, bounds: CGRect(x: 400, y: 240, width: 420, height: 400))
      let end = Target(id: 1, pid: 42, bounds: start.bounds.offsetBy(dx: 0, dy: -210))
      drag.observe(
        .leftMouseDown, point: CGPoint(x: x, y: 252), screen: Self.server[0].rect, side: .top
      ) { [start] }
      drag.observe(
        .leftMouseDragged, point: CGPoint(x: x, y: 2), screen: Self.server[0].rect, side: .top
      ) { [end] }
    }
    XCTAssertEqual(destinations, ["C2"])
  }
}

extension DisplayTests {
  func testCursorStaysOnConnectedClientUntilLeavingContact() throws {
    let map = DisplayMap(server: Self.server, client: Self.client, x: 2056, y: -982)
    let routes = try XCTUnwrap(map.routes)
    let cursor = CursorRouting()
    cursor.set(42, routes)
    var x: Int32 = -1456
    var y: Int32 = 981
    var tx: Int32 = 0
    var ty: Int32 = 0
    func move(_ token: UInt) -> Int32 {
      cursor.move(token, false, -1456, 979, &x, &y, &tx, &ty)
    }
    XCTAssertEqual(move(42), 0)
    y = 996
    XCTAssertEqual(move(42), 4)
    XCTAssertEqual([x, y, tx, ty], [-1456, 981, 600, 1])
    x = 32
    y = 1500
    XCTAssertEqual(move(42), 0)
    cursor.clear(42)
    XCTAssertEqual(move(42), -1)
  }

  func testLayoutPreferencesAndLidChanges() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = DisplayStore(directory: dir)
    let initial = try XCTUnwrap(
      DisplayMap.automatic(server: Self.server, client: Self.client, edge: .top))
    try store.publish(initial)
    let url = store.preference(initial)
    try Data(#"{"x":2056,"y":-982}"#.utf8).write(to: url)
    XCTAssertEqual(store.resolve(initial).x, 2056)
    let single = try XCTUnwrap(
      DisplayMap.automatic(server: Self.server, client: [Self.client[0]], edge: .top))
    XCTAssertEqual(store.resolve(single), single)
    try Data(#"{"x":0,"y":0}"#.utf8).write(to: url)
    XCTAssertEqual(store.resolve(initial), initial)
  }
}

extension DisplayTests {
  @MainActor func testLiveArrangementUpdateOnExistingConnection() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = DisplayStore(directory: dir)
    let coordinator = DisplayCoordinator(store: store)
    let host = Cable()
    let peer = Cable()
    let key = UUID().uuidString
    defer {
      host.stop()
      peer.stop()
      coordinator.stop()
      try? FileManager.default.removeItem(at: dir)
    }
    let initial = expectation(description: "initial map on client")
    let changed = expectation(description: "edited arrangement reaches client")
    var connections = 0
    var maps: [DisplayMap] = []
    host.prepare = { session in
      connections += 1
      coordinator.attach(session, server: true, side: { .top })
    }
    host.localChanged = { _ in coordinator.localChanged(Self.server) }
    peer.prepare = { session in
      session.arrangement = { map in
        maps.append(map)
        if maps.count == 1 { initial.fulfill() }
        if maps.count == 2 { changed.fulfill() }
      }
    }
    host.start(local: "127.0.0.1", host: nil, key: key, edge: .top, port: 34874)
    peer.start(local: "127.0.0.1", host: "127.0.0.1", key: key, edge: .off, port: 34874)
    await fulfillment(of: [initial], timeout: 2)
    let map = try XCTUnwrap(maps.first)
    let data = try JSONEncoder().encode(["x": map.x + 30, "y": map.y])
    try data.write(to: store.preference(map), options: .atomic)
    await fulfillment(of: [changed], timeout: 2)
    XCTAssertEqual(maps.last?.x, map.x + 30)
    XCTAssertEqual(connections, 1)
    XCTAssertTrue(FileManager.default.fileExists(atPath: store.current.path))
    coordinator.stop()
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.current.path))
  }
}

extension DisplayTests {
  @MainActor func testRemovedDisplayCannotRedirectAVideoToMainScreen() {
    let session = Session()
    session.handle(
      .open(UUID(), "fixture", Landing(edge: .top, fraction: 0.5, display: "disconnected")))
    XCTAssertNil(session.remote)
  }
}

extension DisplayTests {
  func testSeparateClientDisplaysAboveAndLeft() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = DisplayStore(directory: dir)
    let initial = try XCTUnwrap(
      DisplayMap.automatic(server: Self.server, client: Self.client, edge: .top))
    try store.publish(initial)
    let custom =
      #"{"x":-252,"y":-1440,"positions":{"C1":{"x":-252,"y":-1440},"C2":{"x":-1512,"y":173}}}"#
    try Data(custom.utf8).write(to: store.preference(initial))
    let map = store.resolve(initial)
    let routes = try XCTUnwrap(map.routes)
    XCTAssertEqual(
      routes.crossing(fromServer: true, point: CGPoint(x: 500, y: 0))?.landing.display, "C1")
    XCTAssertNil(routes.crossing(fromServer: true, point: CGPoint(x: 0, y: 172)))
    let left = routes.crossing(fromServer: true, point: CGPoint(x: 0, y: 500))
    XCTAssertEqual(left?.landing.display, "C2")
    XCTAssertEqual(left?.point, CGPoint(x: -2, y: 327))
    let cursor = CursorRouting()
    cursor.set(44, routes)
    var x: Int32 = 6
    var y: Int32 = 327
    var tx: Int32 = 0
    var ty: Int32 = 0
    XCTAssertEqual(cursor.move(44, false, -2, 327, &x, &y, &tx, &ty), 2)
    XCTAssertEqual([x, y, tx, ty], [-1, 327, 1, 500])
    x = -12
    y = 655
    XCTAssertEqual(cursor.move(44, false, 2, 655, &x, &y, &tx, &ty), 0)
    XCTAssertEqual(x, 0)
    let drag = EdgeDrag()
    drag.routes = routes
    drag.fromServer = true
    var opened: [String] = []
    drag.drop = { _, landing in opened.append(landing.display ?? "") }
    let start = Target(id: 1, pid: 42, bounds: CGRect(x: 210, y: 485, width: 360, height: 300))
    let end = Target(id: 1, pid: 42, bounds: start.bounds.offsetBy(dx: -246, dy: 0))
    drag.observe(.leftMouseDown, point: CGPoint(x: 250, y: 500), screen: .zero, side: .top) {
      [start]
    }
    drag.observe(.leftMouseDragged, point: CGPoint(x: 3, y: 500), screen: .zero, side: .top) {
      [end]
    }
    XCTAssertEqual(opened, ["C2"])
  }
}
