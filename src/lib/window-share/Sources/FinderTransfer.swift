// SPDX-License-Identifier: MIT
import AppKit

struct FinderDrag {
  let id: UUID
  let number: Int64
  let clicks: Int64
  private(set) var cancelled = false
  private(set) var released = false
  private static let cancelTag: Int64 = 0x4446_4644

  static func isCleanup(_ event: CGEvent) -> Bool {
    event.getIntegerValueField(.eventSourceUserData) == cancelTag
  }

  mutating func cancel(_ offer: UUID) -> [CGEvent] {
    guard offer == id, !cancelled,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)
    else { return [] }
    for event in [down, up] {
      event.flags = []
      event.setIntegerValueField(.eventSourceUserData, value: Self.cancelTag)
    }
    cancelled = true
    return [down, up]
  }

  mutating func end(_ offer: UUID, at point: CGPoint) -> [CGEvent] {
    guard offer == id, !released else { return [] }
    let escape = cancel(offer)
    guard cancelled,
      let up = CGEvent(
        mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point,
        mouseButton: .left)
    else { return escape }
    up.flags = []
    up.setIntegerValueField(.mouseEventNumber, value: number)
    up.setIntegerValueField(.mouseEventClickState, value: clicks)
    up.setIntegerValueField(.eventSourceUserData, value: Self.cancelTag)
    released = true
    return escape + [up]
  }
}

// Only the server decides that a physical seam was crossed. Its input thread
// must not wait for AppKit, the pasteboard, the network or disk I/O.
final class FileDragGate {
  static let shared = FileDragGate()
  private let lock = NSLock()
  private enum Phase { case armed, crossed, released }
  private var current: (id: UUID, server: Bool, phase: Phase)?
  func arm(_ id: UUID, server: Bool) { lock.withLock { current = (id, server, .armed) } }
  func clear(_ id: UUID? = nil) {
    lock.withLock { if id == nil || current?.id == id { current = nil } }
  }
  func ready(fromServer: Bool) -> Bool {
    lock.withLock { current?.server == fromServer && current?.phase == .armed }
  }
  func cross(fromServer: Bool) -> UUID? {
    lock.withLock {
      guard let drag = current, drag.server == fromServer, drag.phase == .armed else { return nil }
      current?.phase = .crossed
      return drag.id
    }
  }
  func hasCrossed(_ id: UUID) -> Bool {
    lock.withLock { current?.id == id && current?.phase != .armed }
  }
  func release(onServer: Bool) -> UUID? {
    lock.withLock {
      if current?.phase == .armed { current = nil }
      guard let drag = current, drag.phase == .crossed, drag.server != onServer else { return nil }
      // Preserve the identity until the main queue drains the drop or disconnect.
      current?.phase = .released
      return drag.id
    }
  }
}

@_cdecl("deskflowFileDrag")
public func deskflowFileDrag(_ event: Int32, _ primary: Int32, _ x: Int32, _ y: Int32) -> Int32 {
  let gate = FileDragGate.shared
  let server = primary != 0
  switch event {
  case 0: return gate.ready(fromServer: server) ? 1 : 0
  case 1:
    guard let id = gate.cross(fromServer: server) else { return 0 }
    DispatchQueue.main.async { FinderTransfer.shared.crossed(id) }
  case 2:
    guard let id = gate.release(onServer: server) else { return 0 }
    DispatchQueue.main.async {
      FinderTransfer.shared.released(id, point: CGPoint(x: Int(x), y: Int(y)))
    }
  case 4:  // DragClientLeaving: input and file messages can arrive in either order.
    guard let id = gate.cross(fromServer: false) else { return 0 }
    DispatchQueue.main.async { FinderTransfer.shared.cancelNativeDrag(id) }
  case 5:  // DragClientReturning: recover even if the file channel's drop is delayed.
    guard let id = gate.release(onServer: true) else { return 0 }
    DispatchQueue.main.async { FinderTransfer.shared.endNativeDrag(id) }
  case 3:
    DispatchQueue.main.async { FinderTransfer.shared.cancelDrag() }
  default: return 0
  }
  return 1
}

