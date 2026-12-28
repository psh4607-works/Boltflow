// SPDX-License-Identifier: MIT

import CoreImage
import ScreenCaptureKit

final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
  let id = UUID()
  let window: SCWindow
  var output: (Data) -> Void = { _ in }
  var failure: (String) -> Void = { _ in }
  private let queue = DispatchQueue(label: "windows.capture", qos: .userInteractive)
  private var stream: SCStream?
  private var busy = false
  private var pending: CVPixelBuffer?
  private var configured = CGSize.zero
  private var requested = CGSize.zero
  private var updating = false
  init(_ window: SCWindow) { self.window = window }
  private func pixels(for size: CGSize, scaleFactor: CGFloat) -> CGSize {
    let scale = min(
      scaleFactor,
      CGFloat(Frame.maxSide) / max(size.width, size.height),
      sqrt(CGFloat(Frame.maxPixels) / (size.width * size.height)))
    return CGSize(
      width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
  }
  private func configuration(_ pixels: CGSize) -> SCStreamConfiguration {
    let config = SCStreamConfiguration()
    config.width = Int(pixels.width)
    config.height = Int(pixels.height)
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    config.ignoreGlobalClipSingleWindow = true
    config.scalesToFit = true
    config.preservesAspectRatio = true
    return config
  }
  @MainActor func start() async throws {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    configured = pixels(for: window.frame.size, scaleFactor: CGFloat(filter.pointPixelScale))
    requested = configured
    let config = configuration(configured)
    let source = SCStream(filter: filter, configuration: config, delegate: self)
    try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    stream = source
    try await source.startCapture()
  }
  func stop() {
    stream?.stopCapture(completionHandler: nil)
    stream = nil
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async { self.failure(error.localizedDescription) }
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard
      let info =
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]])?.first, let status = info[.status] as? Int,
      status == SCFrameStatus.complete.rawValue, let buffer = sample.imageBuffer
    else { return }
    if let raw = info[.screenRect] as? NSDictionary,
      let rect = CGRect(dictionaryRepresentation: raw),
      !rect.isEmpty, let scale = info[.scaleFactor] as? CGFloat, scale > 0
    {
      requested = pixels(for: rect.size, scaleFactor: scale)
      if requested != configured {
        pending = nil
        resize(stream)
        return
      }
      guard CVPixelBufferGetWidth(buffer) == Int(requested.width),
        CVPixelBufferGetHeight(buffer) == Int(requested.height)
      else { return }
    }
    if busy {
      pending = buffer
      return
    }
    encode(buffer)
  }
  // The sample queue owns the resize state. Coalesce changes during a live resize.
  private func resize(_ source: SCStream) {
    guard !updating, configured != requested else { return }
    let size = requested
    updating = true
    source.updateConfiguration(configuration(size)) { [weak self] error in
      guard let self else { return }
      self.queue.async {
        self.updating = false
        if let error {
          DispatchQueue.main.async { self.failure(error.localizedDescription) }
          return
        }
        self.configured = size
        self.resize(source)
      }
    }
  }
  private func encode(_ buffer: CVPixelBuffer) {
    let bytes = Frame.encode(CIImage(cvPixelBuffer: buffer), id)
    guard !bytes.isEmpty else { return }
    busy = true
    DispatchQueue.main.async { self.output(bytes) }
  }
  func acknowledge() {
    queue.async {
      self.busy = false
      if let latest = self.pending {
        self.pending = nil
        self.encode(latest)
      }
    }
  }
}

struct StreamMeter {
  private var start: Double?
  private var frames = 0
  private var total = 0
  private var elapsed = 0.0
  mutating func record(bytes: Int, sent: Double, ack: Double) -> String? {
    let begin = start ?? sent
    start = begin
    frames += 1
    total += bytes
    elapsed += ack - sent
    let interval = ack - begin
    guard interval >= 1 else { return nil }
    defer { self = StreamMeter() }
    return String(
      format: "%.1f fps · %.1f Mbps · %.0f ms ACK", locale: Locale(identifier: "en_US_POSIX"),
      Double(frames) / interval, Double(total) * 8e-6 / interval, elapsed * 1000 / Double(frames))
  }
}
