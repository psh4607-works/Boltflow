// SPDX-License-Identifier: MIT
import Foundation

enum FileSignal: Codable {
  case acceptsFiles(Bool)
  case offer(UUID, Int, Bool)
  case withdraw(UUID)
  case cross(UUID, preview: [DragItem]? = nil)
  case drop(UUID, CGPoint)
  case request(UUID, UUID)
}

private enum FileHeader: Codable {
  case signal(FileSignal)
  case start(UUID, Int64, Int)
  case entry(UUID, FileEntry)
  case end(UUID)
  case committed(UUID, Int)
  case cancel(UUID)
  case failed(UUID)
}

enum TransferStatus {
  case progress(Int64, Int64)
  case completed(Int)
  case cancelled
  case failed(String)
}

// A serial queue confines link state and bounds both send and receive buffers.
// The receiver chooses the destination before requesting an opaque offer ID.
final class FileChannel {
  private let queue = DispatchQueue(label: "deskflow.files", qos: .utility)
  private var link: Link?
  private var online = false
  private var sending: UUID?
  private var receiving: UUID?
  private var directory: URL?
  private var sink: FileSink?
  private var sent: Int64 = 0
  private var lastActivity = [UUID: Date]()
  private var lastReport = [UUID: Date]()
  private var scan: Task<Void, Never>?
  var connected: (Bool) -> Void = { _ in }
  var signal: (FileSignal) -> Void = { _ in }
  var status: (UUID, TransferStatus) -> Void = { _, _ in }

  func start(local: String, host: String?, key: String, port: UInt16 = 24862) {
    queue.async { self.connect(local, host, key, port) }
  }

  private func connect(_ local: String, _ host: String?, _ key: String, _ port: UInt16) {
    let socket = Link(fileQueue: queue)
    link = socket
    socket.ready = { [weak self] in
      self?.online = true
      DispatchQueue.main.async { [weak self] in self?.connected(true) }
    }
    socket.received = { [weak self] _, data in self?.receive(data) }
    socket.stopped = { [weak self, weak socket] _ in
      guard let self, let socket, self.link === socket else { return }
      self.reset()
      self.queue.asyncAfter(deadline: .now() + 2) { [weak self, weak socket] in
        guard let self, let socket, self.link === socket else { return }
        self.connect(local, host, key, port)
      }
    }
    do { try socket.start(host: host, key: key, port: port, local: local) } catch {
      socket.stop()
      socket.stopped("unavailable")
    }
  }

  func stop() {
    queue.async {
      self.link?.stop()
      self.link = nil
      self.reset()
    }
  }

  private func reset() {
    online = false
    if let id = receiving { end(id, .cancelled) }
    if let id = sending { end(id, .cancelled) }
    DispatchQueue.main.async { [weak self] in self?.connected(false) }
  }

  func publish(_ event: FileSignal) { queue.async { self.send(.signal(event)) } }
  func request(_ offer: UUID, to directory: URL, id: UUID) {
    queue.async {
      guard self.online, self.receiving == nil, self.sending != id else {
        self.report(id, .failed(translate("WindowShare", "Waiting for the receiver or disconnected.")))
        return
      }
      self.directory = directory
      self.receiving = id
      self.watch(id)
      self.send(.signal(.request(offer, id)))
    }
  }

  func upload(_ urls: [URL], id: UUID) {
    queue.async {
      // A cancellation can arrive while Finder is resolving the offer on main.
      guard self.online, self.sending == id else { return }
      self.sent = 0
      self.progress(id, 0, 0)
      self.scan = Task.detached(priority: .utility) {
        let result = Result { try FilePlan(urls, cancelled: { Task.isCancelled }) }
        self.finishScan(result, id)
      }
    }
  }

  private func finishScan(_ result: Result<FilePlan, Error>, _ id: UUID) {
    queue.async {
      guard self.sending == id, self.scan?.isCancelled == false else { return }
      self.scan = nil
      do {
        let plan = try result.get()
        self.send(.start(id, plan.bytes, plan.items.count))
        self.pump(FileReader(plan), id)
      } catch { self.fail(id, error) }
    }
  }