private struct SourceOffer {
  let id = UUID()
  let urls: [URL]
  let change: Int
}
private struct RemoteOffer {
  let id: UUID
  let count: Int
  let change: Int
}

@MainActor final class FinderTransfer {
  static let shared = FinderTransfer()
  private var channel: FileChannel?
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var server = false
  private var sends = false
  private var peerAcceptsFiles = false
  private var receives = false
  private var copy: SourceOffer?
  private var pending: RemoteOffer?
  private var drag: SourceOffer?
  private var incoming: RemoteOffer?
  private var crossing: UUID?
  private var dropped: SourceOffer?
  private var press: (change: Int, number: Int64, clicks: Int64)?
  private var nativeDrag: FinderDrag?
  private var copyTask: Task<Void, Never>?
  private var transfer: UUID?
  private var upload: UUID?
  private var dropTimer: DispatchWorkItem?
  private lazy var hud = FileProgress()
  private lazy var badge = DragBadge()
  private let dragBoard = NSPasteboard(name: .drag)

  func start(local: String, host: String?, key: String, permissions: Int32) {
    stop()
    guard permissions != 0 else { return }
    server = host == nil
    sends = permissions & 1 != 0
    receives = permissions & 2 != 0
    let pipe = FileChannel()
    channel = pipe
    pipe.connected = { [weak self, weak pipe] ready in
      guard let self, let pipe, self.channel === pipe else { return }
      self.reset()
      if ready {
        self.watch()
        pipe.publish(.acceptsFiles(self.receives && self.tap != nil))
        NSLog("Deskflow Finder channel ready")
      }
    }
    pipe.signal = { [weak self, weak pipe] event in
      guard let self, let pipe, self.channel === pipe else { return }
      self.receive(event)
    }
    pipe.status = { [weak self, weak pipe] id, state in
      guard let self, let pipe, self.channel === pipe else { return }
      self.update(id, state)
    }
    pipe.start(local: local, host: host, key: key)
  }

  func stop() {
    channel?.stop()
    channel = nil
    reset()
  }

