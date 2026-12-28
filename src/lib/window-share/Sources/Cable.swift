// SPDX-License-Identifier: MIT

import AppKit
import ScreenCaptureKit

@MainActor final class Cable {
  private(set) var edge = Edge.off
  private var current: Session?
  private var retry: DispatchWorkItem?
  private var delay = 0.5
  var edgeChanged: (Edge) -> Void = { _ in }
  private var displayObserver: NSObjectProtocol?
  var localChanged: ([Panel]) -> Void = { _ in }
  var prepare: (Session) -> Void = { _ in }

  func start(local: String, host: String?, key: String, edge: Edge, port: UInt16 = 24860) {
    stop()
    let session = Session()
    current = session
    prepare(session)
    session.onReady = { [weak self, weak session] in
      guard let self, let session, self.current === session else { return }
      self.delay = 0.5
      if host == nil { self.enable(edge) }
      let publish = { [weak self, weak session] in
        guard let self, let session, self.current === session, session.connected else { return }
        let panels = Panel.current
        if host == nil { self.localChanged(panels) } else { session.send(.screens(panels)) }
      }
      self.displayObserver = NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
      ) { _ in MainActor.assumeIsolated { publish() } }
      publish()
    }
    session.layout = { [weak self, weak session] side in
      guard host != nil, let self, let session, self.current === session, session.connected else {
        return
      }
      self.enable(side)
    }
    session.onClosed = { [weak self, weak session] reason in
      guard let self, let session, self.current === session else { return }
      self.stop()
      NSLog("Deskflow window channel disconnected: %@", reason)
      let work = DispatchWorkItem { [weak self] in
        self?.start(local: local, host: host, key: key, edge: edge, port: port)
      }
      self.retry = work
      DispatchQueue.main.asyncAfter(deadline: .now() + self.delay, execute: work)
      self.delay = min(10, self.delay * 2)
    }
    do { try session.connect(local: local, host: host, key: key, edge: edge, port: port) } catch {
      session.onClosed(error.localizedDescription)
    }
  }

  private func enable(_ side: Edge) {
    edge = side
    edgeChanged(side)
    NSLog("Deskflow window channel ready, edge=%@", String(describing: side))
  }
  func stop() {
    if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
    displayObserver = nil
    retry?.cancel()
    retry = nil
    current?.close()
    current = nil
    edge = .off
    edgeChanged(.off)
  }
}
