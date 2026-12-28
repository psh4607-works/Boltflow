// SPDX-License-Identifier: MIT

import AppKit
import WebKit
import XCTest

@testable import DeskflowWindows

final class WebDragTests: XCTestCase {
  // Exercise WebKit in an isolated test view. Don't post events to the desktop.
  @MainActor func testSelectionInWebContent() async throws {
    guard ProcessInfo.processInfo.environment["DESKFLOW_CAPTURE_TEST"] == "1" else {
      throw XCTSkip("Requires WindowServer")
    }
    _ = NSApplication.shared
    let rect = CGRect(x: 0, y: 0, width: 800, height: 400)
    let window = NSWindow(
      contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    defer { window.orderOut(nil) }
    let web = WKWebView(frame: rect)
    window.contentView = web
    web.loadHTMLString(
      """
      <body style="margin:0;padding:100px;font:30px/50px monospace">
      ABCDEFGHIJKLMNOPQRSTUVWXYZ
      <input type="range" id="slider" value="0" style="position:absolute;left:100px;top:200px;margin:0;width:300px;height:50px">
      <script>
      window.trace = []
      for (const type of ["mousedown", "mousemove", "mouseup"]) {
        document.addEventListener(type, e => trace.push([type, e.clientX, e.clientY, e.buttons]))
      }
      </script>
      </body>
      """, baseURL: nil)
    for _ in 0..<100 where web.isLoading { try await Task.sleep(for: .milliseconds(30)) }
    XCTAssertFalse(web.isLoading)
    window.makeFirstResponder(web)
    let target = Target(id: CGWindowID(window.windowNumber), pid: getpid(), bounds: rect)
    let input = WindowInput { event, _ in
      guard let local = NSEvent(cgEvent: event) else { return XCTFail("Invalid mouse event") }
      switch local.type {
      case .leftMouseDown: web.mouseDown(with: local)
      case .leftMouseDragged: web.mouseDragged(with: local)
      case .leftMouseUp: web.mouseUp(with: local)
      default: XCTFail("Unexpected event")
      }
    }
    func drag(at y: CGFloat) async throws {
      for (phase, x) in [
        (PointerPhase.down, 101), (.drag, 145), (.drag, 220), (.drag, 290), (.up, 290),
      ] {
        let action = Action.pointer(
          phase, CGPoint(x: CGFloat(x) / rect.width, y: y / rect.height), 1)
        input.deliver(action, to: target)
        try await Task.sleep(for: .milliseconds(35))
      }
    }
    try await drag(at: 125)
    let selection = try await web.evaluateJavaScript("String(getSelection())") as? String
    let trace = try await web.evaluateJavaScript("JSON.stringify(trace)") as? String
    XCTAssertTrue(
      selection?.hasPrefix("ABCDEFG") == true,
      "Selection \(selection ?? "-"), trace \(trace ?? "-")")
    try await drag(at: 225)
    let slider =
      try await web.evaluateJavaScript("document.getElementById('slider').valueAsNumber") as? Int
    XCTAssertGreaterThan(slider ?? 0, 50)
  }
}
