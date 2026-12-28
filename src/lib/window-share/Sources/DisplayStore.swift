// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation

// Only the server writes current.json. The settings dialog writes a separate
// preference per physical display configuration, including closed-lid mode.
struct DisplayStore {
  var directory = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/DeskflowPersonal/Displays")
  var current: URL { directory.appendingPathComponent("current.json") }

  private struct Snapshot: Encodable {
    let map: DisplayMap
    let profile: String
    let pid: Int32
  }

  private struct Offset: Decodable {
    let x, y: Int
    let positions: [String: DisplayPosition]?
  }

  func preference(_ map: DisplayMap) -> URL {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let data = (try? encoder.encode(map)) ?? Data()
    let key = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent(key + ".json")
  }

  func resolve(_ initial: DisplayMap) -> DisplayMap {
    guard let data = try? Data(contentsOf: preference(initial)),
      let offset = try? JSONDecoder().decode(Offset.self, from: data)
    else { return initial }
    let proposed = DisplayMap(
      server: initial.server, client: initial.client, x: offset.x, y: offset.y,
      positions: offset.positions)
    return proposed.routes == nil ? initial : proposed
  }

  func publish(_ initial: DisplayMap) throws {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let snapshot = Snapshot(
      map: resolve(initial), profile: preference(initial).lastPathComponent, pid: getpid())
    try JSONEncoder().encode(snapshot).write(to: current, options: .atomic)
  }
}

@MainActor final class DisplayCoordinator {
  private let store: DisplayStore
  private var observer: DispatchSourceFileSystemObject?
  private var initial: DisplayMap?
  private var current: DisplayMap?
  private weak var session: Session?
  private var local: [Panel] = []
  private var remote: [Panel] = []
  private var edge: () -> Edge = { .off }
  var applied: (DisplayRoutes) -> Void = { _ in }

  init(store: DisplayStore = DisplayStore()) { self.store = store }

  func attach(_ connection: Session, server: Bool, side: @escaping () -> Edge) {
    session = connection
    edge = side
    if server {
      connection.screens = { [weak self, weak connection] panels in
        guard let self, let connection, connection === self.session, DisplayMap.valid(panels) else {
          return
        }
        self.remote = panels
        self.configure()
      }
    } else {
      connection.arrangement = { [weak self, weak connection] map in
        guard let self, let connection, connection === self.session, map.client == Panel.current,
          let routes = map.routes
        else { return }
        self.applied(routes)
      }
    }
  }

  func localChanged(_ panels: [Panel]) {
    local = panels
    configure()
  }

  private func configure() {
    guard let map = DisplayMap.automatic(server: local, client: remote, edge: edge()) else {
      return
    }
    initial = map
    update()
    guard observer == nil else { return }
    let fd = open(store.directory.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd, eventMask: .write, queue: .main)
    source.setEventHandler { [weak self] in self?.update() }
    source.setCancelHandler { close(fd) }
    observer = source
    source.resume()
  }

  private func update() {
    guard let initial else { return }
    let map = store.resolve(initial)
    guard map != current, let routes = map.routes else { return }
    current = map
    applied(routes)
    session?.send(.arrangement(map))
    do { try store.publish(initial) } catch {
      NSLog("Deskflow display settings unavailable: %@", error.localizedDescription)
    }
    NSLog(
      "Deskflow displays: %d server, %d client, offset %d,%d", map.server.count, map.client.count,
      map.x, map.y)
  }

  func stop() {
    observer?.cancel()
    observer = nil
    if current != nil { try? FileManager.default.removeItem(at: store.current) }
    initial = nil
    current = nil
    session = nil
    local = []
    remote = []
  }
}
