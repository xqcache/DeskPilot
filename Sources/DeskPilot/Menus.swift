import AppKit

enum FinderAction: String, Codable { case copyPath }

struct MenuEntry: Identifiable, Codable, Equatable {
  var id = UUID()
  var parent: UUID?
  var name: String
  var enabled = true
  var scenes = Set(SceneKind.allCases)
  var group = false
  var ext: String?
  var base = L("新建文档")
  var directories = false
  var follow = true
  var rule = Rule()
  var customIcon: MenuIcon?
  var action: FinderAction?
  var fileGroup: Bool?

  // Discovery and execution decode the menu separately, including before
  // an upgraded user has saved their menu for the first time.
  static let copyPath = Self(
    id: UUID(uuidString: "5B557994-0D31-49AF-91CA-C4A2F4CC4329")!,
    name: "复制路径", scenes: Set(SceneKind.allCases), action: .copyPath)

  static let formats = FileMenuIcon.formats.map(\.rawValue)
  var fileIcon: FileMenuIcon? { customIcon == nil ? defaultFileIcon : nil }
  var defaultFileIcon: FileMenuIcon? {
    if group { return nil }
    if action == .copyPath { return .copyPath }
    return FileMenuIcon.formats.first { $0.rawValue == ext }
  }
  static func title(_ type: String, localized: Bool = false) -> String {
    (localized ? L("创建 ") : "创建 ") + (type == "md" ? "Markdown" : type.uppercased())
  }
  var displayName: String {
    if let ext, name == Self.title(ext) { return Self.title(ext, localized: true) }
    if (action == .copyPath && name == Self.copyPath.name)
      || (group && fileGroup == true && name == "创建文件")
      || (rule.isTerminal && name == "在终端中打开")
      || (rule.appID == "com.microsoft.VSCode" && name == "在 VS Code 中打开") {
      return name.uiText
    }
    return name
  }
  var canFollowApp: Bool { !group && ext == nil && action == nil && rule.kind == .app }
  var hasBuiltInIcon: Bool { (group && fileGroup == true) || defaultFileIcon != nil }
  var usesSystemIcon: Bool {
    switch customIcon {
    case .symbol: return true
    case .picture: return false
    case nil: return !canFollowApp && !hasBuiltInIcon
    }
  }
  var icon: String {
    if case .symbol(let name, _) = customIcon { return name }
    if group { return fileGroup == true ? MenuIcon.createFolder : "folder" }
    if ext != nil { return "doc.badge.plus" }
    if action == .copyPath { return "doc.on.clipboard" }
    if canFollowApp {
      if rule.isTerminal { return "terminal" }
      if rule.appID == "com.microsoft.VSCode" { return "chevron.left.forwardslash.chevron.right" }
    }
    return rule.kind.icon
  }
  var iconPNG: Data? {
    switch customIcon {
    case .picture(let data): return data.count <= MenuIcon.maxBytes ? data : nil
    case nil:
      guard canFollowApp, !rule.appID.isEmpty, let url = rule.appURL else { return nil }
      let key = url as NSURL
      if let png = Self.appIcons.object(forKey: key) { return png as Data }
      let image = NSWorkspace.shared.icon(forFile: url.path)
      var rect = CGRect(x: 0, y: 0, width: MenuIcon.side, height: MenuIcon.side)
      guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
        let png = MenuIcon.thumbnail(cg)
      else { return nil }
      Self.appIcons.setObject(png as NSData, forKey: key)
      return png
    default: return nil
    }
  }
  private static let appIcons: NSCache<NSURL, NSData> = {
    let cache = NSCache<NSURL, NSData>()
    cache.countLimit = 32
    return cache
  }()
  var detail: String {
    if action == .copyPath { return L("将当前目录或所选项目的完整路径复制到剪贴板") }
    if let ext { return L("创建文件 · .") + ext }
    return rule.kind.title + " · " + (directories ? L("所在目录") : L("所选项目"))
  }
  static let defaults: [Self] = {
    let g = Self(name: "创建文件", group: true, fileGroup: true)
    return [
      Self(name: "在终端中打开", directories: true, rule: Rule(appID: "com.apple.Terminal")),
      Self(name: "在 VS Code 中打开", rule: Rule(appID: "com.microsoft.VSCode")), g,
    ] + formats.prefix(3).map { Self(parent: g.id, name: title($0), ext: $0) } + [copyPath]
  }()
  func validate(_ list: [Self], checkAvailability: Bool = true) throws {
    switch customIcon {
    case .symbol(let name, _) where name.isEmpty || name.count > 128: throw Issue(L("系统图标名称无效。"))
    case .picture(let data) where MenuIcon.pictureImage(data, size: 16) == nil:
      throw Issue(L("图标图片无效，请重新选择。"))
    default: break
    }
    guard rule.kind != .builtin else { throw Issue(L("访达菜单不支持内部动作。")) }
    guard !name.trimmed.isEmpty, !scenes.isEmpty else { throw Issue(L("请填写名称并选择显示位置。")) }
    if let parent, group || !list.contains(where: { $0.id == parent && $0.group }) {
      throw Issue(L("所属分组无效。"))
    }
    if action == .copyPath {
      guard !group, ext == nil, !directories else { throw Issue(L("复制路径不支持分组、创建文件或路径转换。")) }
      return
    }
    if group {
      if list.contains(where: { $0.group && $0.name.trimmed == name.trimmed && $0.id != id }) {
        throw Issue(L("分组名称重复。"))
      }
    } else if let ext {
      guard Self.formats.contains(ext), !base.trimmed.isEmpty,
        base.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\0")) == nil
      else { throw Issue(L("请检查文件类型和文件名。")) }
    } else if let issue = checkAvailability ? rule.problem : rule.definitionProblem {
      throw Issue(issue)
    }
  }
  private static func pathText(_ paths: [String]) -> String {
    paths.map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: "\n")
  }

  static func copyPaths(_ targets: [URL], to pasteboard: NSPasteboard) throws {
    guard !targets.isEmpty, targets.allSatisfy(\.isFileURL) else { throw Issue(L("没有可复制的路径。")) }
    let text = pathText(targets.map(\.path))
    pasteboard.clearContents()
    guard pasteboard.setString(text, forType: .string) else { throw Issue(L("无法写入剪贴板。")) }
  }

  static func targets(_ paths: [String], dirs: Bool) throws -> [URL] {
    var seen = Set<String>()
    guard !paths.isEmpty else { throw Issue(L("没有选择路径。")) }
    return try paths.compactMap { path in
      var dir: ObjCBool = false
      guard path.hasPrefix("/"), !path.contains("\0"),
        FileManager.default.fileExists(atPath: path, isDirectory: &dir)
      else { throw Issue(L("路径不可用。")) }
      let raw = URL(fileURLWithPath: path, isDirectory: dir.boolValue)
      let t = dirs && !dir.boolValue ? raw.deletingLastPathComponent() : raw
      return seen.insert(t.path).inserted ? t : nil
    }
  }
  func describe(_ scene: SceneKind) -> String {
    let root = action == .copyPath ? "/Users/demo/Documents/DeskPilot" : "~/Documents/DeskPilot"
    let file = root + (action == .copyPath ? L("/使用 说明.md") : L("/说明.md"))
    let paths: [String]
    switch scene {
    case .background: paths = [root]
    case .folder: paths = [root + L("/子目录")]
    case .file: paths = [(directories || ext != nil) ? root : file]
    case .multiple:
      paths =
        (directories || ext != nil)
        ? [root, root + L("/子目录")] : [file, root + L("/封面.png"), root + L("/子目录")]
    }
    if action == .copyPath { return Self.pathText(paths) }
    if let ext { return paths.map { $0 + "/" + base.trimmed + "." + ext }.joined(separator: "\n") }
    return paths.enumerated().map { index, path in
      let prefix =
        rule.kind == .shell
        ? "$\(index+1)" : rule.kind == .appleScript ? "item \(index+1) of argv" : L("项目 \(index+1)")
      return prefix + "    " + path
    }.joined(separator: "\n")
  }
  struct Creation {
    var files = [URL]()
    var failed = [URL]()
    var errors = [String]()
    var message: String? {
      guard !failed.isEmpty else { return nil }
      var rows = [L("已创建 \(files.count) 个文件，\(failed.count) 个目录创建失败。")]
      rows += errors.prefix(5)
      if errors.count > 5 { rows.append(L("另有 \(errors.count - 5) 个目录创建失败。")) }
      return rows.joined(separator: "\n")
    }
  }

  // Keep the original selection for scene validation, including multiple-only
  // actions. A retry can narrow these targets but cannot add a new directory.
  func createFiles(in directories: [URL], retry: [String]? = nil) throws -> Creation {
    let selected = Set(retry ?? directories.map(\.path))
    guard !selected.isEmpty, selected.isSubset(of: directories.map(\.path)) else {
      throw Issue(L("路径不可用。"))
    }
    var result = Creation()
    for dir in directories where selected.contains(dir.path) {
      do { result.files.append(try create(in: dir)) }
      catch {
        result.failed.append(dir)
        result.errors.append("\(dir.path) · \(error.localizedDescription)")
      }
    }
    return result
  }

  func create(in dir: URL) throws -> URL {
    guard let ext, Self.formats.contains(ext), !base.trimmed.isEmpty,
      base.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\0")) == nil
    else { throw Issue(L("文件名或格式无效。")) }

    let data = ext == "docx" ? blankWord : Data()
    for n in 1...10000 {
      let url = dir.appendingPathComponent(base.trimmed + (n == 1 ? "" : " \(n)") + "." + ext)
      do {
        try data.write(to: url, options: .withoutOverwriting)
        return url
      } catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
    }
    throw Issue(L("同名文件过多。"))
  }
}
struct MenuTree: Codable, Equatable {
  var enabled = true
  var entries = MenuEntry.defaults
  private var version = 3

