// SPDX-License-Identifier: MIT

import AppKit

func normalized(_ point: CGPoint, in bounds: CGRect) -> CGPoint? {
  guard bounds.contains(point), !bounds.isEmpty else { return nil }
  return CGPoint(
    x: min(0.999999, (point.x - bounds.minX) / bounds.width),
    y: min(0.999999, 1 - (point.y - bounds.minY) / bounds.height))
}
final class Viewer: NSWindow, NSWindowDelegate {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  private let surface = Surface()
  var imageLayer: CALayer { surface.imageLayer }
  private let stopButton = NSButton()
  private var returnEdge = Edge.off
  var routes: DisplayRoutes?
  var fromServer = false
  private var pixels = CGSize.zero
  var dismiss: () -> Void = {}
  var send: (Action) -> Void = { _ in }
  init() {
    super.init(
      contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.borderless, .resizable], backing: .buffered, defer: false
    )
    isReleasedWhenClosed = false
    delegate = self
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    acceptsMouseMovedEvents = true
    contentView = surface
    surface.send = { [weak self] in self?.send($0) }
    surface.layer = CALayer()
    surface.wantsLayer = true
    surface.layer?.addSublayer(imageLayer)
    surface.layer?.cornerRadius = 10
    surface.layer?.masksToBounds = true
    stopButton.bezelStyle = .rounded
    stopButton.bezelColor = .systemBlue
    stopButton.target = self
    stopButton.action = #selector(endViewing)
    stopButton.isHidden = true
    NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage), name: .boltflowLanguageChanged, object: nil)
    updateLanguage()
    stopButton.autoresizingMask = [.minXMargin, .minYMargin]
    surface.addSubview(stopButton)
    surface.addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [
          .activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect,
          .enabledDuringMouseDrag,
        ],
        owner: self, userInfo: nil))
    surface.returnDrag = { [weak self] start, end in
      if let self, let routes = self.routes, let top = NSScreen.screens.first?.frame.maxY {
        let point = CGPoint(x: end.x, y: top - end.y)
        guard let contact = routes.crossing(fromServer: self.fromServer, point: point, tolerance: 8)
        else { return }
        var screen = contact.screen
        screen.origin.y = top - screen.maxY
        if contact.landing.edge.returnsViewer(from: start, to: end, desktop: screen) {
          self.endViewing()
        }
        return
      }
      let desktop = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
      if self?.returnEdge.returnsViewer(from: start, to: end, desktop: desktop) == true {
        self?.endViewing()
      }
    }
  }

  func updateHover(at point: CGPoint) {
    stopButton.isHidden = !surface.bounds.contains(point) || point.y < surface.bounds.maxY - 48
  }
  override func mouseEntered(with event: NSEvent) { updateHover(at: event.locationInWindow) }
  override func mouseMoved(with event: NSEvent) { updateHover(at: event.locationInWindow) }
  override func mouseExited(with event: NSEvent) { stopButton.isHidden = true }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    handleViewerShortcut(event) || super.performKeyEquivalent(with: event)
  }

  fileprivate func handleViewerShortcut(_ event: NSEvent) -> Bool {
    guard event.modifierFlags.intersection([.control, .option, .shift, .command]) == .command else {
      return false
    }
    // A Korean input source can return ㅈ for charactersIgnoringModifiers.
    // Reserve the viewer close shortcut before input-method processing.
    if event.keyCode == 13 || event.charactersIgnoringModifiers?.lowercased() == "w" {
      if !event.isARepeat { endViewing() }
      return true
    }
    switch event.charactersIgnoringModifiers {
    case "1": actualSize()
    case "0": fit()
    default: return false
    }
    return true
  }

  @objc private func updateLanguage() {
    let menu = NSMenu()
    for (title, action, key) in [
      (translate("WindowShare", "Actual Pixels"), #selector(actualSize), "1"), (translate("WindowShare", "Fit Window"), #selector(fit), "0"),
      (translate("WindowShare", "Stop Sharing"), #selector(endViewing), "w"),
    ] {
      menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }
    surface.menu = menu
    stopButton.title = translate("WindowShare", "Stop Sharing")
    stopButton.sizeToFit()
    stopButton.frame.origin = CGPoint(
      x: surface.bounds.width - stopButton.frame.width - 10,
      y: surface.bounds.height - stopButton.frame.height - 4)
  }

  @objc private func endViewing() { dismiss() }
  @objc private func actualSize() { resizeImage(actual: true) }
  @objc private func fit() { resizeImage(actual: false) }

  private func resizeImage(actual: Bool, on target: NSScreen? = nil) {
    guard pixels.width > 0, pixels.height > 0,
      let visible = (target ?? screen ?? NSScreen.main)?.visibleFrame
    else { return }
    let backing = target?.backingScaleFactor ?? backingScaleFactor
    let scale = min(
      1 / backing, visible.width / pixels.width, visible.height / pixels.height)
    let size = CGSize(
      width: (pixels.width * scale).rounded(), height: (pixels.height * scale).rounded())
    contentAspectRatio = pixels
    setContentSize(size)
    let x = max(visible.minX, min(visible.maxX - frame.width, frame.minX))
    let y = max(visible.minY, min(visible.maxY - frame.height, frame.minY))
    setFrameOrigin(CGPoint(x: x, y: y))
    surface.configure(pixels: pixels, scale: backing, actual: actual)
  }

  func windowDidChangeBackingProperties(_ notification: Notification) { fit() }

  func show(_ frame: Frame, _ name: String, landing: Landing?) {
    let size = CGSize(width: frame.image.width, height: frame.image.height)
    let first = imageLayer.contents == nil
    let target =
      first ? landing?.display.flatMap { id in NSScreen.screens.first { $0.panelID == id } } : nil
    if first, landing?.display != nil, target == nil {
      dismiss()
      return
    }
    if pixels != size {
      pixels = size
      resizeImage(actual: false, on: target)
    }
    if imageLayer.contents == nil {
      returnEdge = landing?.edge.opposite ?? .off
      title = "Boltflow • " + name
      if target == nil { center() }
      if let landing, let rect = (target ?? NSScreen.main)?.visibleFrame, landing.edge != .off {
        let fraction = min(1, max(0, landing.fraction))
        var x = rect.minX + rect.width * fraction - self.frame.width / 2
        var y = rect.maxY - rect.height * fraction - self.frame.height / 2
        switch landing.edge {
        case .top: y = rect.minY
        case .bottom: y = rect.maxY - self.frame.height
        case .right: x = rect.minX
        case .left: x = rect.maxX - self.frame.width
        case .off: break
        }
        setFrameOrigin(
          CGPoint(
            x: max(rect.minX, min(rect.maxX - self.frame.width, x)),
            y: max(rect.minY, min(rect.maxY - self.frame.height, y))))
      }
      // The headless Deskflow core starts with activation prohibited. Allow
      // its first viewer to become key without adding another Dock icon.
      if NSApp.activationPolicy() == .prohibited { NSApp.setActivationPolicy(.accessory) }
      orderFrontRegardless()
      makeKeyAndOrderFront(nil)
      makeFirstResponder(surface)
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.contents = frame.image
    CATransaction.commit()
  }
  func reset() {
    surface.cancelPress()
    stopButton.isHidden = true
    returnEdge = .off
    surface.inputContext?.discardMarkedText()
    surface.unmarkText()
    orderOut(nil)
    imageLayer.contents = nil
    pixels = .zero
  }
  func windowDidResignKey(_ notification: Notification) {
    surface.cancelPress()
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    dismiss()
    return false
  }
}

private final class Surface: NSView, NSTextInputClient {
  let imageLayer = CALayer()
  private var nativeSize: CGSize?
  private var localPress: (screen: CGPoint, origin: CGPoint, click: Action?)?
  private var contentPress: (point: CGPoint, count: Int)?
  var returnDrag: (CGPoint, CGPoint) -> Void = { _, _ in }
  private var dragged = false
  var send: (Action) -> Void = { _ in }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    guard let event else { return false }
    return event.locationInWindow.y >= bounds.maxY - 36
  }

  func configure(pixels: CGSize, scale: CGFloat, actual: Bool) {
    cancelPress()
    layer?.contentsScale = scale
    imageLayer.contentsScale = scale
    nativeSize = actual ? CGSize(width: pixels.width / scale, height: pixels.height / scale) : nil
    placeImage(at: CGPoint(x: 0, y: bounds.height - (nativeSize?.height ?? bounds.height)))
  }

  override func layout() {
    super.layout()
    placeImage(at: imageLayer.frame.origin)
  }

  private func placeImage(at offset: CGPoint) {
    let size = nativeSize ?? bounds.size
    func clamp(_ position: CGFloat, _ gap: CGFloat) -> CGFloat {
      gap > 0 ? gap / 2 : min(0, max(gap, position.rounded()))
    }
    let origin = CGPoint(
      x: clamp(offset.x, bounds.width - size.width), y: clamp(offset.y, bounds.height - size.height)
    )
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = CGRect(origin: origin, size: size)
    CATransaction.commit()
  }

  private func location(_ event: NSEvent) -> CGPoint? {
    normalized(convert(event.locationInWindow, from: nil), in: imageLayer.frame)
  }
  // Keep the original gesture when crossing the title bar or leaving the viewer.
  private func heldLocation(_ event: NSEvent) -> CGPoint? {
    let visible = imageLayer.frame.intersection(bounds)
    guard !visible.isEmpty else { return nil }
    let p = convert(event.locationInWindow, from: nil)
    let clamped = CGPoint(
      x: min(max(p.x, visible.minX), visible.maxX.nextDown),
      y: min(max(p.y, visible.minY), visible.maxY.nextDown))
    return normalized(clamped, in: imageLayer.frame)
  }
  func cancelPress() {
    localPress = nil
    if let press = contentPress {
      contentPress = nil
      send(.pointer(.up, press.point, press.count))
    }
  }
  override func mouseDown(with event: NSEvent) {
    cancelPress()
    guard let window else { return }
    window.makeFirstResponder(self)
    let pan = event.modifierFlags.contains(.option)
    guard pan || event.locationInWindow.y >= bounds.maxY - 36 else {
      guard let point = location(event) else { return }
      contentPress = (point, event.clickCount)
      send(.pointer(.down, point, event.clickCount))
      return
    }
    let click = location(event).map { Action.click($0, event.clickCount) }
    dragged = false
    localPress = (
      window.convertPoint(toScreen: event.locationInWindow),
      pan ? imageLayer.frame.origin : window.frame.origin, pan ? nil : click
    )
  }
  override func mouseDragged(with event: NSEvent) {
    if let press = contentPress {
      guard let point = heldLocation(event), point != press.point else { return }
      contentPress = (point, press.count)
      send(.pointer(.drag, point, press.count))
      return
    }
    guard let press = localPress, let window else { return }
    let point = window.convertPoint(toScreen: event.locationInWindow)
    let dx = point.x - press.screen.x
    let dy = point.y - press.screen.y
    guard dragged || hypot(dx, dy) > 3 else { return }
    dragged = true
    let origin = CGPoint(x: press.origin.x + dx, y: press.origin.y + dy)
    if press.click == nil { placeImage(at: origin) } else { window.setFrameOrigin(origin) }
  }
  override func mouseUp(with event: NSEvent) {
    if let press = contentPress {
      contentPress = nil
      send(.pointer(.up, heldLocation(event) ?? press.point, press.count))
      return
    }
    defer { localPress = nil }
    guard let press = localPress, let click = press.click else { return }
    if !dragged {
      send(click)
    } else if let window {
      returnDrag(press.screen, window.convertPoint(toScreen: event.locationInWindow))
    }
  }
  override func scrollWheel(with event: NSEvent) {
    guard let p = location(event) else { return }
    let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
    send(
      .scroll(
        p, Int32((event.scrollingDeltaY * scale).rounded()),
        Int32((event.scrollingDeltaX * scale).rounded())))
  }
  private var marked = ""
  private let composition = CATextLayer()
  private var current: NSEvent?
  override func keyDown(with event: NSEvent) {
    if (window as? Viewer)?.handleViewerShortcut(event) == true { return }
    current = event
    defer { current = nil }
    interpretKeyEvents([event])
  }
  override func doCommand(by selector: Selector) {
    if let event = current { send(.key(event.keyCode, UInt64(event.modifierFlags.rawValue))) }
  }
  func plain(_ value: Any) -> String {
    (value as? NSAttributedString)?.string ?? (value as? String ?? "")
  }
  func insertText(_ string: Any, replacementRange: NSRange) {
    unmarkText()
    send(.text(plain(string)))
  }
  func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    marked = plain(string)
    guard !marked.isEmpty else {
      unmarkText()
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    composition.contentsScale = window?.backingScaleFactor ?? 1
    composition.fontSize = 14
    composition.alignmentMode = .center
    composition.foregroundColor = NSColor.white.cgColor
    composition.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
    composition.cornerRadius = 5
    composition.string = marked
    let width = min(bounds.width - 16, max(44, composition.preferredFrameSize().width + 16))
    composition.frame = CGRect(x: 8, y: bounds.height - 32, width: max(0, width), height: 22)
    if composition.superlayer == nil { layer?.addSublayer(composition) }
    CATransaction.commit()
  }
  func unmarkText() {
    marked = ""
    composition.removeFromSuperlayer()
    composition.string = nil
  }
  func hasMarkedText() -> Bool { !marked.isEmpty }
  func markedRange() -> NSRange {
    NSRange(location: marked.isEmpty ? NSNotFound : 0, length: marked.utf16.count)
  }
  func selectedRange() -> NSRange { NSRange(location: marked.utf16.count, length: 0) }
  func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
  func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
    -> NSAttributedString?
  { nil }
  func characterIndex(for point: NSPoint) -> Int { NSNotFound }
  func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    window?.convertToScreen(CGRect(x: 10, y: bounds.height - 20, width: 1, height: 18)) ?? .zero
  }
}
