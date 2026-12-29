// SPDX-License-Identifier: MIT

import Foundation
import Network

final class Link {
  private let queue: DispatchQueue
  private let files: Bool
  private var channelCount: Int { files ? 1 : 2 }
  init(fileQueue: DispatchQueue? = nil) {
    files = fileQueue != nil
    queue = fileQueue ?? .main
  }
  var received: (Bool, Data) -> Void = { _, _ in }
  var ready: () -> Void = {}
  var stopped: (String) -> Void = { _ in }
  private var listeners = [NWListener]()
  private var connections = [Bool: NWConnection]()
  private var active = Set<Bool>()
  private var closed = false
  private func parameters(key: String, video: Bool) -> NWParameters {
    let tls = NWProtocolTLS.Options()
    let options = tls.securityProtocolOptions
    let identity = Data((files ? "deskflow-files-1" : "deskflow-windows-1-\(video)").utf8)
    func dispatch(_ data: Data) -> dispatch_data_t {
      data.withUnsafeBytes { DispatchData(bytes: $0) as dispatch_data_t }
    }
    sec_protocol_options_add_pre_shared_key(
      options, dispatch(Data((key + (files ? "files" : String(video))).utf8)), dispatch(identity))
    sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: 0x00a8)!)
    sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
    sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.enableKeepalive = true
    tcp.keepaliveIdle = 10
    tcp.keepaliveCount = 3
    tcp.keepaliveInterval = 3
    let params = NWParameters(tls: tls, tcp: tcp)
    params.allowLocalEndpointReuse = true
    return params
  }
  func start(host: String?, key: String, port: UInt16 = 24860, local: String? = nil) throws {
    guard UUID(uuidString: key) != nil, port > 0, port < 65535 else { throw NWError.posix(.EINVAL) }
    for video in files ? [false] : [false, true] {
      let endpoint = NWEndpoint.Port(rawValue: port + (video ? 1 : 0))!
      let params = parameters(key: key, video: video)
      if let local {
        params.requiredLocalEndpoint = .hostPort(
          host: NWEndpoint.Host(local), port: host == nil ? endpoint : .any)
      }
      if let host {
        attach(NWConnection(host: NWEndpoint.Host(host), port: endpoint, using: params), video)
      } else {
        let listener = try NWListener(using: params, on: local == nil ? endpoint : .any)
        listener.newConnectionHandler = { [weak self] c in self?.attach(c, video) }
        listener.stateUpdateHandler = { [weak self] state in
          if case .failed(let error) = state { self?.fail(error.localizedDescription) }
        }
        listeners.append(listener)
        listener.start(queue: queue)
      }
    }
  }
  private func attach(_ c: NWConnection, _ video: Bool) {
    guard !closed, connections[video] == nil else {
      c.cancel()
      return
    }
    connections[video] = c
    c.stateUpdateHandler = { [weak self] state in
      guard let self, !self.closed else { return }
      switch state {
      case .ready:
        self.active.insert(video)
        if self.active.count == self.channelCount {
          for listener in self.listeners { listener.cancel() }
          if !self.files { self.read(true) }
          self.read(false)
          self.ready()
        }
      case .failed(let error), .waiting(let error): self.fail(error.localizedDescription)
      default: break
      }
    }
    c.start(queue: queue)
    queue.asyncAfter(deadline: .now() + 15) { [weak self] in
      if let self, self.active.count != self.channelCount { self.fail("Connection timeout") }
    }
  }
  private func limit(_ video: Bool) -> Int { files ? 524320 : (video ? Frame.maxBytes : 16384) }
  private func read(_ video: Bool, size: Int? = nil) {
    let n = size ?? 4
    connections[video]?.receive(minimumIncompleteLength: n, maximumLength: n) {
      [weak self] data, _, complete, error in
      guard let self, !self.closed else { return }
      guard let data, data.count == n, error == nil else {
        self.fail("Disconnected")
        return
      }
      if size == nil {
        let length = data.reduce(0) { ($0 << 8) | Int($1) }
        guard length > 0, length <= self.limit(video) else {
          self.fail("Invalid packet")
          return
        }
        self.read(video, size: length)
      } else {
        self.received(video, data)
        self.read(video)
      }
      if complete { self.fail("Disconnected") }
    }
  }
  func send(_ data: Data, video: Bool, done: @escaping () -> Void = {}) {
    guard active.count == channelCount, !data.isEmpty, data.count <= limit(video),
      let c = connections[video]
    else {
      done()
      return
    }
    let header = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
    c.send(
      content: header + data,
      completion: .contentProcessed { [weak self] error in
        done()
        if let error { self?.fail(error.localizedDescription) }
      })
  }
  private func fail(_ reason: String) {
    guard !closed else { return }
    stop()
    stopped(reason)
  }
  func stop() {
    closed = true
    active.removeAll()
    for connection in connections.values { connection.cancel() }
    connections.removeAll()
    for listener in listeners { listener.cancel() }
    listeners.removeAll()
  }
  deinit { stop() }
}
