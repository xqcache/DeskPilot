import AppKit

struct MenuEntry: Identifiable, Codable, Equatable {
  var id = UUID()
  var parent: UUID?
  var name: String
  var enabled = true
  var scenes = Set(SceneKind.allCases)
  var group = false
  var ext: String?
  var base = "新建文档"
  var directories = false
  var follow = true
  var rule = Rule()
  var customIcon: MenuIcon?
  static let formats = ["txt", "md", "docx", "json", "html", "swift", "py", "sh"]
  static func title(_ type: String) -> String {
    "创建 " + (type == "md" ? "Markdown" : type.uppercased())
  }
  var canFollowApp: Bool { !group && ext == nil && rule.kind == .app }
  var usesSystemIcon: Bool {
    switch customIcon {
    case .symbol: return true
    case .picture: return false
    case nil: return !canFollowApp
    }
  }
  var icon: String {
    if case .symbol(let name, _) = customIcon { return name }
    if group { return "folder" }
    if ext != nil { return "doc.badge.plus" }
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
    if let ext { return "创建文件 · ." + ext }
    return rule.kind.title + " · " + (directories ? "所在目录" : "所选项目")
  }
  static let defaults: [Self] = {
    let g = Self(name: "创建文件", group: true)
    return [
      Self(name: "在终端中打开", directories: true, rule: Rule(appID: "com.apple.Terminal")),
      Self(name: "在 VS Code 中打开", rule: Rule(appID: "com.microsoft.VSCode")), g,
    ] + formats.prefix(3).map { Self(parent: g.id, name: title($0), ext: $0) }
  }()
  func validate(_ list: [Self]) throws {
    switch customIcon {
    case .symbol(let name, _) where name.isEmpty || name.count > 128: throw Issue("系统图标名称无效。")
    case .picture(let data) where MenuIcon.pictureImage(data, size: 16) == nil:
      throw Issue("图标图片无效，请重新选择。")
    default: break
    }
    guard rule.kind != .builtin else { throw Issue("访达菜单不支持内部动作。") }
    guard !name.trimmed.isEmpty, !scenes.isEmpty else { throw Issue("请填写名称并选择显示位置。") }
    if let parent, group || !list.contains(where: { $0.id == parent && $0.group }) {
      throw Issue("所属分组无效。")
    }
    if group {
      if list.contains(where: { $0.group && $0.name.trimmed == name.trimmed && $0.id != id }) {
        throw Issue("分组名称重复。")
      }
    } else if let ext {
      guard Self.formats.contains(ext), !base.trimmed.isEmpty,
        base.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\0")) == nil
      else { throw Issue("请检查文件类型和文件名。") }
    } else if let issue = rule.problem {
      throw Issue(issue)
    }
  }
  static func targets(_ paths: [String], dirs: Bool) throws -> [URL] {
    var seen = Set<String>()
    guard !paths.isEmpty else { throw Issue("没有选择路径。") }
    return try paths.compactMap { path in
      var dir: ObjCBool = false
      guard path.hasPrefix("/"), !path.contains("\0"),
        FileManager.default.fileExists(atPath: path, isDirectory: &dir)
      else { throw Issue("路径不可用。") }
      let raw = URL(fileURLWithPath: path, isDirectory: dir.boolValue)
      let t = dirs && !dir.boolValue ? raw.deletingLastPathComponent() : raw
      return seen.insert(t.path).inserted ? t : nil
    }
  }
  func describe(_ scene: SceneKind) -> String {
    let root = "~/Documents/DeskPilot"
    let file = root + "/说明.md"
    let paths: [String]
    switch scene {
    case .background: paths = [root]
    case .folder: paths = [root + "/子目录"]
    case .file: paths = [(directories || ext != nil) ? root : file]
    case .multiple:
      paths =
        (directories || ext != nil)
        ? [root, root + "/子目录"] : [file, root + "/封面.png", root + "/子目录"]
    }
    if let ext { return paths.map { $0 + "/" + base.trimmed + "." + ext }.joined(separator: "\n") }
    return paths.enumerated().map { index, path in
      let prefix =
        rule.kind == .shell
        ? "$\(index+1)" : rule.kind == .appleScript ? "item \(index+1) of argv" : "项目 \(index+1)"
      return prefix + "    " + path
    }.joined(separator: "\n")
  }
  func create(in dir: URL) throws -> URL {
    guard let ext, Self.formats.contains(ext), !base.trimmed.isEmpty,
      base.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\0")) == nil
    else { throw Issue("文件名或格式无效。") }

    let data = ext == "docx" ? blankWord : Data()
    for n in 1...10000 {
      let url = dir.appendingPathComponent(base.trimmed + (n == 1 ? "" : " \(n)") + "." + ext)
      do {
        try data.write(to: url, options: .withoutOverwriting)
        return url
      } catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
    }
    throw Issue("同名文件过多。")
  }
}
struct Issue: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
struct MenuTree: Codable, Equatable {
  var enabled = true
  var entries = MenuEntry.defaults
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
  static func load() throws -> Self {
    guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
    let tree = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    guard Set(tree.entries.map(\.id)).count == tree.entries.count,
      !tree.entries.contains(where: { $0.group && $0.parent != nil })
    else { throw Issue("菜单数据损坏。") }
    return tree
  }
  func save() throws {
    try FileManager.default.createDirectory(
      at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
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
    let app = ext.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    guard ext.lastPathComponent == "DeskFinder.appex", app.pathExtension == "app",
      Bundle(url: app)?.bundleIdentifier == "local.xqliang.DeskPilot"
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