  init() {}

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try values.decode(Bool.self, forKey: .enabled)
    entries = try values.decode([MenuEntry].self, forKey: .entries)
    let savedVersion = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
    guard (1...version).contains(savedVersion) else { throw CocoaError(.fileReadCorruptFile) }
    // A saved v2 menu may intentionally have removed or renamed this item.
    if savedVersion < 2, !entries.contains(where: {
      $0.id == MenuEntry.copyPath.id || $0.action == .copyPath || $0.name == MenuEntry.copyPath.name
    }) {
      entries.append(.copyPath)
    }
    if savedVersion < 3 {
      // Only update the built-in action if it still has its previous default title.
      for i in entries.indices {
        if entries[i].id == MenuEntry.copyPath.id, entries[i].action == .copyPath,
           entries[i].name == "复制文件路径" {
          entries[i].name = MenuEntry.copyPath.name
          if entries[i].rule.name == "复制文件路径" { entries[i].rule.name = entries[i].name }
        }
        if entries[i].group, entries[i].name == "创建文件" { entries[i].fileGroup = true }
      }
    }
    version = max(version, savedVersion)
  }

  func children(_ parent: UUID?, _ scene: SceneKind? = nil) -> [MenuEntry] {
    entries.filter { e in
      guard e.parent == parent else { return false }
      guard let scene else { return true }
      return enabled && e.enabled && e.scenes.contains(scene)
        && (!e.group || !children(e.id, scene).isEmpty)
    }
  }
  func visible(_ scene: SceneKind) -> [MenuEntry] {
    children(nil, scene).flatMap { e in e.group ? children(e.id, scene) : [e] }
  }
  mutating func remove(_ id: UUID) {
    let kids = children(id).map { item in
      var x = item
      x.parent = nil
      return x
    }
    entries = entries.flatMap { e in e.id == id ? kids : e.parent == id ? [] : [e] }
  }
  mutating func move(_ item: MenuEntry, _ offset: Int) {
    let peers = children(item.parent)
    guard let i = peers.firstIndex(of: item), peers.indices.contains(i + offset),
      let a = entries.firstIndex(of: item), let b = entries.firstIndex(of: peers[i + offset])
    else { return }
    entries.swapAt(a, b)
  }
  static let url = URL.applicationSupportDirectory.appending(path: "DeskPilot/menu.json")
  static func load(_ url: URL = url) throws -> Self {
    guard let data = try PrivateFiles.read(url) else { return Self() }
    let tree = try JSONDecoder().decode(Self.self, from: data)
    guard Set(tree.entries.map(\.id)).count == tree.entries.count,
      !tree.entries.contains(where: { $0.group && $0.parent != nil })
    else { throw Issue(L("菜单数据损坏。")) }
    return tree
  }
  func save(_ url: URL = Self.url) throws {
    try PrivateFiles.write(JSONEncoder().encode(self), to: url)
  }
}

