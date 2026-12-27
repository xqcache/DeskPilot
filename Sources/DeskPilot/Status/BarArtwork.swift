import SwiftUI

enum BarArtwork {
  static func tint(_ key: Metric) -> NSColor {
    key == .upload ? .systemOrange : NSColor(key.tint)
  }

  // Draw in the 16 pt slot used by template symbols so readings never shift.
  static func glyph(_ key: Metric?, value: Double?, fallback: NSImage, mouse: Bool = false)
    -> NSImage
  {
    NSImage(size: NSSize(width: 16, height: 16), flipped: false) { bounds in
      guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
      ctx.saveGState()
      defer { ctx.restoreGState() }
      let color = key.map(tint) ?? .systemGreen
      let fraction = CGFloat(min(100, max(0, value ?? 0))) / 100
      if key == .gpu {
        for (i, height) in [6, 11, 9, 14].enumerated() {
          let h = CGFloat(height)
          let rect = CGRect(x: CGFloat(i) * 4, y: 1, width: 3, height: h)
          let part = min(1, max(0, 4 * fraction - CGFloat(i)))
          ctx.setFillColor(color.withAlphaComponent(0.28 + part * 0.72).cgColor)
          ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 1, cornerHeight: 1, transform: nil))
          ctx.fillPath()
        }
      } else if key == .cpu || key == .memory || mouse {
        let cpu = key == .cpu
        let start: CGFloat = cpu ? -.pi * 0.75 : .pi / 2
        let sweep: CGFloat = cpu ? .pi * 1.5 : .pi * 2
        let center = CGPoint(x: 8, y: cpu ? 7 : 8)
        let angle = start - fraction * sweep
        ctx.setLineWidth(2.1)
        ctx.setLineCap(.round)
        func arc(_ end: CGFloat, _ ink: NSColor) {
          ctx.setStrokeColor(ink.cgColor)
          ctx.addArc(center: center, radius: 6.5, startAngle: start, endAngle: end, clockwise: true)
          ctx.strokePath()
        }
        arc(start - sweep, .tertiaryLabelColor)
        if fraction > 0 { arc(angle, color) }
        ctx.setFillColor(NSColor.labelColor.cgColor)
        if cpu {
          if value != nil {
            ctx.setStrokeColor(NSColor.labelColor.cgColor)
            ctx.move(to: center)
            ctx.addLine(to: CGPoint(x: 8 + 4 * cos(angle), y: 7 + 4 * sin(angle)))
            ctx.strokePath()
          }
          ctx.fillEllipse(in: CGRect(x: 6, y: 5, width: 4, height: 4))
        } else if mouse {
          ctx.addPath(
            CGPath(
              roundedRect: CGRect(x: 6, y: 4, width: 4, height: 8),
              cornerWidth: 2, cornerHeight: 2, transform: nil))
          ctx.fillPath()
        } else {
          ctx.fillEllipse(in: CGRect(x: 5, y: 5, width: 6, height: 6))
        }
      } else {
        let scale = min(16 / fallback.size.width, 16 / fallback.size.height)
        let w = fallback.size.width * scale
        let h = fallback.size.height * scale
        fallback.draw(in: CGRect(x: 8 - w / 2, y: 8 - h / 2, width: w, height: h))
        color.setFill()
        bounds.fill(using: .sourceIn)
      }
      return true
    }
  }

  static func text(_ key: Metric, sample: Reading?, preferences: BarPreferences) -> NSImage {
    let title: String
    switch key {
    case .cpu, .cpuTemp: title = "CPU"
    case .gpu, .gpuTemp: title = "GPU"
    case .memory: title = L("内存")
    case .disk: title = L("磁盘剩余")
    case .upload: title = L("上传")
    case .download: title = L("下载")
    case .power: title = L("功率")
    case .cost: title = L("电费")
    }
    let value =
      key == .memory && preferences.gigabytes
      ? sample?.capacity?.amount ?? "—" : key.value(sample?.value)
    let reserved: CGFloat =
      key.network || key == .cost
      ? 60 : (key == .power || key == .memory && preferences.gigabytes ? 48 : 38)
    func measure(_ line: String, _ size: CGFloat) -> CGFloat {
      let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
      return ceil((line as NSString).size(withAttributes: [.font: font]).width)
    }
    let width =
      preferences.width == .compact
      ? min(reserved, max(measure(title, 9), measure(value, 10))) : reserved
    let size = NSSize(width: width + (preferences.width == .spacious ? 16 : 0), height: 22)
    let image = NSImage(size: size, flipped: false) { rect in
      for (line, y, fontSize) in [(title, 16.5, 9.0), (value, 5.5, 10.0)] {
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let string = line as NSString
        let measured = string.size(withAttributes: attrs)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: y)
        ctx.scaleBy(x: min(1, width / max(measured.width, 1)), y: 1)
        string.draw(
          at: CGPoint(x: -measured.width / 2, y: -measured.height / 2), withAttributes: attrs)
        ctx.restoreGState()
      }
      return true
    }
    image.isTemplate = true
    return image
  }
}
