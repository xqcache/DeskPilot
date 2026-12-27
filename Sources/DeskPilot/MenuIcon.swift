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

  static let createFolder = "folder.badge.plus"

  static func render(
    symbol: String, png: Data?, background: SymbolBackground? = nil, size: CGFloat = 16
  ) -> NSImage? {
    if let png, let image = pictureImage(png, size: size) { return image }
    let image =
      NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
    // Finder tints this template for the menu appearance and highlighted row.
    if symbol == createFolder, background == nil,
       let template = image?.withSymbolConfiguration(.preferringMonochrome()) {
      template.isTemplate = true
      return template
    }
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

// Draw at the destination size. Finder and DeskPilot may use different appearances.
enum FileMenuIcon: String, CaseIterable {
  case copyPath, txt, md, docx, json, html, swift, py, sh

  static let formats = allCases.filter { $0 != .copyPath }

  private var palette: (light: UInt32, dark: UInt32) {
    switch self {
    case .copyPath: return (0x00776F, 0x63E3D2)
    case .txt: return (0x506780, 0xAEC7E1)
    case .md: return (0x006D85, 0x69D7EB)
    case .docx: return (0x1653C3, 0x89B8FF)
    case .json: return (0x965409, 0xFFD06D)
    case .html: return (0xBC3E16, 0xFFAA70)
    case .swift: return (0xCC2847, 0xFF92A2)
    case .py: return (0x6440BC, 0xBBA4FF)
    case .sh: return (0x087353, 0x67DEB2)
    }
  }

  func image(size: CGFloat, dark: Bool) -> NSImage {
    let fill = SymbolBackground(dark ? palette.dark : palette.light)
    let ink = fill.foreground
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { bounds in
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      let scale = NSAffineTransform()
      scale.scale(by: bounds.width / 32)
      scale.concat()
      if self == .copyPath {
        fill.color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 3, y: 1, width: 26, height: 27),
                     xRadius: 4, yRadius: 4).fill()
        SymbolBackground(dark ? 0xFFD479 : 0xE79919).color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 9, y: 23, width: 14, height: 8),
                     xRadius: 3, yRadius: 3).fill()
        // A short home path stays readable at Finder's 16-point menu size.
        let path = NSBezierPath()
        path.lineWidth = 2.8
        path.lineCapStyle = .round
        path.move(to: NSPoint(x: 8, y: 12))
        path.curve(to: NSPoint(x: 16, y: 12), controlPoint1: NSPoint(x: 11, y: 17),
                   controlPoint2: NSPoint(x: 13, y: 7))
        path.move(to: NSPoint(x: 19, y: 7))
        path.line(to: NSPoint(x: 24, y: 18))
        ink.setStroke()
        path.stroke()
        return true
      }
      let paper = NSBezierPath(roundedRect: NSRect(x: 3, y: 1, width: 26, height: 30),
                               xRadius: 4, yRadius: 4)
      paper.addClip()
      let page = NSBezierPath()
      page.move(to: .zero)
      for point in [NSPoint(x: 0, y: 31), NSPoint(x: 20, y: 31), NSPoint(x: 29, y: 22),
                    NSPoint(x: 29, y: 0)] { page.line(to: point) }
      page.close()
      fill.color.setFill()
      page.fill()
      let fold = NSBezierPath()
      fold.move(to: NSPoint(x: 20, y: 31))
      fold.line(to: NSPoint(x: 20, y: 25))
      fold.curve(to: NSPoint(x: 23, y: 22), controlPoint1: NSPoint(x: 20, y: 23),
                 controlPoint2: NSPoint(x: 21, y: 22))
      fold.line(to: NSPoint(x: 29, y: 22))
      fold.close()
      ink.withAlphaComponent(dark ? 0.30 : 0.52).setFill()
      fold.fill()

      func stroke(_ points: [(CGFloat, CGFloat)]) {
        let line = NSBezierPath()
        line.lineWidth = 2.5
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        for (x, y) in points {
          if line.elementCount == 0 { line.move(to: NSPoint(x: x, y: y)) }
          else { line.line(to: NSPoint(x: x, y: y)) }
        }
        ink.setStroke()
        line.stroke()
      }
      switch self {
      case .copyPath: break
      case .txt:
        for y: CGFloat in [18, 13, 8] { stroke([(9, y), (y == 8 ? 18 : 23, y)]) }
      case .md:
        stroke([(8, 8), (8, 18), (12, 12), (16, 18), (16, 8)])
        stroke([(22, 18), (22, 8)])
        stroke([(19, 12), (22, 8), (25, 12)])
      case .html:
        stroke([(13, 18), (8, 13), (13, 8)])
        stroke([(19, 18), (24, 13), (19, 8)])
      case .sh:
        stroke([(9, 18), (14, 13), (9, 8)])
        stroke([(16, 8), (23, 8)])
      case .docx, .json, .swift, .py:
        let glyph: String
        switch self {
        case .docx: glyph = "W"
        case .json: glyph = "{}"
        case .swift: glyph = "S"
        default: glyph = "Py"
        }
        let text = NSAttributedString(string: glyph, attributes: [
          .font: NSFont.systemFont(ofSize: self == .py ? 14 : 16, weight: .heavy),
          .foregroundColor: ink,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: 16 - size.width / 2, y: 13 - size.height / 2))
      }
      return true
    }
    image.isTemplate = false
    return image
  }
}
