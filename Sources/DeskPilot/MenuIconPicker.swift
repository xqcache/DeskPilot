import SwiftUI
import UniformTypeIdentifiers

struct MenuItemIcon: View {
  @Environment(\.colorScheme) private var scheme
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
    if let icon = item.fileIcon {
      Image(nsImage: icon.image(size: size, dark: scheme == .dark)).renderingMode(.original)
        .accessibilityHidden(true)
    } else if png != nil || background != nil,
      let image = MenuIcon.render(symbol: item.icon, png: png, background: background, size: size)
    {
      Image(nsImage: image).renderingMode(.original).resizable().interpolation(.high)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    } else if symbol == MenuIcon.createFolder {
      Image(systemName: symbol).symbolRenderingMode(.monochrome)
        .font(.system(size: compact ? 14 : 20, weight: .regular))
        .frame(width: size, height: size).accessibilityHidden(true)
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
      if draft.hasBuiltInIcon {
        Button(draft.ext == nil ? L("内置图标") : L("按文件类型")) { selection = nil }
          .buttonStyle(Pill(primary: selection == nil, small: true))
          .help(draft.ext == nil ? L("恢复随外观切换的内置图标") : L("根据文件类型和当前外观自动选择内置图标"))
      } else if draft.canFollowApp {
        Button(L("跟随应用")) { selection = nil }
          .buttonStyle(Pill(primary: selection == nil, small: true))
          .help(L("使用下方所选应用的图标，切换应用时自动更新"))
      }
      Button(L("系统图标"), systemImage: "square.grid.2x2") { symbols = true }
        .buttonStyle(Pill(primary: systemSelected, small: true))
        .popover(isPresented: $symbols) {
          MenuSymbols(selected: draft.icon) { symbol in
            selection = .symbol(symbol, background: selection?.background)
            symbols = false
          }
        }
      Button(L("自定义图片…"), systemImage: "photo") { choosePicture() }
        .buttonStyle(Pill(primary: pictureSelected, small: true))
      Spacer(minLength: 0)
      if !draft.hasBuiltInIcon {
        Button(L("恢复默认")) { selection = nil }.buttonStyle(InlineAction())
          .font(.system(size: 13))
          .disabled(selection == nil)
      }
    }.controlSize(.regular)
      .alert(L("无法读取图标"), isPresented: $invalidImage) {
        Button(L("好"), role: .cancel) {}
      } message: {
        Text(L("请重新选择有效的图片，例如 PNG、JPEG 或 ICNS。"))
      }
  }
  private func choosePicture() {
    let panel = NSOpenPanel()
    panel.title = L("选择菜单图标")
    panel.prompt = L("使用图片")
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
    (L("蓝色"), 0x2865E8), (L("靛蓝"), 0x5856D6), (L("紫色"), 0x9936CC), (L("玫红"), 0xDA255C),
    (L("橙色"), 0xFF9500), (L("黄色"), 0xFFCC00), (L("绿色"), 0x34C759), (L("青色"), 0x0D9488),
    (L("石墨灰"), 0x535965),
  ]
  private var color: Binding<Color> {
    Binding(
      get: { Color(nsColor: (selection ?? SymbolBackground(Self.presets[0].rgb)).color) },
      set: { value in
        if let background = SymbolBackground(NSColor(value)) { selection = background }
      })
  }
  var body: some View {
    HStack(spacing: 5) {
      Button(L("无背景")) { selection = nil }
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
        Text(L("自定义")).font(.system(size: 13)).fixedSize()
        ColorPicker(L("自定义图标背景色"), selection: color, supportsOpacity: false)
          .labelsHidden().fixedSize().clipShape(RoundedRectangle(cornerRadius: 5).inset(by: 3))
          .help(L("选择自定义背景色"))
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
      Text(L("选择系统图标")).font(.sectionTitle)
      TextField(L("搜索或输入完整的 SF Symbols 名称"), text: $query)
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
        .overlay { if choices.isEmpty { Text(L("未找到图标")).foregroundStyle(Color.quiet) } }
      Text(hovering ?? selected).font(.system(size: 12)).foregroundStyle(Color.quiet).lineLimit(1)
    }.frame(width: 323).padding(16)
  }
}

struct FileFormatPicker: View {
  @Binding var selection: String
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack(spacing: 4) {
      ForEach(FileMenuIcon.formats, id: \.rawValue) { type in
        let selected = selection == type.rawValue
        let name = type == .md ? "Markdown" : type.rawValue.uppercased()
        Button {
          selection = type.rawValue
        } label: {
          VStack(spacing: 4) {
            Image(nsImage: type.image(size: 26, dark: scheme == .dark)).renderingMode(.original)
            Text(type.rawValue.uppercased()).font(.system(size: 10, weight: .semibold))
              .foregroundStyle(Color.textInk)
          }
          .frame(maxWidth: .infinity).frame(height: 58)
          .background(selected ? Color.action.opacity(0.10) : Color.soft.opacity(0.55),
                      in: RoundedRectangle(cornerRadius: 9))
          .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
            selected ? Color.action : Color.strokeLine, lineWidth: selected ? 1.5 : 1))
          .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name + " (." + type.rawValue + ")")
          .accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }
}
