// SPDX-License-Identifier: MIT

import AppKit
import ScreenCaptureKit
import XCTest

@testable import DeskflowWindows

final class CaptureTests: XCTestCase {
  @MainActor func testOwnWindowOverTLS() async throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires a local WindowServer")
    }
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 10, y: 10, width: 1440, height: 360), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.animationBehavior = .none
    window.backgroundColor = .red
    window.isOpaque = true
    window.contentView?.wantsLayer = true
    window.contentView?.layer?.backgroundColor = NSColor.red.cgColor
    window.orderBack(nil)
    window.display()
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(200))
    let list = try await SCShareableContent.currentProcess
    let source = try XCTUnwrap(list.windows.first { $0.windowID == window.windowNumber })
    let capture = Capture(source)
    let sender = Link()
    let receiver = Link()
    defer {
      capture.stop()
      sender.stop()
      receiver.stop()
    }
    let rendered = expectation(description: "receive actual local window")
    let key = UUID().uuidString
    let viewer = Viewer()
    defer { viewer.reset() }
    var changed: Double?
    var resizing = false
    sender.received = { _, _ in capture.acknowledge() }
    receiver.received = { video, data in
      guard video, let frame = Frame.decode(data) else {
        XCTFail()
        return
      }
      XCTAssertEqual(frame.id, capture.id)
      if resizing {
        if frame.image.width == Int(800 * window.backingScaleFactor)
          && frame.image.height == Int(400 * window.backingScaleFactor)
        {
          viewer.show(frame, "Fixture", landing: nil)
          XCTAssertEqual(viewer.frame.size, CGSize(width: 800, height: 400))
          rendered.fulfill()
        } else {
          receiver.send(Data([1]), video: false)
        }
        return
      }
      XCTAssertEqual(frame.image.width, Int(source.frame.width * window.backingScaleFactor))
      XCTAssertEqual(
        Double(frame.image.width) / Double(frame.image.height), 1440.0 / 360, accuracy: 0.01)
      viewer.show(frame, "Fixture", landing: nil)
      XCTAssertNotNil(viewer.imageLayer.contents)
      XCTAssertGreaterThan(viewer.contentView?.bounds.width ?? 0, 100)
      let bitmap = NSBitmapImageRep(cgImage: frame.image)
      let pixel = bitmap.colorAt(x: frame.image.width / 2, y: frame.image.height / 2)?
        .usingColorSpace(.sRGB)
      if let changed {
        guard (pixel?.blueComponent ?? 0) > 0.85 else {
          receiver.send(Data([1]), video: false)
          return
        }
        print("Fixture redraw to decoded blue frame (ms)", (CACurrentMediaTime() - changed) * 1000)
        resizing = true
        window.setContentSize(CGSize(width: 800, height: 400))
        window.display()
        receiver.send(Data([1]), video: false)
      } else {
        XCTAssertGreaterThan(pixel?.redComponent ?? 0, 0.85)
        XCTAssertLessThan(pixel?.greenComponent ?? 1, 0.2)
        // Confirm live updates survive the one-point parking position.
        if let desktop = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX })?.visibleFrame {
          window.setFrameOrigin(
            CGPoint(x: desktop.maxX - 1, y: desktop.minY + 40 - window.frame.height))
          XCTAssertEqual(window.frame.minX, desktop.maxX - 1)
        }
        changed = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.backgroundColor = .blue
        window.contentView?.layer?.backgroundColor = NSColor.blue.cgColor
        CATransaction.commit()
        window.display()
        receiver.send(Data([1]), video: false)
      }
    }
    capture.output = { data in sender.send(data, video: true) }
    capture.failure = { XCTFail($0) }
    sender.ready = {
      Task { @MainActor in
        do { try await capture.start() } catch { XCTFail(error.localizedDescription) }
      }
    }
    try sender.start(host: nil, key: key, port: 34864)
    try receiver.start(host: "127.0.0.1", key: key, port: 34864)
    await fulfillment(of: [rendered], timeout: 5)
  }
}

extension CaptureTests {
  @MainActor func testViewerCommitsOnlyFinishedText() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires a local WindowServer")
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let input = try XCTUnwrap(viewer.contentView as? NSTextInputClient)
    var actions = [Action]()
    viewer.send = { actions.append($0) }
    let range = NSRange(location: NSNotFound, length: 0)
    input.setMarkedText(
      "하", selectedRange: NSRange(location: 1, length: 0), replacementRange: range)
    XCTAssertTrue(actions.isEmpty)
    XCTAssertTrue(
      viewer.contentView?.layer?.sublayers?.contains {
        ($0 as? CATextLayer)?.string as? String == "하" && !$0.isHidden
      } ?? false)
    input.insertText("한", replacementRange: range)
    XCTAssertEqual(actions, [.text("한")])
    input.setMarkedText(
      "글", selectedRange: NSRange(location: 1, length: 0), replacementRange: range)
    viewer.reset()
    XCTAssertFalse(input.hasMarkedText())
    XCTAssertEqual(actions, [.text("한")])
  }
}