// An observation from the signed menu service, never a source of authorization.
// No file names, selected paths, script contents or menu titles are recorded.
struct FinderReceipt: Codable {
  let bundle: String
  let build: String
  var lastMenu: Date?
  var failed: Bool
  private static let location = URL.cachesDirectory.appending(
    path: "local.xqliang.DeskPilot/finder-receipt.json")
  static func load() -> Self? {
    guard let data = try? Data(contentsOf: location),
      let item = try? JSONDecoder().decode(Self.self, from: data),
      item.bundle == Bundle.main.bundleURL.standardizedFileURL.path,
      item.build == Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    else { return nil }
    return item
  }
  static var containingApp: URL? {
    let xpc = Bundle.main.bundleURL
    let ext = xpc.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let host = ext.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let app = host.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    guard ext.lastPathComponent == "DeskFinder.appex",
      Bundle(url: host)?.bundleIdentifier == "local.xqliang.DeskPilot.FinderHost",
      Bundle(url: app)?.bundleIdentifier == "local.xqliang.DeskPilot",
      ext.standardizedFileURL == app.appendingPathComponent(
        "Contents/Library/LoginItems/DeskPilotFinder.app/Contents/PlugIns/DeskFinder.appex").standardizedFileURL
    else { return nil }
    return app
  }
  static func report(menu: Bool, failed: Bool) {
    guard let app = containingApp,
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    else { return }
    let previous = (try? Data(contentsOf: location)).flatMap {
      try? JSONDecoder().decode(Self.self, from: $0)
    }
    let last =
      previous?.bundle == app.standardizedFileURL.path && previous?.build == version
      ? previous?.lastMenu : nil
    let value = Self(
      bundle: app.standardizedFileURL.path, build: version, lastMenu: menu ? Date() : last,
      failed: failed)
    do {
      try FileManager.default.createDirectory(
        at: location.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(value).write(to: location, options: .atomic)
    } catch {}  // Missing diagnostic data must never prevent the menu from opening.
  }
}

// Minimal OOXML package with one empty paragraph.
private let blankWord = Data(
  base64Encoded:
    "UEsDBBQAAAAIAMVhkV10JJxTuwAAAD4BAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbJWQuQ7CMAyGX6XKiqgRAwNquwArMPACVuq2EbkUuxxvT8o1sDHa//FZrk73SFzcnPVcq0EkrgFYD+SQyxDJZ6ULyaHkMfUQUZ+xJ1guFivQwQt5mcvUoZpqSx2OVordLa/ZBF+rRJZVsXkZJ1atMEZrNErW4eLbH8r8TShz8unhwUSeZYOCpjpcKCXTUnHEJHt0uQ6uIbXQBj26jCgn41+80HVG0zc/tcUUNDEb3ztbfhWHxn/ugOfbmgdQSwMEFAAAAAgAxWGRXWF7L0OJAAAA8gAAAAsAAABfcmVscy8ucmVsc43POw4CIRAG4KsQDrCzWlgYoLLZ1ngBAsMjLo8MGPX2UlisxsJy5p98f0accdU9ltxCrI090pqb5KH3egRoJmDSbSoV80hcoaT7GMlD1eaqPcJ+ng9AW4MrsTXZYiWnxe44uzwr/mMX56LBUzG3hLn/qPi6GLImj13yeyEL9r2eBstBCfh4Ub0AUEsDBBQAAAAIAMVhkV05qW7iYAAAAHcAAAARAAAAd29yZC9kb2N1bWVudC54bWxFjTEOgCAMAL9ifIA1Dg4E+QsCooltCcWgv1cH43S53HC6Ks/uwEClOXEnUXVq11KSAhC3BrTScQr0tIUz2vJojlA5+5TZBZGNIu4w9P0IaDdqja5qZn+9TGA0fAr/ytxQSwECFAMUAAAACADFYZFddCScU7sAAAA+AQAAEwAAAAAAAAAAAAAAgAEAAAAAW0NvbnRlbnRfVHlwZXNdLnhtbFBLAQIUAxQAAAAIAMVhkV1hey9DiQAAAPIAAAALAAAAAAAAAAAAAACAAewAAABfcmVscy8ucmVsc1BLAQIUAxQAAAAIAMVhkV05qW7iYAAAAHcAAAARAAAAAAAAAAAAAACAAZ4BAAB3b3JkL2RvY3VtZW50LnhtbFBLBQYAAAAAAwADALkAAAAtAgAAAAA="
)!

// The launcher is a separate process. Keep the pause state in a kernel lock,
// not in menu.json. A crash or forced quit releases the descriptor immediately.
final class FinderPause {
  private let descriptor: Int32
  private static let name = "finder-pause.lock"
  init(directory: URL = PrivateFiles.directory) throws {
    try PrivateFiles.prepare(directory)
    let fd = open(directory.appending(path: Self.name).path,
                  O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw PrivateFiles.failure() }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      let error = PrivateFiles.failure()
      close(fd)
      throw error
    }
    descriptor = fd
  }
  deinit { close(descriptor) }

  static func active(in directory: URL = PrivateFiles.directory) -> Bool {
    let fd = open(directory.appending(path: name).path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return errno != ENOENT }
    defer { close(fd) }
    return flock(fd, LOCK_SH | LOCK_NB) != 0
  }
}
