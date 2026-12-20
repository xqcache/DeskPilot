import SwiftUI

extension Color {
  static func pilot(_ light: Int, _ dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: 1)
      })
  }
  static let paper = pilot(0xFFFFFF, 0x292B34)
  static let canvas = pilot(0xF7F8FB, 0x1C1D24)
  static let textInk = pilot(0x202536, 0xF1F3FF)
  static let quiet = pilot(0x656D80, 0xB5BCCC)
  static let strokeLine = pilot(0xE3E7EF, 0x40424E)
  static let action = pilot(0x296AF4, 0x5896FF)
  static let soft = pilot(0xEFF2F7, 0x353845)
}
extension Font {
  static let sectionTitle = Font.system(size: 15, weight: .semibold)
}