  private func pump(_ reader: FileReader, _ id: UUID) {
    guard online, sending == id else { return }
    do {
      let next: () -> Void = { [weak self] in self?.pump(reader, id) }
      lastActivity[id] = Date()
      switch try reader.next() {
      case .entry(let entry): send(.entry(id, entry), done: next)
      case .bytes(let chunk):
        sent += Int64(chunk.count)
        progress(id, sent, reader.plan.bytes)
        var data = Data([1])
        var uuid = id.uuid
        withUnsafeBytes(of: &uuid) { data.append(contentsOf: $0) }
        data.append(chunk)
        link?.send(data, video: false, done: next)
      case nil:
        send(.end(id))
      }
    } catch { fail(id, error) }
  }

  private func receive(_ data: Data) {
    guard let type = data.first else { return }
    do {
      if type == 1 {
        guard data.count > 17, let id = receiving, let sink else { return }
        var uuid = id.uuid
        guard withUnsafeBytes(of: &uuid, { data.dropFirst().prefix(16).elementsEqual($0) }) else {
          return
        }
        try sink.append(data.dropFirst(17))
        progress(id, sink.written, sink.bytes)
        return
      }
      guard type == 0, data.count <= 16384 else { throw TransferFailure.invalid }
      switch try JSONDecoder().decode(FileHeader.self, from: data.dropFirst()) {
      case .signal(let event):
        if case .request(_, let id) = event {
          guard sending == nil, receiving != id else {
            send(.failed(id))
            return
          }
          sending = id
          watch(id)
        }
        DispatchQueue.main.async { [weak self] in self?.signal(event) }
      case .cancel(let id): end(id, .cancelled)
      case .committed(let id, let count):
        if sending == id { end(id, .completed(count)) }
      case .failed(let id): end(id, .failed(translate("WindowShare", "The other Mac cannot send the files. Check the source and permissions.")))
      case .start(let id, let bytes, let count):
        guard id == receiving, let directory, sink == nil else { return }
        sink = try FileSink(directory: directory, bytes: bytes, count: count)
        progress(id, 0, bytes)
      case .entry(let id, let entry):
        guard id == receiving, let sink else { return }
        try sink.begin(entry)
        progress(id, sink.written, sink.bytes)
      case .end(let id):
        guard id == receiving, let sink else { return }
        let result = try sink.finish()
        send(.committed(id, result.count))
        end(id, .completed(result.count))
      }
    } catch { if let id = receiving { fail(id, error) } }
  }

  private func watch(_ id: UUID) {
    lastActivity[id] = Date()
    queue.asyncAfter(deadline: .now() + 60) { [weak self] in
      guard let self, let last = self.lastActivity[id] else { return }
      if Date().timeIntervalSince(last) >= 59 {
        self.fail(id, TransferFailure.timeout)
      } else {
        self.watch(id)
      }
    }
  }

  func cancel(_ id: UUID) {
    queue.async {
      self.send(.cancel(id))
      self.end(id, .cancelled)
    }
  }

  private func fail(_ id: UUID, _ error: Error) {
    send(.failed(id))
    end(id, .failed(error.localizedDescription))
  }

  private func end(_ id: UUID, _ state: TransferStatus) {
    if id == receiving {
      sink = nil
      receiving = nil
      directory = nil
    } else if id == sending {
      scan?.cancel()
      scan = nil
      sending = nil
    } else {
      return
    }
    lastReport[id] = nil
    lastActivity[id] = nil
    report(id, state)
  }

  private func report(_ id: UUID, _ state: TransferStatus) {
    DispatchQueue.main.async { [weak self] in self?.status(id, state) }
  }

  private func progress(_ id: UUID, _ current: Int64, _ total: Int64) {
    let now = Date()
    lastActivity[id] = now
    if let last = lastReport[id], now.timeIntervalSince(last) < 0.1 { return }
    lastReport[id] = now
    report(id, .progress(current, total))
  }

  private func send(_ header: FileHeader, done: @escaping () -> Void = {}) {
    guard online, let payload = try? JSONEncoder().encode(header) else { return }
    link?.send(Data([0]) + payload, video: false, done: done)
  }
}
