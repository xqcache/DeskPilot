import AppKit
import UniformTypeIdentifiers

enum ExtensionGroup: String, CaseIterable {
  case all = "全部类型"
  case images = "图片"
  case documents = "文档"
  case audio = "音频"
  case video = "视频"
  case archives = "压缩包"
  case code = "代码"
  case custom = "自定义"

  var symbol: String {
    switch self {
    case .all: return "line.3.horizontal.decrease"
    case .images: return "photo"
    case .documents: return "doc.text"
    case .audio: return "music.note"
    case .video: return "film"
    case .archives: return "archivebox"
    case .code: return "chevron.left.forwardslash.chevron.right"
    case .custom: return "star"
    }
  }
  var suffixes: [String] {
    switch self {
    case .all, .custom: return []
    case .images: return ["jpg", "png", "heic", "svg", "webp", "gif", "tiff", "bmp"]
    case .documents:
      return [
        "txt", "md", "pdf", "docx", "doc", "pages", "xlsx", "xls", "csv", "numbers", "pptx", "ppt",
        "key", "rtf", "epub", "log", "srt",
      ]
    case .audio: return ["mp3", "wav", "flac", "m4a"]
    case .video: return ["mp4", "mov", "mkv", "avi", "ts"]
    case .archives: return ["zip", "7z", "rar", "gz", "tar"]
    case .code:
      return [
        "py", "json", "html", "xml", "yaml", "toml", "ini", "conf", "sql", "css", "js", "jsx",
        "tsx", "vue", "c", "h", "cpp", "hpp", "swift", "m", "mm", "java", "go", "rs", "sh", "zsh",
        "lua", "rb", "php",
      ]
    }
  }
  func includes(_ row: FileAssociation) -> Bool {
    if self == .all { return true }
    if self == .custom { return row.custom }
    if !row.custom { return suffixes.contains(row.suffixes[0]) }
    let type = row.type
    switch self {
    case .images: return type.conforms(to: .image)
    case .audio: return type.conforms(to: .audio)
    case .video: return type.conforms(to: .movie) || type.conforms(to: .video)
    case .archives: return type.conforms(to: .archive)
    case .code: return type.conforms(to: .sourceCode) || type.conforms(to: .script)
    case .documents: return type.conforms(to: .text) && !ExtensionGroup.code.includes(row)
    default: return false
    }
  }
}

struct FileAssociation: Identifiable {
  let type: UTType
  let suffixes: [String]
  let application: URL?
  let custom: Bool
  var id: String { type.identifier }
  var title: String { suffixes.map { "." + $0 }.joined(separator: "  ") }
  var detail: String { type.isDynamic ? L("自定义文件类型") : type.localizedDescription ?? type.identifier }
  var appName: String { application.map(Self.name) ?? L("未设置") }

  static func name(_ app: URL) -> String {
    FileManager.default.displayName(atPath: app.path)
  }
  func matches(_ query: String) -> Bool {
    let text = query.trimmed
    return text.isEmpty
      || [title, detail, appName].contains { $0.localizedCaseInsensitiveContains(text) }
  }

  static let common = ExtensionGroup.allCases.flatMap(\.suffixes)

  static func type(for suffix: String) -> UTType? {
    guard !suffix.isEmpty, suffix.utf8.count < 255,
      suffix.first?.isLetter == true || suffix.first?.isNumber == true,
      suffix.allSatisfy({ $0.isLetter || $0.isNumber || "+_-".contains($0) }),
      let type = UTType(filenameExtension: suffix), !type.conforms(to: .directory),
      !type.conforms(to: .application)
    else { return nil }
    return type
  }

  static func additions(_ text: String, existing: [FileAssociation]) throws -> [String] {
    var seen = Set(existing.map(\.id))
    var result = [String]()
    for part in text.lowercased().replacingOccurrences(of: "．", with: ".").split(whereSeparator: {
      $0.isWhitespace || ",，、;；".contains($0)
    }) {
      let suffix = String(part.dropFirst(part.hasPrefix(".") ? 1 : 0))
      guard let kind = type(for: suffix) else {
        throw Issue(L("“\(part)”不是有效的文件后缀。请只填写最后一个点后的部分。"))
      }
      if seen.insert(kind.identifier).inserted { result.append(suffix) }
    }
    // An empty result is a successful no-op, including for “添加并设置”.
    // Filtering by the type identifier also skips aliases such as jpg and jpeg.
    return result
  }

  static func list(custom: [String], current: (UTType) -> URL?) -> [FileAssociation] {
    var seen = Set<String>()
    func rows(_ values: [String], custom: Bool) -> [FileAssociation] {
      values.compactMap { raw in
        let suffix = raw.lowercased()
        guard let kind = type(for: suffix), seen.insert(kind.identifier).inserted else {
          return nil
        }
        let aliases = (kind.tags[.filenameExtension] ?? []).map { $0.lowercased() }
          .filter { $0 != suffix && type(for: $0) == kind }
        return Self(
          type: kind, suffixes: [suffix] + Array(Set(aliases)).sorted(),
          application: current(kind), custom: custom)
      }
    }
    let standard = rows(common, custom: false)
    return (standard + rows(custom, custom: true)).sorted {
      $0.suffixes[0].localizedStandardCompare($1.suffixes[0]) == .orderedAscending
    }
  }
}

// Read the actual system association after a change, including after a consent dialog.
struct DefaultAppClient {
  var current: (UTType) -> URL?
  var candidates: (UTType) -> [URL]
  var set: (URL, UTType) async throws -> Void

  static let system = Self(
    current: { NSWorkspace.shared.urlForApplication(toOpen: $0) },
    candidates: { NSWorkspace.shared.urlsForApplications(toOpen: $0) },
    set: { try await NSWorkspace.shared.setDefaultApplication(at: $0, toOpen: $1) })

  static func same(_ a: URL?, _ b: URL?) -> Bool {
    a?.standardizedFileURL.path == b?.standardizedFileURL.path
  }
  func options(for row: FileAssociation) -> [URL] {
    var seen = Set<String>()
    return ([row.application].compactMap { $0 } + candidates(row.type)).filter {
      seen.insert($0.standardizedFileURL.path).inserted
    }
  }
  // Serial requests keep macOS consent dialogs in order. Recheck each type
  // independently so one failure cannot hide a successful change to another.
  struct Result {
    var completed = 0
    var failures = [String]()
    var cancelled = false
  }

  func apply(_ application: URL, to rows: [FileAssociation]) async -> Result {
    var result = Result()
    var submitted = Set<String>()
    for row in rows where submitted.insert(row.id).inserted {
      do {
        try Task.checkCancellation()
        try await apply(application, to: row)
        result.completed += 1
      } catch {
        let reason = error as NSError
        if error is CancellationError
          || (reason.domain == NSCocoaErrorDomain && reason.code == NSUserCancelledError)
          || (reason.domain == NSOSStatusErrorDomain && reason.code == -128)
        {
          result.cancelled = true
          break
        }
        result.failures.append(row.title + "　" + error.localizedDescription)
      }
    }
    return result
  }

  private func apply(_ application: URL, to row: FileAssociation) async throws {
    let before = current(row.type)
    if Self.same(before, application) { return }
    guard Self.same(before, row.application) else { throw Issue(L("系统默认应用已变化，请关闭窗口并重新选择。")) }
    try await set(application, row.type)
    for _ in 0..<5 {
      if Self.same(current(row.type), application) { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw Issue(L("系统尚未确认更改。请检查系统提示或刷新列表后重试。"))
  }
}