  private func reset() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
    copyTask?.cancel()
    peerAcceptsFiles = false
    copy = nil
    pending = nil
    transfer = nil
    upload = nil
    dropped = nil
    clearDrag()
    hud.hide()
  }

  private func watch() {
    let types: [CGEventType] = [
      .keyDown, .leftMouseDown, .leftMouseDragged, .leftMouseUp,
    ]
    let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, _ in
          let consume = MainActor.assumeIsolated { FinderTransfer.shared.observe(type, event) }
          return consume ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil)
    else {
      NSLog("Deskflow Finder event tap unavailable")
      return
    }
    self.tap = tap
    source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  private func observe(_ type: CGEventType, _ event: CGEvent) -> Bool {
    if FinderDrag.isCleanup(event) { return false }
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    case .keyDown:
      let key = event.getIntegerValueField(.keyboardEventKeycode)
      if key == 53 {
        cancelDrag()
        return false
      }
      guard key == 8 || key == 9,
        event.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
          == .maskCommand,
        FinderDestination.active
      else { return false }
      if key == 8, sends, peerAcceptsFiles {
        captureCopy()
        return false
      }
      if key == 9, receives, let offer = pending {
        guard NSPasteboard.general.changeCount == offer.change else {
          pending = nil
          return false
        }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
          !FinderDestination.editing(pid)
        else { return false }
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
          DispatchQueue.main.async { [weak self] in self?.accept(offer, at: nil) }
        }
        return true
      }
    case .leftMouseDown:
      // A new press supersedes stale callbacks. Never release it on an old drop.
      nativeDrag = nil
      if drag != nil { cancelDrag() }
      if sends && peerAcceptsFiles {
        press = (
          dragBoard.changeCount, event.getIntegerValueField(.mouseEventNumber),
          event.getIntegerValueField(.mouseEventClickState)
        )
      }
    case .leftMouseDragged:
      if crossing != nil { return false }
      if let press, drag == nil, dragBoard.changeCount != press.change, FinderDestination.active {
        let urls = Self.files(dragBoard)
        guard !urls.isEmpty else { return false }
        let offer = SourceOffer(urls: urls, change: dragBoard.changeCount)
        self.press = nil
        drag = offer
        nativeDrag = FinderDrag(id: offer.id, number: press.number, clicks: press.clicks)
        FileDragGate.shared.arm(offer.id, server: server)
        channel?.publish(.offer(offer.id, urls.count, true))
        expireDrag(offer.id)
      }
    case .leftMouseUp:
      press = nil
      nativeDrag = nil
      if crossing == nil, let drag {
        channel?.publish(.withdraw(drag.id))
        clearDrag()
      }
    default: break
    }
    return false
  }

  private static func files(_ board: NSPasteboard) -> [URL] {
    guard board.types?.contains(.fileURL) == true else { return [] }
    let urls =
      board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      as? [URL] ?? []
    guard urls.count <= FilePlan.maxEntries, urls.allSatisfy({ $0.isFileURL && $0.path != "/" })
    else { return [] }
    return urls
  }

  private func captureCopy() {
    copyTask?.cancel()
    if let copy { channel?.publish(.withdraw(copy.id)) }
    copy = nil
    pending = nil
    let board = NSPasteboard.general
    let previous = board.changeCount
    copyTask = Task { [weak self] in
      for _ in 0..<15 {
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled, let self else { return }
        if board.changeCount == previous { continue }
        let urls = Self.files(board)
        if urls.isEmpty { continue }
        let offer = SourceOffer(urls: urls, change: board.changeCount)
        self.copy = offer
        self.channel?.publish(.offer(offer.id, urls.count, false))
        return
      }
    }
  }

  private func receive(_ signal: FileSignal) {
    switch signal {
    case .acceptsFiles(let allowed):
      peerAcceptsFiles = allowed
    case .offer(let id, let count, let dragging):
      guard receives, (1...FilePlan.maxEntries).contains(count) else { return }
      let offer = RemoteOffer(id: id, count: count, change: NSPasteboard.general.changeCount)
      if dragging {
        incoming = offer
        if server { FileDragGate.shared.arm(id, server: false) }
        expireDrag(id)
      } else {
        pending = offer
        copy = nil
      }
    case .withdraw(let id):
      if pending?.id == id { pending = nil }
      if incoming?.id == id || crossing == id || drag?.id == id { clearDrag() }
    case .cross(let id, let preview):
      if !server {
        crossed(id, preview: preview)
      } else if crossing == id, let incoming, incoming.id == id, let preview {
        // A client-originated drag replies with its names after the server detects the crossing.
        badge.update(count: incoming.count, items: preview)
      }
    case .drop(let id, let point):
      if !server { released(id, point: point) }
    case .request(let id, let request):
      guard sends, peerAcceptsFiles, upload == nil else {
        channel?.cancel(request)
        return
      }
      let urls: [URL]
      if let copy, copy.id == id, copy.change == NSPasteboard.general.changeCount {
        urls = copy.urls
      } else if let dropped, dropped.id == id {
        urls = dropped.urls
        self.dropped = nil
      } else {
        channel?.cancel(request)
        return
      }
      upload = request
      channel?.upload(urls, id: request)
    }
  }

  private func expireDrag(_ id: UUID) {
    dropTimer?.cancel()
    let timer = DispatchWorkItem { [weak self] in
      guard let self, self.drag?.id == id || self.incoming?.id == id else { return }
      self.cancelDrag()
    }
    dropTimer = timer
    DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: timer)
  }

  func crossed(_ id: UUID, preview: [DragItem]? = nil) {
    guard incoming?.id == id || drag?.id == id else { return }
    crossing = id
    if let incoming, incoming.id == id {
      if server { channel?.publish(.cross(id)) }
      badge.show(count: incoming.count, items: preview ?? [])
    } else if let drag, drag.id == id {
      channel?.publish(.cross(id, preview: DragItem.preview(drag.urls)))
      cancelNativeDrag(id)
    }
  }

  func cancelNativeDrag(_ id: UUID) {
    postToFinder(nativeDrag?.cancel(id) ?? [])
  }

  func endNativeDrag(_ id: UUID) {
    guard nativeDrag?.id == id, let location = CGEvent(source: nil)?.location else { return }
    postToFinder(nativeDrag?.end(id, at: location) ?? [])
  }

  private func postToFinder(_ events: [CGEvent]) {
    guard !events.isEmpty,
      let finder = NSRunningApplication.runningApplications(
        withBundleIdentifier: FinderDestination.finder
      ).first
    else { return }
    // Match the client's injected HID press. On the server bypass the forwarding tap.
    let active = finder.isActive
    let tap: CGEventTapLocation = server ? .cgSessionEventTap : .cghidEventTap
    for event in events {
      if active { event.post(tap: tap) } else { event.postToPid(finder.processIdentifier) }
    }
  }

  func released(_ id: UUID, point: CGPoint) {
    guard crossing == id else { return }
    if server { channel?.publish(.drop(id, point)) }
    if let drag, drag.id == id {
      dropped = drag
      DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
        if self?.dropped?.id == id { self?.dropped = nil }
      }
    }
    let offer = incoming
    clearDrag()
    if let offer, offer.id == id { accept(offer, at: point) }
  }
  func cancelDrag() {
    if let id = crossing ?? drag?.id ?? incoming?.id { channel?.publish(.withdraw(id)) }
    clearDrag()
  }
  private func clearDrag() {
    if let id = nativeDrag?.id, crossing == id || FileDragGate.shared.hasCrossed(id) {
      endNativeDrag(id)
    }
    nativeDrag = nil
    dropTimer?.cancel()
    FileDragGate.shared.clear()
    press = nil
    drag = nil
    incoming = nil
    crossing = nil
    badge.hide()
  }

  private func accept(_ offer: RemoteOffer, at point: CGPoint?) {
    guard receives, transfer == nil else { return }
    if point == nil && (pending?.id != offer.id || offer.change != NSPasteboard.general.changeCount)
    {
      return
    }
    do {
      if let directory = try FinderDestination.target(at: point) {
        download(offer, to: directory)
      } else {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = translate("WindowShare", "Copy Here")
        panel.message = translate("WindowShare", "Choose a destination folder. Show the Finder path bar (⌥⌘P) for automatic detection.")
        panel.begin { [weak self] answer in
          if answer == .OK, let url = panel.url { self?.download(offer, to: url) }
        }
      }
    } catch { hud.show(error.localizedDescription, temporary: true) }
  }

  private func download(_ offer: RemoteOffer, to directory: URL) {
    guard transfer == nil, let channel else { return }
    let id = UUID()
    transfer = id
    update(id, .progress(0, 0))
    channel.request(offer.id, to: directory, id: id)
  }

  private func update(_ id: UUID, _ state: TransferStatus) {
    let receiving = transfer == id
    guard receiving || upload == id else { return }
    let visible = receiving || transfer == nil
    switch state {
    case .progress(let position, let size):
      guard visible else { return }
      let action = receiving ? translate("WindowShare", "Receiving") : translate("WindowShare", "Sending")
      let total = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
      let current = ByteCountFormatter.string(fromByteCount: position, countStyle: .file)
      hud.cancel = { [weak self] in self?.channel?.cancel(id) }
      hud.show(
        size > 0 ? "\(action)  \(current) / \(total)" : translate("WindowShare", "Preparing transfer…"),
        progress: size > 0 ? Double(position) / Double(size) : nil)
      return
    case .completed(let count):
      if visible { hud.show(translate("WindowShare", "Items copied: %1").replacingOccurrences(of: "%1", with: String(count)), temporary: true) }
    case .cancelled:
      if visible { hud.show(translate("WindowShare", "Transfer cancelled"), temporary: true) }
    case .failed(let reason):
      if visible { hud.show(reason, temporary: true) }
    }
    if receiving { transfer = nil } else { upload = nil }
  }
}
