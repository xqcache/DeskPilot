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
struct Art: View {
  let name: String
  init(_ name: String) { self.name = name }
  private static let images: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 10
    return cache
  }()
  static func image(_ name: String) -> NSImage {
    if let image = images.object(forKey: name as NSString) { return image }
    let file = "Artwork/\(name)@2x.png"
    let bundled = Bundle.main.resourceURL?.appendingPathComponent(file)
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        "Resources/" + file)
    let image =
      bundled.flatMap { NSImage(contentsOf: $0) } ?? NSImage(contentsOf: source) ?? NSImage()
    images.setObject(image, forKey: name as NSString)
    return image
  }
  var body: some View {
    Image(nsImage: Self.image(name)).resizable().interpolation(.high).accessibilityHidden(true)
  }
}
struct AppMark: View {
  var size: CGFloat
  var body: some View {
    Image(nsImage: NSApplication.shared.applicationIconImage).resizable().interpolation(.high)
      .frame(width: size, height: size).accessibilityHidden(true)
  }
}
struct Badge: View {
  let symbol: String
  let color: Color
  var size: CGFloat = 24
  var body: some View {
    Group {
      if symbol == GraphicsCard.name {
        Image(nsImage: GraphicsCard.image).renderingMode(.template).resizable().scaledToFit()
          .frame(width: size * 0.73)
      } else {
        Image(systemName: symbol).font(.system(size: size * 0.55, weight: .medium))
      }
    }.foregroundStyle(.white)
      .frame(width: size, height: size).background(
        color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28)
      ).accessibilityHidden(true)
  }
}
struct PageIcon: View {
  let page: Page
  var size: CGFloat = 24
  var body: some View { Badge(symbol: page.symbol, color: page.color, size: size) }
}
struct Caption: View {
  let title: String
  let note: String
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1)
      if !note.isEmpty {
        Text(note).font(.system(size: 12.5)).foregroundStyle(Color.quiet).lineLimit(2).fixedSize(
          horizontal: false, vertical: true)
      }
    }.help(note)
  }
}
struct Box<Content: View>: View {
  var inset: CGFloat = 20
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content() }.frame(
      maxWidth: .infinity, alignment: .leading
    )
    .padding(.horizontal, inset).background(Color.paper, in: RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.strokeLine, lineWidth: 0.9))
    .shadow(color: Color.black.opacity(0.025), radius: 4, y: 2)
  }
}
struct Hairline: View {
  var body: some View { Rectangle().fill(Color.strokeLine).frame(height: 1) }
}
struct Setting<Content: View>: View {
  let name: String
  var height: CGFloat
  @ViewBuilder var control: () -> Content
  init(_ name: String, _ height: CGFloat = 53, @ViewBuilder control: @escaping () -> Content) {
    self.name = name
    self.height = height
    self.control = control
  }
  var body: some View {
    HStack(spacing: 10) {
      Text(name).lineLimit(2)
      Spacer(minLength: 4)
      control()
    }.frame(minHeight: height)
  }
}
struct Pill: ButtonStyle {
  var primary = false
  var small = false
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label.font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
      .padding(.horizontal, small ? 13 : 16).frame(height: small ? 28 : 32)
      .foregroundStyle(primary ? Color.white : Color.textInk)
      .background(primary ? Color.action : Color.paper, in: Capsule())
      .overlay(Capsule().stroke(primary ? Color.clear : Color.strokeLine))
      .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1).contentShape(Capsule())
      .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
  }
}
struct PilotSwitch: ToggleStyle {
  var small = false
  @Environment(\.isEnabled) var enabled
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  func makeBody(configuration: ToggleStyleConfiguration) -> some View {
    let width: CGFloat = small ? 30 : 36
    let height: CGFloat = small ? 18 : 22
    return Button {
      configuration.isOn.toggle()
    } label: {
      Capsule().fill(configuration.isOn ? Color.action : Color.pilot(0xCACFD9, 0x555A67))
        .frame(width: width, height: height).overlay(
          alignment: configuration.isOn ? .trailing : .leading
        ) {
          Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.18), radius: 1, y: 1)
        }.animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
    }.buttonStyle(.plain).opacity(enabled ? 1 : 0.5)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
      }
  }
}
struct KeyCaps: View {
  let combo: Combo
  var body: some View {
    HStack(spacing: 5) {
      ForEach(Array(combo.parts.enumerated()), id: \.offset) { _, key in
        Text(key).font(.system(size: 14, weight: .medium)).padding(.horizontal, 6).frame(
          minWidth: 28, minHeight: 26
        )
        .background(Color.canvas, in: RoundedRectangle(cornerRadius: 6)).overlay(
          RoundedRectangle(cornerRadius: 6).stroke(Color.strokeLine)
        ).shadow(color: .black.opacity(0.12), radius: 0, y: 1)
      }
    }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(combo.label)
  }
}
extension Combo {
  var parts: [String] {
    let prefix = label.prefix { "⌃⌥⇧⌘".contains($0) }
    return prefix.map(String.init) + [String(label.dropFirst(prefix.count))]
  }
}
struct AppGlyph: View {
  let id: String
  var size: CGFloat = 40
  var body: some View {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
        .frame(width: size, height: size)
    } else {
      Badge(symbol: "app.dashed", color: .gray, size: size * 0.9).frame(width: size, height: size)
    }
  }
}
struct Choice<Value: Hashable>: View {
  let title: String
  @Binding var value: Value
  let values: [Value]
  var width: CGFloat?
  let name: (Value) -> String
  init(
    _ title: String, _ binding: Binding<Value>, _ values: [Value], width: CGFloat? = 154,
    name: @escaping (Value) -> String
  ) {
    self.title = title
    _value = binding
    self.values = values
    self.width = width
    self.name = name
  }
  var body: some View {
    Menu {
      Picker(title, selection: $value) { ForEach(values, id: \.self) { v in Text(name(v)).tag(v) } }
        .pickerStyle(.inline).labelsHidden()
    } label: {
      HStack {
        Text(name(value)).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 3)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
      }
      .padding(.horizontal, 12).frame(height: 31).font(.system(size: 13, weight: .medium))
      .foregroundStyle(Color.textInk)
      .background(Color.soft, in: RoundedRectangle(cornerRadius: 8))
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(width: width)
      .accessibilityLabel(title).accessibilityValue(name(value))
  }
}
struct Meter: View {
  let name: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let display: String
  var labelWidth: CGFloat = 100
  var body: some View {
    HStack(spacing: 14) {
      Text(name).frame(width: labelWidth, alignment: .leading)
      Slider(value: $value, in: range).accessibilityLabel(name).accessibilityValue(display)
      Text(display).monospacedDigit().font(.system(size: 13, weight: .medium)).frame(
        width: 79, alignment: .trailing)
    }.frame(minHeight: 53)
  }
}

struct SettingsTabs: View {
  let labels: [String]
  @Binding var tab: Int
  var body: some View {
    HStack(spacing: 26) {
      ForEach(labels.indices, id: \.self) { i in
        Button {
          tab = i
        } label: {
          Text(labels[i]).font(.system(size: 14, weight: tab == i ? .semibold : .medium))
            .foregroundStyle(tab == i ? Color.action : Color.quiet).padding(.horizontal, 4).frame(
              height: 45
            )
            .overlay(alignment: .bottom) {
              Capsule().fill(tab == i ? Color.action : .clear).frame(height: 3)
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
      }
      Spacer()
    }.background(alignment: .bottom) { Hairline() }
  }
}
