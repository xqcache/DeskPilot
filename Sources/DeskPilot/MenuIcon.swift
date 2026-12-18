import AppKit
import ImageIO
import UniformTypeIdentifiers

// Store opaque sRGB components so Finder and the editor use the same color in both appearances.
struct SymbolBackground: Codable, Equatable {
  let red: UInt8
  let green: UInt8
  let blue: UInt8

  init(_ rgb: UInt32) {
    red = UInt8(truncatingIfNeeded: rgb >> 16)
    green = UInt8(truncatingIfNeeded: rgb >> 8)
    blue = UInt8(truncatingIfNeeded: rgb)
  }

  init?(_ color: NSColor) {
    guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
    func byte(_ value: CGFloat) -> UInt8 {
      UInt8(clamping: Int((value * 255).rounded()))
    }
    red = byte(rgb.redComponent)
    green = byte(rgb.greenComponent)
    blue = byte(rgb.blueComponent)
  }

  var color: NSColor {
    NSColor(
      srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
  }

  var foreground: NSColor {
    // Choose whichever of black and white has higher contrast against the fill.
    func linear(_ byte: UInt8) -> Double {
      let v = Double(byte) / 255
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    let light = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    return light > 0.179 ? .black : .white
  }
}

// A nil override follows the target app or the action’s default symbol. Pictures are copied into
// the menu as small, metadata-free PNGs; Finder never opens the user's file.
enum MenuIcon: Codable, Equatable {
  case symbol(String, background: SymbolBackground? = nil)
  case picture(Data)

  var background: SymbolBackground? {
    if case .symbol(_, let background) = self { return background }
    return nil
  }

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

  static func render(
    symbol: String, png: Data?, background: SymbolBackground? = nil, size: CGFloat = 16
  ) -> NSImage? {
    if let png, let image = pictureImage(png, size: size) { return image }
    let image =
      NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
    guard let background, let image else { return image }
    let style = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
      .applying(.init(paletteColors: [background.foreground]))
    guard let glyph = image.withSymbolConfiguration(style) else { return image }
    let scale = size * 0.69 / max(glyph.size.width, glyph.size.height)
    let w = glyph.size.width * scale
    let h = glyph.size.height * scale
    let badge = NSImage(size: NSSize(width: size, height: size), flipped: false) { bounds in
      background.color.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: size * 0.24, yRadius: size * 0.24).fill()
      glyph.draw(in: NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h))
      return true
    }
    badge.isTemplate = false
    return badge
  }
}
