// SPDX-License-Identifier: MIT
import AppKit

enum FinderDestination {
  static let finder = "com.apple.finder"
  static var active: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == finder }
  static func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }

  static func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
    guard let v = attribute(e, key), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }

  static func editing(_ pid: pid_t) -> Bool {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.06)
    guard let focused = element(app, kAXFocusedUIElementAttribute),
      let role = attribute(focused, kAXRoleAttribute) as? String
    else { return false }
    return ["AXTextField", "AXTextArea", "AXComboBox"].contains(role)
  }

  static func folder(_ url: URL?) -> URL? {
    guard let url, url.isFileURL, !url.path.isEmpty,
      let values = try? url.resourceValues(forKeys: [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
      ]),
      values.isDirectory == true, values.isPackage != true, values.isSymbolicLink != true
    else { return nil }
    return url
  }

  private static func children(_ e: AXUIElement, limit: Int = 32) -> [AXUIElement] {
    var items: CFArray?
    AXUIElementCopyAttributeValues(e, kAXChildrenAttribute as CFString, 0, limit, &items)
    return items as? [AXUIElement] ?? []
  }

  static func windowFolder(_ window: AXUIElement) -> URL? {
    if let path = attribute(window, kAXDocumentAttribute) as? String,
      let url = folder(URL(string: path))
    {
      return url
    }
    guard attribute(window, kAXIdentifierAttribute) as? String == "FinderWindow",
      let split = children(window).first(where: {
        attribute($0, kAXRoleAttribute) as? String == "AXSplitGroup"
      }),
      let content = children(split).last(where: {
        attribute($0, kAXRoleAttribute) as? String == "AXSplitGroup"
      })
    else { return nil }
    let areas = children(content)
    for list in areas where attribute(list, kAXRoleAttribute) as? String == "AXList" {
      if let tail = children(list, limit: 256).last,
        let path = folder(attribute(tail, kAXURLAttribute) as? URL)
      {
        return path
      }
    }
    // With Finder's path bar hidden, only trust items in a regular folder view
    // whose common parent matches the window. Never select the sidebar.
    guard let title = attribute(window, kAXTitleAttribute) as? String, !title.isEmpty else {
      return nil
    }
    var parents = Set<URL>()
    var budget = 55
    func inspect(_ view: AXUIElement, depth: Int) {
      guard depth < 7, budget > 0 else { return }
      budget -= 1
      if let url = attribute(view, kAXURLAttribute) as? URL, url.isFileURL {
        parents.insert(url.deletingLastPathComponent())
        return
      }
      for child in children(view, limit: 6) { inspect(child, depth: depth + 1) }
    }
    for area in areas where attribute(area, kAXRoleAttribute) as? String == "AXScrollArea" {
      inspect(area, depth: 0)
    }
    guard parents.count == 1, let parent = parents.first, parent.lastPathComponent == title else {
      return nil
    }
    return folder(parent)
  }

  @MainActor static func target(at point: CGPoint?) throws -> URL? {
    guard
      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: finder).first?
        .processIdentifier
    else { throw TransferFailure.unavailable }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.15)
    let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    guard let point else {
      guard active, !editing(pid) else { throw TransferFailure.unavailable }
      guard let win = element(app, kAXFocusedWindowAttribute) else { return desktop }
      return windowFolder(win)
    }
    guard point.x.isFinite, point.y.isFinite,
      Panel.current.contains(where: { $0.rect.contains(point) })
    else { throw TransferFailure.unavailable }
    var hit: AXUIElement?
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.15)
    guard
      AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
      let hit
    else { throw TransferFailure.unavailable }
    var owner: pid_t = 0
    AXUIElementGetPid(hit, &owner)
    guard owner == pid else { throw TransferFailure.unavailable }
    var current: AXUIElement? = hit
    for _ in 0..<5 {
      guard let node = current else { break }
      if let url = folder(attribute(node, kAXURLAttribute) as? URL) { return url }
      current = element(node, kAXParentAttribute)
    }
    if let win = element(hit, kAXWindowAttribute) { return windowFolder(win) }
    return desktop
  }
}

@MainActor final class FileProgress: NSObject {
  private let panel = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 352, height: 87),
    styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered,
    defer: false)
  private let text = NSTextField(labelWithString: "")
  private let bar = NSProgressIndicator()
  private let button = NSButton()
  var cancel: () -> Void = {}
  private var dismiss: DispatchWorkItem?
  override init() {
    super.init()
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.isMovableByWindowBackground = true
    text.frame = NSRect(x: 16, y: 44, width: 320, height: 30)
    text.maximumNumberOfLines = 2
    bar.frame = NSRect(x: 16, y: 17, width: 245, height: 14)
    bar.minValue = 0
    bar.maxValue = 1
    button.frame = NSRect(x: 267, y: 7, width: 74, height: 32)
    button.bezelStyle = .rounded
    button.target = self
    button.action = #selector(stop)
    NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage), name: .boltflowLanguageChanged, object: nil)
    updateLanguage()
    for view in [text, bar, button] { panel.contentView?.addSubview(view) }
  }
  @objc private func updateLanguage() {
    button.title = translate("WindowShare", "Cancel")
    button.sizeToFit()
    button.frame.origin = NSPoint(x: 341 - button.frame.width, y: 7)
    bar.frame.size.width = button.frame.minX - 22
  }
  @objc private func stop() { cancel() }
  func show(_ message: String, progress: Double? = nil, temporary: Bool = false) {
    dismiss?.cancel()
    text.stringValue = message
    button.isHidden = temporary
    bar.isHidden = temporary
    bar.isIndeterminate = progress == nil
    if let progress { bar.doubleValue = progress } else if !temporary { bar.startAnimation(nil) }
    if !panel.isVisible,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    {
      panel.setFrameTopLeftPoint(
        NSPoint(x: screen.visibleFrame.maxX - 372, y: screen.visibleFrame.maxY - 20))
    }
    panel.orderFrontRegardless()
    if temporary {
      let job = DispatchWorkItem { [weak self] in self?.hide() }
      dismiss = job
      DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: job)
    }
  }
  func hide() {
    dismiss?.cancel()
    bar.stopAnimation(nil)
    panel.orderOut(nil)
  }
}

@MainActor final class DragBadge {
  private var monitor: Any?
  private let panel = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 122, height: 30),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  func show(_ count: Int) {
    hide()
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) {
      [weak self] _ in self?.move()
    }
    panel.ignoresMouseEvents = true
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    let label = NSTextField(labelWithString: "＋ \(count)")
    label.alignment = .center
    panel.contentView = label
    move()
    panel.orderFrontRegardless()
  }
  func move() {
    let point = NSEvent.mouseLocation
    panel.setFrameOrigin(NSPoint(x: point.x + 16, y: point.y - 39))
  }
  func hide() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    panel.orderOut(nil)
  }
}
