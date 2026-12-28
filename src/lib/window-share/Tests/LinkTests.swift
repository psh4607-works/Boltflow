// SPDX-License-Identifier: MIT

import XCTest

@testable import DeskflowWindows

final class LinkTests: XCTestCase {
  @MainActor func testDuplex() async throws {
    let host = Link()
    let peer = Link()
    defer {
      host.stop()
      peer.stop()
    }
    let received = expectation(description: "two independent channels both directions")
    received.expectedFulfillmentCount = 4
    let key = UUID().uuidString
    for (sender, recipient, tag) in [(host, peer, "A"), (peer, host, "B")] {
      sender.ready = {
        sender.send(Data(tag.utf8), video: false)
        sender.send(Data(repeating: tag.utf8.first!, count: 190000), video: true)
      }
      recipient.received = { video, bytes in
        XCTAssertEqual(bytes, Data(repeating: tag.utf8.first!, count: video ? 190000 : 1))
        received.fulfill()
      }
      sender.stopped = { XCTFail($0) }
    }
    try host.start(host: nil, key: key, port: 34860)
    try peer.start(host: "127.0.0.1", key: key, port: 34860)
    await fulfillment(of: [received], timeout: 3)
  }
}

extension LinkTests {
  @MainActor func testWrongKey() async throws {
    let host = Link()
    let peer = Link()
    defer {
      host.stop()
      peer.stop()
    }
    let denied = expectation(description: "wrong key refused")
    host.ready = { XCTFail() }
    peer.ready = { XCTFail() }
    host.stopped = { _ in denied.fulfill() }
    try host.start(host: nil, key: UUID().uuidString, port: 34862)
    try peer.start(host: "127.0.0.1", key: UUID().uuidString, port: 34862)
    await fulfillment(of: [denied], timeout: 3)
  }
}

extension LinkTests {
  @MainActor func testAutomaticCableReconnect() async throws {
    let server = Cable()
    let client = Cable()
    let key = UUID().uuidString
    defer {
      server.stop()
      client.stop()
    }
    func attach() { server.start(local: "127.0.0.1", host: nil, key: key, edge: .top, port: 34870) }
    attach()
    client.start(local: "127.0.0.1", host: "127.0.0.1", key: key, edge: .off, port: 34870)
    for _ in 0..<60 where client.edge == .off { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertEqual(server.edge, .top)
    XCTAssertEqual(client.edge, .bottom)
    server.stop()
    for _ in 0..<60 where client.edge != .off { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertEqual(client.edge, .off)
    attach()
    for _ in 0..<100 where client.edge == .off { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertEqual(client.edge, .bottom)
    client.stop()
    XCTAssertEqual(client.edge, .off)
  }
}