extension CaptureTests {
  @MainActor func testVerticalViewerEntersAtOppositeEdge() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let bounds = try XCTUnwrap(NSScreen.main?.visibleFrame)
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 200))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    let viewer = Viewer()
    defer { viewer.reset() }
    viewer.show(frame, "Fixture", landing: Landing(edge: .top, fraction: 0.5))
    XCTAssertEqual(viewer.frame.minY, bounds.minY, accuracy: 2)
    XCTAssertEqual(viewer.frame.midX, bounds.midX, accuracy: 2)
    viewer.reset()
    viewer.show(frame, "Fixture", landing: Landing(edge: .bottom, fraction: 0.5))
    XCTAssertEqual(viewer.frame.maxY, bounds.maxY, accuracy: 2)
  }
}

extension CaptureTests {
  @MainActor func testViewerHasNoSecondTitleBarAndUsesBackingPixels() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 800))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    let viewer = Viewer()
    defer { viewer.reset() }
    viewer.show(frame, "Fixture", landing: nil)
    let view = try XCTUnwrap(viewer.contentView)
    XCTAssertFalse(viewer.styleMask.contains(.titled))
    XCTAssertEqual(viewer.frame.size, view.bounds.size)
    XCTAssertTrue(viewer.canBecomeKey)
    XCTAssertTrue(viewer.isKeyWindow || viewer.makeFirstResponder(view))
    XCTAssertEqual(view.convertToBacking(view.bounds).size, image.extent.size)
    XCTAssertEqual(view.layer?.contentsScale, viewer.backingScaleFactor)
  }
}

extension CaptureTests {
  @MainActor func testBorderlessFitActualSizeAndClose() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 5120, height: 2880))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    viewer.show(frame, "Zoom", landing: nil)
    let visible = try XCTUnwrap(viewer.screen?.visibleFrame)
    XCTAssertLessThanOrEqual(viewer.frame.width, visible.width + 1)
    XCTAssertLessThanOrEqual(viewer.frame.height, visible.height + 1)
    let fit = viewer.frame.size
    var dismissed = false
    viewer.dismiss = { dismissed = true }
    func shortcut(_ key: String) throws -> Bool {
      let event = try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
          windowNumber: viewer.windowNumber, context: nil, characters: key,
          charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
      return viewer.performKeyEquivalent(with: event)
    }
    XCTAssertTrue(try shortcut("1"))
    XCTAssertEqual(viewer.imageLayer.frame.width * viewer.backingScaleFactor, 5120, accuracy: 1)
    XCTAssertEqual(viewer.imageLayer.frame.height * viewer.backingScaleFactor, 2880, accuracy: 1)
    XCTAssertTrue(try shortcut("0"))
    XCTAssertEqual(viewer.imageLayer.frame.size, fit)
    XCTAssertEqual(fit, viewer.frame.size)
    XCTAssertTrue(try shortcut("w"))
    XCTAssertTrue(dismissed)
  }
}

extension CaptureTests {
  @MainActor func testBorderlessViewerRenderedPixels() async throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 640, height: 480))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    viewer.show(frame, "Red Fixture", landing: nil)
    try await Task.sleep(for: .milliseconds(200))
    let windows = try await SCShareableContent.currentProcess.windows
    let shown = try XCTUnwrap(windows.first { $0.windowID == viewer.windowNumber })
    let filter = SCContentFilter(desktopIndependentWindow: shown)
    XCTAssertEqual(shown.frame.height * CGFloat(filter.pointPixelScale), 480, accuracy: 1)
    let config = SCStreamConfiguration()
    config.width = 640
    config.height = 480
    config.ignoreShadowsSingleWindow = true
    let result = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: config)
    let bitmap = NSBitmapImageRep(cgImage: result)
    for y in [5, 240, 475] {
      let pixel = try XCTUnwrap(bitmap.colorAt(x: 320, y: y)?.usingColorSpace(.sRGB))
      XCTAssertGreaterThan(pixel.redComponent, 0.8)
      XCTAssertLessThan(pixel.greenComponent, 0.35)
    }
  }
}

extension CaptureTests {
  @MainActor func testReturnButtonEndsOnlyViewerAndResets() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip()
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 480))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    var stopped = 0
    viewer.dismiss = { stopped += 1 }
    viewer.send = { _ in XCTFail("Local stop must not click the source") }
    viewer.show(frame, "Test", landing: Landing(edge: .top, fraction: 0.5))
    let button = try XCTUnwrap(viewer.contentView?.subviews.compactMap { $0 as? NSButton }.first)
    viewer.updateHover(at: CGPoint(x: 100, y: 30))
    XCTAssertTrue(button.isHidden)
    viewer.updateHover(at: CGPoint(x: 100, y: viewer.frame.height - 15))
    XCTAssertFalse(button.isHidden)
    button.performClick(nil)
    XCTAssertEqual(stopped, 1)
    viewer.reset()
    XCTAssertTrue(button.isHidden)
  }
}

