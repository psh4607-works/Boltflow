// SPDX-License-Identifier: MIT

import AppKit

// Retain the exact accessibility element for the duration of a transfer. Never
// look up a replacement by title or restore whichever window is focused later.
@MainActor final class WindowParking: NSObject {
  private let target: Target
  private let recall: () -> Void
  private var window: AXUIElement?
  private var observer: AXObserver?
  private var parked: CGRect?
  private var handle: NSPanel?
  private var cover: NSPanel?
  private var releaseMonitor: Any?

  init(target: Target, recall: @escaping () -> Void) {
    self.target = target
    self.recall = recall
  }

  nonisolated static func canPark(_ rect: CGRect, on screens: [CGRect]) -> Bool {
    let pieces = screens.map { $0.intersection(rect) }.filter { !$0.isEmpty }
    guard pieces.count == 1, let visible = pieces.first else { return false }
    return visible.width <= 64 && visible.height <= 64
  }

  // Keep one point on screen so WindowServer continues to list the source.
  // A completely offscreen request can snap it back by 40 points.
  nonisolated static func parkingOrigin(in desktop: CGRect) -> CGPoint {
    CGPoint(x: desktop.maxX - 1, y: desktop.maxY - 40)
  }

  // The Dock reserves a whole strip, but only paints the middle of it.
  // Cover only the parked window's pixels beyond the usable desktop.
  nonisolated static func dockCover(for rect: CGRect, visible: CGRect, screen: CGRect) -> CGRect? {
    let exposed = rect.intersection(screen)
    guard !exposed.isEmpty else { return nil }
    if exposed.maxY > visible.maxY {
      return CGRect(
        x: exposed.minX, y: visible.maxY, width: exposed.width,
        height: exposed.maxY - visible.maxY)
    }
    if exposed.maxX > visible.maxX {
      return CGRect(
        x: visible.maxX, y: exposed.minY, width: exposed.maxX - visible.maxX,
        height: exposed.height)
    }
    return nil
  }

  // Use the actual intersection in global, top-left coordinates. Safari
  // leaves its entire toolbar height visible even when asked to leave 40 pt.
  nonisolated static func handleFrame(for rect: CGRect, on desktop: CGRect) -> CGRect? {
    let exposed = rect.intersection(desktop)
    guard !exposed.isEmpty, exposed.maxX == desktop.maxX, exposed.maxY == desktop.maxY,
      exposed.width <= 64, exposed.height <= 64
    else { return nil }
    let height = max(44, exposed.height)
    return CGRect(x: desktop.maxX - 116, y: desktop.maxY - height, width: 116, height: height)
  }

