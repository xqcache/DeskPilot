import AppKit
import ImageIO
import UniformTypeIdentifiers

// A nil override follows the target app or the action’s default symbol. Pictures are copied into
// the menu as small, metadata-free PNGs; Finder never opens the user's file.
enum MenuIcon: Codable, Equatable {
  case symbol(String)
  case picture(Data)

  static let side = 64
  static let maxBytes = 32 * 1024

  static func thumbnail(at url: URL) -> Data? {
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
      return nil
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: side,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    return thumbnail(image)
  }

  static func thumbnail(_ image: CGImage) -> Data? {
    guard
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let scale = CGFloat(side) / CGFloat(max(image.width, image.height))
    let w = CGFloat(image.width) * scale
    let h = CGFloat(image.height) * scale
    context.interpolationQuality = .high
    context.draw(
      image, in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h)
    )
    guard let result = context.makeImage(),
      let data = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]),
      data.count <= maxBytes
    else { return nil }
    return data
  }

  static func pictureImage(_ data: Data, size: CGFloat) -> NSImage? {
    guard data.count <= maxBytes,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetType(source) as String? == UTType.png.identifier,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      properties[kCGImagePropertyPixelWidth] as? Int == side,
      properties[kCGImagePropertyPixelHeight] as? Int == side,
      let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
  }

  static func render(symbol: String, png: Data?, size: CGFloat = 16) -> NSImage? {
    if let png, let image = pictureImage(png, size: size) { return image }
    return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
  }
}