extension CaptureTests {
  @MainActor func testViewerDragBackDoesNotClickSource() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip()
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 480))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    var stopped = 0
    viewer.dismiss = { stopped += 1 }
    viewer.send = { _ in XCTFail("Drag leaked input") }
    viewer.show(frame, "Test", landing: Landing(edge: .top, fraction: 0.5))
    let view = try XCTUnwrap(viewer.contentView)
    let start = CGPoint(x: viewer.frame.midX, y: viewer.frame.maxY - 20)
    let end = CGPoint(x: start.x, y: NSScreen.screens.map { $0.frame.minY }.min()! + 2)
    func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: viewer.convertPoint(fromScreen: point),
          modifierFlags: [], timestamp: 0, windowNumber: viewer.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1))
    }
    view.mouseDown(with: try event(.leftMouseDown, start))
    view.mouseDragged(with: try event(.leftMouseDragged, end))
    XCTAssertEqual(stopped, 0)
    view.mouseUp(with: try event(.leftMouseUp, end))
    XCTAssertEqual(stopped, 1)
  }
}

extension CaptureTests {
  @MainActor func testViewerCanReceiveFocusInBackgroundCore() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip()
    }
    let app = NSApplication.shared
    let original = app.activationPolicy()
    defer { app.setActivationPolicy(original) }
    guard original == .prohibited || app.setActivationPolicy(.prohibited) else {
      throw XCTSkip("Cannot simulate agent")
    }
    let viewer = Viewer()
    defer { viewer.reset() }
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 480))
    let frame = try XCTUnwrap(Frame.decode(Frame.encode(image, UUID())))
    viewer.show(frame, "Test", landing: Landing(edge: .bottom, fraction: 0.5))
    XCTAssertEqual(app.activationPolicy(), .accessory)
  }
}

extension CaptureTests {
  @MainActor func testViewerReservesCloseShortcutDuringKoreanInput() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip()
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let view = try XCTUnwrap(viewer.contentView)
    var stopped = 0
    viewer.dismiss = { stopped += 1 }
    viewer.send = { _ in XCTFail("Close shortcut must not reach the original app") }
    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero,
        modifierFlags: .command, timestamp: 0, windowNumber: viewer.windowNumber, context: nil,
        characters: "w", charactersIgnoringModifiers: "ㅈ", isARepeat: false, keyCode: 13))
    XCTAssertTrue(viewer.performKeyEquivalent(with: event))
    XCTAssertEqual(stopped, 1)
    view.keyDown(with: event)
    XCTAssertEqual(stopped, 2)
  }
}

extension CaptureTests {
  @MainActor func testContentDragSendsHeldButtonUntilRelease() throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let viewer = Viewer()
    defer { viewer.reset() }
    let view = try XCTUnwrap(viewer.contentView)
    let image = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 800))
    viewer.show(try XCTUnwrap(Frame.decode(Frame.encode(image, UUID()))), "Test", landing: nil)
    var actions = [Action]()
    viewer.send = { actions.append($0) }
    let start = viewer.frame
    let size = view.bounds.size
    func event(
      _ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, flags: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: size.width * x, y: size.height * y),
          modifierFlags: flags, timestamp: 0, windowNumber: viewer.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.5))
    view.mouseDragged(with: try event(.leftMouseDragged, 0.5, 0.25))
    view.mouseDragged(with: try event(.leftMouseDragged, 0.75, 0.75))
    view.mouseUp(with: try event(.leftMouseUp, 0.75, 0.75))
    let target = Target(id: 42, pid: 123, bounds: CGRect(x: 2500, y: 1300, width: 800, height: 400))
    let events = try actions.flatMap { action in
      target.events(for: try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(action)))
    }
    XCTAssertEqual(
      events.map(\.type), [.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp])
    XCTAssertEqual(
      events.map(\.location),
      [
        CGPoint(x: 2700, y: 1500), CGPoint(x: 2900, y: 1600), CGPoint(x: 3100, y: 1400),
        CGPoint(x: 3100, y: 1400),
      ])
    XCTAssertTrue(events.allSatisfy { NSEvent(cgEvent: $0)?.windowNumber == 42 })
    XCTAssertEqual(viewer.frame, start)
    actions.removeAll()
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.5, flags: .option))
    view.mouseDragged(with: try event(.leftMouseDragged, 0.5, 0.5))
    view.mouseUp(with: try event(.leftMouseUp, 0.5, 0.5))
    XCTAssertTrue(actions.isEmpty)
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.5))
    view.mouseDragged(with: try event(.leftMouseDragged, 1.25, -0.25))
    view.mouseUp(with: try event(.leftMouseUp, 1.25, -0.25))
    let edge = CGPoint(x: 0.999999, y: 0.999999)
    XCTAssertEqual(
      actions,
      [
        .pointer(.down, CGPoint(x: 0.25, y: 0.5), 1), .pointer(.drag, edge, 1),
        .pointer(.up, edge, 1),
      ])
    actions.removeAll()
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.5))
    viewer.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    view.mouseUp(with: try event(.leftMouseUp, 0.75, 0.25))
    let first = CGPoint(x: 0.25, y: 0.5)
    XCTAssertEqual(actions, [.pointer(.down, first, 1), .pointer(.up, first, 1)])
  }
}
