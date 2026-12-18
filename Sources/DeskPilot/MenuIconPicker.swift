import SwiftUI
import UniformTypeIdentifiers

struct MenuItemIcon: View {
  let item: MenuEntry
  var compact = false
  var editing = false
  private var symbol: String {
    NSImage(systemSymbolName: item.icon, accessibilityDescription: nil) == nil ? "app" : item.icon
  }
  var body: some View {
    let size: CGFloat = compact ? 16 : 30
    let png = item.iconPNG
    let background = item.customIcon?.background
    if png != nil || background != nil,
      let image = MenuIcon.render(symbol: item.icon, png: png, background: background, size: size)
    {
      Image(nsImage: image).renderingMode(.original).resizable().interpolation(.high)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    } else if compact {
      Image(systemName: symbol).frame(width: size, height: size).accessibilityHidden(true)
    } else if editing || item.customIcon != nil {
      Image(systemName: symbol).font(.system(size: 18, weight: .medium))
        .frame(width: size, height: size).accessibilityHidden(true)
    } else {
      Badge(
        symbol: symbol,
        color: item.group || item.ext != nil || item.rule.kind == .app
          ? .blue : item.rule.kind == .shell ? .teal : .indigo, size: size)
    }
  }
}

struct MenuIconPicker: View {
  @Binding var selection: MenuIcon?
  let draft: MenuEntry
  @State private var symbols = false
  @State private var invalidImage = false
  private var systemSelected: Bool {
    if case .symbol = selection { return true }
    return false
  }
  private var pictureSelected: Bool {
    if case .picture = selection { return true }
    return false
  }

  var body: some View {
    HStack(spacing: 10) {
      MenuItemIcon(item: draft, editing: true)
      if draft.canFollowApp {
        Button("跟随应用") { selection = nil }
          .buttonStyle(Pill(primary: selection == nil, small: true))
          .help("使用下方所选应用的图标，切换应用时自动更新")
      }
      Button("系统图标", systemImage: "square.grid.2x2") { symbols = true }
        .buttonStyle(Pill(primary: systemSelected, small: true))
        .popover(isPresented: $symbols) {
          MenuSymbols(selected: draft.icon) { symbol in
            selection = .symbol(symbol, background: selection?.background)
            symbols = false
          }
        }
      Button("自定义图片…", systemImage: "photo") { choosePicture() }
        .buttonStyle(Pill(primary: pictureSelected, small: true))
      Spacer(minLength: 0)
      Button("恢复默认") { selection = nil }.buttonStyle(.link)
        .font(.system(size: 13)).foregroundStyle(
          selection == nil ? Color.quiet.opacity(0.55) : Color.action
        )
        .disabled(selection == nil)
    }.controlSize(.regular)
      .alert("无法读取图标", isPresented: $invalidImage) {
        Button("好", role: .cancel) {}
      } message: {
        Text("请重新选择有效的图片，例如 PNG、JPEG 或 ICNS。")
      }
  }
  private func choosePicture() {
    let panel = NSOpenPanel()
    panel.title = "选择菜单图标"
    panel.prompt = "使用图片"
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard let data = MenuIcon.thumbnail(at: url) else {
      invalidImage = true
      return
    }
    selection = .picture(data)
  }
}

struct SymbolBackgroundPicker: View {
  @Binding var selection: SymbolBackground?
  private static let presets: [(name: String, rgb: UInt32)] = [
    ("蓝色", 0x2865E8), ("靛蓝", 0x5856D6), ("紫色", 0x9936CC), ("玫红", 0xDA255C),
    ("橙色", 0xFF9500), ("黄色", 0xFFCC00), ("绿色", 0x34C759), ("青色", 0x0D9488),
    ("石墨灰", 0x535965),
  ]
  private var color: Binding<Color> {
    Binding(
      get: { Color(nsColor: (selection ?? SymbolBackground(Self.presets[0].rgb)).color) },
      set: { value in
        if let background = SymbolBackground(NSColor(value)) { selection = background }
      })
  }
  var body: some View {
    HStack(spacing: 6) {
      Button("无背景") { selection = nil }
        .buttonStyle(Pill(primary: selection == nil, small: true))
      ForEach(Self.presets, id: \.rgb) { preset in
        let fill = SymbolBackground(preset.rgb)
        let selected = selection == fill
        Button {
          selection = fill
        } label: {
          Circle().fill(Color(nsColor: fill.color)).frame(width: 21, height: 21)
            .overlay {
              if selected {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                  .foregroundStyle(Color(nsColor: fill.foreground))
              }
            }
            .frame(width: 24, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).help(preset.name).accessibilityLabel(preset.name)
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
      Spacer(minLength: 0)
      HStack(spacing: 2) {
        Text("自定义").font(.system(size: 13))
        ColorPicker("自定义图标背景色", selection: color, supportsOpacity: false)
          .labelsHidden().fixedSize().clipShape(RoundedRectangle(cornerRadius: 5).inset(by: 3))
          .help("选择自定义背景色")
      }
    }.controlSize(.regular)
  }
}

struct MenuSymbols: View {
  let selected: String
  let choose: (String) -> Void
  @State private var query = ""
  @State private var hovering: String?
  static let common = [
    "folder", "folder.fill", "folder.badge.plus", "externaldrive", "doc", "doc.text",
    "doc.badge.plus", "doc.on.doc",
    "terminal", "terminal.fill", "chevron.left.forwardslash.chevron.right", "curlybraces",
    "applescript", "command", "keyboard", "app",
    "square.and.pencil", "pencil", "scissors", "paperclip", "link", "archivebox", "trash", "tag",
    "photo", "camera", "film", "music.note", "book", "note.text", "textformat", "list.bullet",
    "square.and.arrow.up", "square.and.arrow.down", "arrow.up.right.square",
    "arrow.triangle.2.circlepath", "globe", "icloud", "paperplane", "envelope",
    "star", "heart", "flag", "pin", "bolt", "magnifyingglass", "gearshape",
    "wrench.and.screwdriver",
  ]
  private var results: [String] {
    let name = query.trimmed.lowercased()
    if name.isEmpty { return Self.common }
    var names = Self.common.filter { $0.contains(name) }
    if !names.contains(name), name.count <= 128,
      NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    {
      names.insert(name, at: 0)
    }
    return names
  }
  var body: some View {
    let choices = results
    VStack(alignment: .leading, spacing: 12) {
      Text("选择系统图标").font(.sectionTitle)
      TextField("搜索或输入完整的 SF Symbols 名称", text: $query)
        .textFieldStyle(.roundedBorder).controlSize(.regular)
        .onSubmit {
          if let only = choices.first, choices.count == 1 || only == query.trimmed.lowercased() {
            choose(only)
          }
        }
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 5), count: 8), spacing: 6) {
        ForEach(choices, id: \.self) { name in
          Button {
            choose(name)
          } label: {
            Image(systemName: name).font(.system(size: 17)).frame(width: 36, height: 33)
              .foregroundStyle(name == selected ? Color.white : Color.textInk)
              .background(
                name == selected ? Color.action : hovering == name ? Color.soft : .clear,
                in: RoundedRectangle(cornerRadius: 7)
              )
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(name).help(name)
            .onHover { inside in
              if inside { hovering = name } else if hovering == name { hovering = nil }
            }
        }
      }.frame(height: 228, alignment: .top)
        .overlay { if choices.isEmpty { Text("未找到图标").foregroundStyle(Color.quiet) } }
      Text(hovering ?? selected).font(.system(size: 12)).foregroundStyle(Color.quiet).lineLimit(1)
    }.frame(width: 323).padding(16)
  }
}