  func firstFrameReceived() {
    guard NSEvent.pressedMouseButtons & 1 != 0 else {
      afterDrag()
      return
    }
    // The system may still be tracking a native title-bar drag.
    releaseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
      self?.removeMonitor()
      self?.afterDrag()
    }
  }

  private func afterDrag() {
    // At the top boundary macOS animates the source away from the menu bar.
    // Match AX and CG bounds only after that animation has ended.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
      self?.park()
    }
  }

  private func removeMonitor() {
    if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
    releaseMonitor = nil
  }

  private func park() {
    guard AXIsProcessTrusted(), let primary = NSScreen.screens.first,
      let screen = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX }),
      let element = resolveWindow()
    else { return }
    window = element
    let visible = screen.visibleFrame
    let corner = Self.parkingOrigin(in: Self.flipped(visible, top: primary.frame.maxY))
    // Move out of the macOS tile before resizing. Safari can ignore AXSize
    // while it is still snapped to the menu bar.
    guard move(element, to: corner) else { return }
    // WindowServer publishes the new CG bounds after AX has returned. Check
    // once after the move settles, and discard work for an ended transfer.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
      guard let self, let window = self.window else { return }
      if Target.bounds(of: window)?.size != self.target.bounds.size {
        self.restoreSize(window)
        self.move(window, to: corner)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
          self?.verifyPosition(screen: screen, primaryTop: primary.frame.maxY)
        }
      } else {
        self.verifyPosition(screen: screen, primaryTop: primary.frame.maxY)
      }
    }
  }

  private static func flipped(_ rect: CGRect, top: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
  }

  private func verifyPosition(screen: NSScreen, primaryTop: CGFloat) {
    guard let element = window else { return }
    let screens = NSScreen.screens.map { Self.flipped($0.visibleFrame, top: primaryTop) }
    let desktop = Self.flipped(screen.visibleFrame, top: primaryTop)
    let physical = Self.flipped(screen.frame, top: primaryTop)
    guard let rect = Target.bounds(of: element), Self.canPark(rect, on: screens),
      let frame = Self.handleFrame(for: rect, on: desktop),
      Target.windows().contains(where: {
        $0.id == target.id && $0.pid == target.pid && $0.bounds == rect
      })
    else {
      restoreFrame(element)
      return
    }
    parked = rect
    watch(element)
    if let strip = Self.dockCover(for: rect, visible: desktop, screen: physical) {
      let panel = makePanel(in: Self.flipped(strip, top: primaryTop))
      panel.hasShadow = false
      panel.orderFrontRegardless()
      cover = panel
    }
    showHandle(in: Self.flipped(frame, top: primaryTop))
  }

  private func resolveWindow() -> AXUIElement? {
    let siblings = Target.windows().filter { $0.pid == target.pid && $0.layer == 0 }
    guard let current = siblings.first(where: { $0.id == target.id }),
      siblings.filter({ $0.bounds == current.bounds }).count == 1
    else { return nil }
    let app = AXUIElementCreateApplication(target.pid)
    AXUIElementSetMessagingTimeout(app, 0.2)
    var list: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list) == .success,
      let elements = list as? [AXUIElement]
    else { return nil }
    let matches = elements.filter { Target.bounds(of: $0) == current.bounds }
    guard matches.count == 1, let element = matches.first else { return nil }
    var fullscreen: CFTypeRef?
    AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &fullscreen)
    return fullscreen as? Bool == true ? nil : element
  }

  private func restoreSize(_ element: AXUIElement) {
    var size = target.bounds.size
    guard let current = Target.bounds(of: element), current.size != size,
      let value = AXValueCreate(.cgSize, &size)
    else { return }
    AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
  }

  @discardableResult private func move(_ element: AXUIElement, to point: CGPoint) -> Bool {
    var position = point
    guard let value = AXValueCreate(.cgPoint, &position) else { return false }
    return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
      == .success
  }

  private func watch(_ element: AXUIElement) {
    var created: AXObserver?
    let result = AXObserverCreate(
      target.pid,
      { _, _, notification, context in
        guard let context else { return }
        let owner = Unmanaged<WindowParking>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated {
          owner.windowChanged(notification as String)
        }
      }, &created)
    guard result == .success, let created else { return }
    observer = created
    let context = Unmanaged.passUnretained(self).toOpaque()
    for name in [
      kAXMovedNotification, kAXResizedNotification, kAXWindowDeminiaturizedNotification,
      kAXUIElementDestroyedNotification,
    ] {
      AXObserverAddNotification(created, element, name as CFString, context)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
  }

  private func windowChanged(_ name: String) {
    guard let window, let parked else { return }
    if name == kAXUIElementDestroyedNotification || name == kAXWindowDeminiaturizedNotification
      || Target.bounds(of: window).map({ $0 != parked }) == true
    {
      recall()
    }
  }

  private func makePanel(in frame: CGRect) -> NSPanel {
    let panel = NSPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.backgroundColor = .controlBackgroundColor
    return panel
  }

  private func showHandle(in frame: CGRect) {
    let panel = makePanel(in: frame)
    let button = NSButton(title: "", target: self, action: #selector(bringBack))
    button.isBordered = false
    panel.contentView = button
    panel.orderFrontRegardless()
    handle = panel
    updateLanguage()
    NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage), name: .boltflowLanguageChanged, object: nil)
  }

  @objc private func updateLanguage() {
    guard let button = handle?.contentView as? NSButton else { return }
    let title = translate("WindowShare", "Bring Back")
    handle?.title = "Boltflow • " + title
    button.title = "↩ " + title
    button.toolTip = translate("WindowShare", "Stop sharing and return the window to its original position")
  }

  @objc private func bringBack() { recall() }

  private func restoreFrame(_ element: AXUIElement) {
    move(element, to: target.bounds.origin)
    restoreSize(element)
    if Target.bounds(of: element)?.origin != target.bounds.origin {
      move(element, to: target.bounds.origin)
    }
  }

  func restore() {
    removeMonitor()
    if let observer {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
      self.observer = nil
    }
    handle?.orderOut(nil)
    handle = nil
    cover?.orderOut(nil)
    cover = nil
    if let window { restoreFrame(window) }
    window = nil
    parked = nil
  }
}
