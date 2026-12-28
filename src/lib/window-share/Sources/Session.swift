// SPDX-License-Identifier: MIT

import AppKit
import ScreenCaptureKit

final class Session {
  private(set) var remote: UUID?
  private var title = ""
  private(set) var source: Capture?
  private var starting = false
  private var meter = StreamMeter()
  private var sent: (time: Double, bytes: Int)?
  var report: (String) -> Void = { _ in }
  private let decode = DispatchQueue(label: "windows.decode", qos: .userInteractive)
  private let link = Link()
  var display: (Frame, String) -> Void = { _, _ in }
  var hide: () -> Void = {}
  private let input = WindowInput()
  var status: (String) -> Void = { _ in }
  var connected = false
  var allowInput = false

  var firstFrameReceived: () -> Void = {}
  var sharingEnded: () -> Void = {}
  var onReady: () -> Void = {}
  var onClosed: (String) -> Void = { _ in }
  var screens: ([Panel]) -> Void = { _ in }
  var arrangement: (DisplayMap) -> Void = { _ in }
  var layout: (Edge) -> Void = { _ in }
  func connect(local: String, host: String?, key: String, edge: Edge, port: UInt16) throws {
    link.ready = { [weak self] in
      self?.connected = true
      if host == nil { self?.send(.layout(edge.opposite)) }
      self?.onReady()
    }
    link.stopped = { [weak self] reason in
      self?.close()
      self?.onClosed(reason)
    }
    link.received = { [weak self] video, data in
      guard let self else { return }
      if video {
        self.decode.async { [weak self] in
          let result = Frame.decode(data)
          DispatchQueue.main.async { [weak self] in
            if let result {
              self?.show(result)
            } else {
              self?.close()
              self?.onClosed("Invalid frame")
            }
          }
        }
      } else if let command = try? JSONDecoder().decode(Control.self, from: data) {
        self.handle(command)
      }
    }
    try link.start(host: host, key: key, port: port, local: local)
  }
  func send(_ command: Control) {
    if let data = try? JSONEncoder().encode(command) { link.send(data, video: false) }
  }
  private(set) var landing: Landing?
  func share(_ window: SCWindow, landing: Landing? = nil) {
    guard connected, window.owningApplication?.processID != getpid() else { return }
    finish()
    let capture = Capture(window)
    source = capture
    capture.output = { [weak self, weak capture] data in
      guard let self, let capture, self.source === capture else { return }
      self.sent = (CACurrentMediaTime(), data.count)
      self.link.send(data, video: true)
    }
    capture.failure = { [weak self, weak capture] reason in
      guard let self, let capture, self.source === capture else { return }
      NSLog("Deskflow window stream stopped: %@", reason)
      self.finish()
      self.status(reason)
    }
    send(.open(capture.id, String(window.label.prefix(160)), landing))
    status("Sharing " + window.label)
  }
  func finish() {
    input.release()
    if let source {
      send(.end(source.id))
      source.stop()
      self.source = nil
      firstFrameReceived = {}
      sharingEnded()
      sharingEnded = {}
      starting = false
      sent = nil
      meter = StreamMeter()
      report("")
      if connected { status("Sharing stopped") }
    }
  }
  func dismiss() {
    if let remote {
      send(.dismiss(remote))
      self.remote = nil
      hide()
    }
  }
  func control(_ action: Action) {
    if let remote { send(.input(remote, action)) }
  }
  func close() {
    connected = false
    link.stop()
    finish()
    remote = nil
    hide()
  }
  func handle(_ command: Control) {
    switch command {
    case .screens(let panels): screens(panels)
    case .arrangement(let map): arrangement(map)
    case .layout(let edge): layout(edge)
    case .open(let id, let name, let placement):
      if let idToShow = placement?.display,
        !NSScreen.screens.contains(where: { $0.panelID == idToShow })
      {
        send(.dismiss(id))
        return
      }
      landing = placement
      hide()
      remote = id
      title = String(name.prefix(160))
      send(.accept(id))
    case .accept(let id):
      guard let source, source.id == id, !starting else { return }
      starting = true
      Task { @MainActor [weak self] in
        guard self?.source === source else { return }
        do {
          try await source.start()
          if self?.source !== source { source.stop() }
        } catch { source.failure(error.localizedDescription) }
      }
    case .end(let id):
      if remote == id {
        remote = nil
        hide()
      }
    case .dismiss(let id):
      if source?.id == id { finish() }
    case .ack(let id):
      guard source?.id == id, let sent else { return }
      self.sent = nil
      let received = firstFrameReceived
      firstFrameReceived = {}
      received()
      if let summary = meter.record(bytes: sent.bytes, sent: sent.time, ack: CACurrentMediaTime()) {
        report(summary)
      }
      source?.acknowledge()
    case .input(let id, let action):
      if allowInput, let source, source.id == id {
        input.deliver(action, to: Target.resolve(action, for: source.window))
      }
    }
  }
  func show(_ frame: Frame) {
    guard frame.id == remote else { return }
    display(frame, title)
    send(.ack(frame.id))
  }
}

extension SCWindow {
  var label: String { (owningApplication?.applicationName ?? "App") + " — " + (title ?? "") }
}
