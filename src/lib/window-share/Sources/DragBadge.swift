// SPDX-License-Identifier: MIT
import AppKit
import UniformTypeIdentifiers

struct DragItem: Codable, Equatable {
  static let limit = 4
  let name: String
  let folder: Bool

  static func preview(_ urls: [URL]) -> [DragItem] {
    urls.prefix(limit).map { DragItem(name: $0.lastPathComponent, folder: $0.hasDirectoryPath) }
  }

  var title: String {
    name.components(separatedBy: .controlCharacters.union(.newlines)).joined(separator: " ")
  }
}

@MainActor final class DragBadge {
  private var monitor: Any?
  private let panel: NSPanel = {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    return panel
  }()

  func show(count: Int, items: [DragItem]) {
    hide()
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) {
      [weak self] _ in self?.move()
    }
    update(count: count, items: items)
    panel.orderFrontRegardless()
  }

  func update(count: Int, items: [DragItem]) {
    let view = CopyPreview(count: count, items: items)
    panel.setContentSize(view.frame.size)
    panel.contentView = view
    move()
  }

  nonisolated static func origin(for size: CGSize, pointer: CGPoint, screen: CGRect) -> CGPoint {
    let right = pointer.x + 10
    let below = pointer.y - size.height - 6
    let x = right + size.width <= screen.maxX ? right : pointer.x - size.width - 10
    let y = below >= screen.minY ? below : pointer.y + 6
    return CGPoint(
      x: max(screen.minX, x), y: min(screen.maxY - size.height, y))
  }

  private func move() {
    let point = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
    else { return }
    panel.setFrameOrigin(Self.origin(for: panel.frame.size, pointer: point, screen: screen.frame))
  }

  func hide() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    panel.orderOut(nil)
    panel.contentView = nil
  }
}

@MainActor final class CopyPreview: NSView {
  private struct Row {
    let icon: NSImage
    let title: NSAttributedString
    let width: CGFloat

    init(_ item: DragItem) {
      let ext = (item.name as NSString).pathExtension
      let type: UTType = item.folder ? .folder : UTType(filenameExtension: ext) ?? .data
      icon = NSWorkspace.shared.icon(for: type)
      let style = NSMutableParagraphStyle()
      style.lineBreakMode = .byTruncatingMiddle
      title = NSAttributedString(
        string: item.title,
        attributes: [
          .font: NSFont.systemFont(ofSize: 13, weight: .medium),
          .foregroundColor: NSColor.white, .paragraphStyle: style,
        ])
      width = min(300, ceil(title.size().width) + 16)
    }
  }

  private let rows: [Row]
  private let total: NSAttributedString
  private let badgeWidth: CGFloat
  private let rowHeight: CGFloat = 22
  private let margin: CGFloat = 8
  override var isFlipped: Bool { true }

  init(count: Int, items: [DragItem]) {
    rows = items.prefix(min(count, DragItem.limit)).map(Row.init)
    total = NSAttributedString(
      string: count > 1 ? String(count) : "",
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold),
        .foregroundColor: NSColor.white,
      ])
    badgeWidth = count > 1 ? ceil(total.size().width) + 32 : 24
    let listWidth = rows.map(\.width).max().map { $0 + 26 } ?? 0
    super.init(
      frame: NSRect(
        x: 0, y: 0, width: badgeWidth + listWidth + 2 * margin,
        height: max(24, CGFloat(rows.count) * rowHeight) + 2 * margin))
  }

  required init?(coder: NSCoder) { nil }

  override func draw(_ dirtyRect: NSRect) {
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
    shadow.shadowBlurRadius = 5
    shadow.shadowOffset = NSSize(width: 0, height: -1)
    func pill(_ rect: CGRect, color: NSColor, border: CGFloat) {
      let radius = rect.height / 2
      let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
      NSGraphicsContext.saveGraphicsState()
      shadow.set()
      color.setFill()
      path.fill()
      NSGraphicsContext.restoreGraphicsState()
      NSColor.white.withAlphaComponent(border).setStroke()
      path.lineWidth = 1
      path.stroke()
    }

    let badge = CGRect(x: margin, y: margin, width: badgeWidth, height: 24)
    pill(badge, color: NSColor(srgbRed: 0.08, green: 0.72, blue: 0.32, alpha: 1), border: 0.95)
    let plus = NSBezierPath()
    plus.lineWidth = 2.5
    plus.lineCapStyle = .round
    plus.move(to: CGPoint(x: badge.minX + 6.5, y: badge.midY))
    plus.line(to: CGPoint(x: badge.minX + 17.5, y: badge.midY))
    plus.move(to: CGPoint(x: badge.minX + 12, y: badge.midY - 5.5))
    plus.line(to: CGPoint(x: badge.minX + 12, y: badge.midY + 5.5))
    NSColor.white.setStroke()
    plus.stroke()
    total.draw(at: CGPoint(x: badge.minX + 23, y: badge.midY - total.size().height / 2))

    for (index, row) in rows.enumerated() {
      let y = badge.midY + CGFloat(index) * rowHeight
      let label = CGRect(x: badge.maxX + 26, y: y - 10, width: row.width, height: 20)
      pill(label, color: NSColor(srgbRed: 0.02, green: 0.51, blue: 0.29, alpha: 0.96), border: 0.35)
      row.icon.draw(
        in: CGRect(x: label.minX - 21, y: y - 9, width: 18, height: 18),
        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      let height = row.title.size().height
      row.title.draw(
        in: CGRect(x: label.minX + 8, y: y - height / 2, width: row.width - 16, height: height))
    }
  }
}
