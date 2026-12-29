// SPDX-License-Identifier: MIT
import XCTest

@testable import DeskflowWindows

final class FileTransferTests: XCTestCase {
  private var root: URL!
  override func setUpWithError() throws {
    root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
  }
  override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

  func testNestedBatchKeepsBothAndStreamsData() throws {
    let source = root.appendingPathComponent("테스트 폴더")
    let empty = source.appendingPathComponent("empty")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    let big = Data(repeating: 0x55, count: 1_100_003)
    try big.write(to: source.appendingPathComponent("a.bin"))
    let zero = root.appendingPathComponent("zero.txt")
    try Data().write(to: zero)
    let plan = try FilePlan([zero, source])
    let sink = try FileSink(directory: root, bytes: plan.bytes, count: plan.items.count)
    let reader = FileReader(plan)
    var chunks = 0
    while let part = try reader.next() {
      switch part {
      case .entry(let entry): try sink.begin(entry)
      case .bytes(let data):
        XCTAssertLessThanOrEqual(data.count, 512 * 1024)
        try sink.append(data)
        chunks += 1
      }
    }
    XCTAssertGreaterThan(chunks, 2)
    let copies = try sink.finish()
    XCTAssertEqual(copies.map(\.lastPathComponent), ["zero 2.txt", "테스트 폴더 2"])
    XCTAssertEqual(try Data(contentsOf: copies[1].appendingPathComponent("a.bin")), big)
    XCTAssertTrue(
      FileManager.default.fileExists(atPath: copies[1].appendingPathComponent("empty").path))
    XCTAssertEqual(try Data(contentsOf: zero), Data())
  }

  func testInvalidPathsAndTruncatedTransfers() throws {
    for name in ["/absolute", "..", ".", "../x", "a/b", "a:b", "", "bad\0file"] {
      let sink = try FileSink(directory: root, bytes: 1, count: 1)
      XCTAssertThrowsError(try sink.begin(FileEntry(name: name, parent: nil, size: 1)))
    }
    do {
      let sink = try FileSink(directory: root, bytes: 3, count: 1)
      XCTAssertThrowsError(try sink.begin(FileEntry(name: "a", parent: 0, size: 3)))
      try sink.begin(FileEntry(name: "a", parent: nil, size: 3))
      XCTAssertThrowsError(try sink.append(Data(count: 4)))
      try sink.append(Data(count: 2))
      XCTAssertThrowsError(try sink.finish())
    }
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
  }

  func testNoLinksOrReplacedSources() throws {
    let src = root.appendingPathComponent("sample")
    try Data([42]).write(to: src)
    let link = root.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: src)
    XCTAssertThrowsError(try FilePlan([link]))
    let plan = try FilePlan([src])
    try FileManager.default.removeItem(at: src)
    try FileManager.default.createSymbolicLink(at: src, withDestinationURL: link)
    let reader = FileReader(plan)
    XCTAssertThrowsError(try reader.next())
  }
}

extension FileTransferTests {
  @MainActor func testDuplexAndCancellation() async throws {
    let a = FileChannel()
    let b = FileChannel()
    let key = UUID().uuidString
    let file = root.appendingPathComponent("sample")
    let payload = Data(repeating: 193, count: 4_100_001)
    try payload.write(to: file)
    let ready = expectation(description: "both ready")
    ready.expectedFulfillmentCount = 2
    for channel in [a, b] {
      channel.connected = { if $0 { ready.fulfill() } }
      channel.signal = { [weak channel] in
        if case .request(_, let id) = $0 { channel?.upload([file], id: id) }
      }
    }
    defer {
      a.stop()
      b.stop()
    }
    a.start(local: "127.0.0.1", host: nil, key: key, port: 34865)
    b.start(local: "127.0.0.1", host: "127.0.0.1", key: key, port: 34865)
    await fulfillment(of: [ready], timeout: 6)
    let done = expectation(description: "bidirectional")
    done.expectedFulfillmentCount = 4
    for channel in [a, b] {
      channel.status = { _, state in
        if case .completed = state { done.fulfill() }
        if case .failed(let msg) = state { XCTFail(msg) }
      }
    }
    a.request(UUID(), to: root, id: UUID())
    b.request(UUID(), to: root, id: UUID())
    await fulfillment(of: [done], timeout: 8)
    for name in ["sample 2", "sample 3"] {
      XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(name)), payload)
    }
    let cancelled = expectation(description: "cancel")
    cancelled.expectedFulfillmentCount = 2
    let id = UUID()
    a.status = { _, state in if case .cancelled = state { cancelled.fulfill() } }
    b.signal = { _ in }  // Finder has not yet answered the request.
    b.status = { _, state in
      if case .cancelled = state { cancelled.fulfill() }
      if case .progress = state { XCTFail("Cancelled upload restarted") }
    }
    a.request(UUID(), to: root, id: id)
    a.cancel(id)
    await fulfillment(of: [cancelled], timeout: 3)
    b.upload([file], id: id)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 3)
  }
}

extension FileTransferTests {
  func testSeamNeedsFileAndOppositeRelease() {
    let gate = FileDragGate()
    let id = UUID()
    XCTAssertFalse(gate.ready(fromServer: true))
    for server in [true, false] {
      gate.arm(id, server: server)
      XCTAssertNil(gate.cross(fromServer: !server))
      XCTAssertNil(gate.release(onServer: !server))
      gate.arm(id, server: server)
      XCTAssertEqual(gate.cross(fromServer: server), id)
      XCTAssertNil(gate.cross(fromServer: server))
      XCTAssertEqual(gate.release(onServer: !server), id)
      XCTAssertNil(gate.release(onServer: !server))
      gate.arm(id, server: server)
      gate.clear()
      XCTAssertNil(gate.cross(fromServer: server))
    }
  }
}

extension FileTransferTests {
  func testSeparatorWithCombiningMarkIsNotAFileName() {
    XCTAssertFalse(FileEntry(name: "nested/\u{0301}file", parent: nil, size: 0).valid)
  }

  func testModifiedFileIsNotPublished() throws {
    let file = root.appendingPathComponent("changing.bin")
    try Data(count: 700_000).write(to: file)
    let reader = FileReader(try FilePlan([file]))
    _ = try reader.next()
    _ = try reader.next()
    let other = try FileHandle(forWritingTo: file)
    try other.truncate(atOffset: 800_000)
    try other.close()
    XCTAssertThrowsError(try reader.next())
  }

  func testZeroLengthAndDisconnectCleanup() throws {
    do {
      let sink = try FileSink(directory: root, bytes: 20, count: 2)
      try sink.begin(FileEntry(name: "empty", parent: nil, size: 0))
      try sink.begin(FileEntry(name: "partial", parent: nil, size: 20))
      try sink.append(Data(count: 8))
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
  }
}
