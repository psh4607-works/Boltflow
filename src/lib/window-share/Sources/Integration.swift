// SPDX-License-Identifier: MIT

import AppKit
import ScreenCaptureKit

// Swift owns AppKit objects on the main queue. Copy the temporary socket
// credentials before returning to Deskflow's event thread.
@_cdecl("deskflowWindowStart")
public func deskflowWindowStart(
  _ token: UInt, _ local: UnsafePointer<CChar>, _ peer: UnsafePointer<CChar>,
  _ secret: UnsafePointer<CChar>, _ side: Int32, _ files: Int32
) {
  guard let edge = Edge(rawValue: Int(side)) else { return }
  let address = String(cString: local)
  let host = edge == .off ? String(cString: peer) : nil
  let key = String(cString: secret)
  DispatchQueue.main.async {
    let owner = WindowTransfer.shared
    owner.cable.stop()
    owner.server = host == nil
    owner.token = token
    FinderTransfer.shared.start(local: address, host: host, key: key, permissions: files)
    owner.cable.start(local: address, host: host, key: key, edge: edge)
  }
}

@_cdecl("deskflowWindowStop")
public func deskflowWindowStop(_ token: UInt) {
  CursorRouting.shared.clear(token)
  DispatchQueue.main.async {
    let owner = WindowTransfer.shared
    if owner.token == token {
      FinderTransfer.shared.stop()
      owner.cable.stop()
      owner.token = nil
      CursorRouting.shared.clear(token)
    }
  }
}

@MainActor private final class WindowTransfer: NSObject {
  static let shared = WindowTransfer()
  let cable = Cable()
  var token: UInt?
  var server = false
  private let displays = DisplayCoordinator()
  private let drag = EdgeDrag()
  private lazy var viewer = Viewer()
  private var indicator: NSStatusItem?
  private weak var active: Session?
  private var pending: Task<Void, Never>?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage), name: .boltflowLanguageChanged, object: nil)
    cable.edgeChanged = { [weak self] edge in
      self?.pending?.cancel()
      guard let self else { return }
      if edge == .off {
        self.indicate(false)
        self.displays.stop()
        self.drag.routes = nil
        self.drag.watch(.off)
      }
    }
    cable.localChanged = { [weak self] panels in self?.displays.localChanged(panels) }
    displays.applied = { [weak self] routes in
      guard let self, let token else { return }
      if server { CursorRouting.shared.set(token, routes) }
      pending?.cancel()
      drag.fromServer = server
      drag.routes = routes
      drag.watch(cable.edge)
      viewer.routes = routes
      viewer.fromServer = server
    }
    cable.prepare = { [weak self] session in self?.prepare(session) }
    drag.drop = { [weak self] target, landing in self?.share(target, landing) }
  }

  private func prepare(_ session: Session) {
    active = session
    displays.attach(session, server: server, side: { [weak self] in self?.cable.edge ?? .off })
    session.allowInput = true
    session.display = { [weak self, weak session] frame, title in
      self?.viewer.show(frame, title, landing: session?.landing)
    }
    session.hide = { [weak self] in self?.viewer.reset() }
    viewer.dismiss = { [weak session] in session?.dismiss() }
    viewer.send = { [weak session] action in session?.control(action) }
    session.status = { [weak self, weak session] _ in self?.indicate(session?.source != nil) }
  }

  private func indicate(_ sharing: Bool) {
    if let indicator {
      NSStatusBar.system.removeStatusItem(indicator)
      self.indicator = nil
    }
    guard sharing else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = #selector(stopSharing)
    indicator = item
    updateLanguage()
  }

  @objc private func updateLanguage() {
    indicator?.button?.title = "Boltflow • " + translate("WindowShare", "Stop Sharing")
  }

  @objc private func stopSharing() {
    pending?.cancel()
    active?.finish()
  }

  private func share(_ target: Target, _ landing: Landing) {
    guard let session = active, session.connected else { return }
    pending?.cancel()
    pending = Task { [weak self, weak session] in
      do {
        NSLog("Deskflow window drag reached %@", String(describing: landing.edge))
        let list = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        guard !Task.isCancelled, let session, session === self?.active, session.connected,
          let window = list.windows.first(where: {
            $0.windowID == target.id && $0.owningApplication?.processID == target.pid
              && $0.windowLayer == 0
          })
        else { return }
        session.share(window, landing: landing)
        guard let id = session.source?.id else { return }
        let parking = WindowParking(target: target) { [weak session] in
          if session?.source?.id == id { session?.finish() }
        }
        session.firstFrameReceived = { parking.firstFrameReceived() }
        session.sharingEnded = { parking.restore() }
      } catch {
        NSLog("Deskflow window capture unavailable: %@", error.localizedDescription)
      }
    }
  }
}
