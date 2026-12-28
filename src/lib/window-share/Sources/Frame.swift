// SPDX-License-Identifier: MIT

import AppKit

struct Frame {
  static let maxSide = 6144
  static let maxPixels = 6144 * 3456
  static let maxBytes = 24 * 1024 * 1024
  let id: UUID
  let image: CGImage
  private static let context = CIContext(options: [.cacheIntermediates: false])
  static func encode(_ image: CIImage, _ id: UUID) -> Data {
    for quality in [0.94, 0.82, 0.65] {
      guard
        let jpeg = context.jpegRepresentation(
          of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
          options: [
            CIImageRepresentationOption(
              rawValue: kCGImageDestinationLossyCompressionQuality as String): quality
          ]), jpeg.count <= maxBytes - 36
      else { continue }
      return Data(id.uuidString.utf8) + jpeg
    }
    return Data()
  }
  static func decode(_ data: Data) -> Frame? {
    guard let id = UUID(uuidString: String(decoding: data.prefix(36), as: UTF8.self)),
      let source = CGImageSourceCreateWithData(Data(data.dropFirst(36)) as CFData, nil),
      CGImageSourceGetType(source) as String? == "public.jpeg",
      let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let w = meta[kCGImagePropertyPixelWidth] as? Int,
      let h = meta[kCGImagePropertyPixelHeight] as? Int,
      (1...maxSide).contains(w), (1...maxSide).contains(h), w * h <= maxPixels,
      let image = CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else { return nil }
    return Frame(id: id, image: image)
  }
}
