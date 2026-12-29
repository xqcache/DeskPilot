import Foundation

/// Owns the persistent values. Runtime-only flags (including Pause All) never
/// enter these values. Tests can use a separate defaults suite and directory.
final class SettingsStorage {
  let defaults: UserDefaults
  let directory: URL
  var menu: URL { directory.appending(path: "menu.json") }
  var rules: URL { directory.appending(path: "rules.json") }
  private let key = "preferences"
  private(set) var preferencesBlocked = false
  private(set) var menuBlocked = false
  var blocked: Bool { preferencesBlocked || menuBlocked }

  init(defaults: UserDefaults = .standard, directory: URL = PrivateFiles.directory) {
    self.defaults = defaults
    self.directory = directory
  }

  func loadPreferences() -> Preferences {
    var value = Preferences()
    if let saved = defaults.object(forKey: key) {
      guard let bytes = saved as? Data,
            let decoded = try? JSONDecoder().decode(Preferences.self, from: bytes),
            decoded.restorable else {
        preferencesBlocked = true
        // In particular don't activate default shortcuts over a damaged file.
        value.keys = false
        value.display = false
        return value
      }
      value = decoded
    } else {
      value.side = true
    }
    value.migrateMouse()
    return value
  }

  func loadMenu() -> MenuTree {
    do {
      try PrivateFiles.prepare(directory)
      try PrivateFiles.secure(menu, create: false)
      let value = try MenuTree.load(menu)
      if !FileManager.default.fileExists(atPath: menu.path) { try value.save(menu) }
      return value
    } catch {
      menuBlocked = true
      var empty = MenuTree()
      empty.enabled = false
      empty.entries = []
      return empty
    }
  }

  func save(_ prefs: Preferences) throws {
    guard !preferencesBlocked else { throw CocoaError(.fileReadCorruptFile) }
    defaults.set(try JSONEncoder().encode(prefs), forKey: key)
  }

  func save(_ tree: MenuTree) throws {
    guard !menuBlocked else { throw CocoaError(.fileReadCorruptFile) }
    try tree.save(menu)
  }

  // Snapshot the actual bytes before replacing either file. Never roll back
  // from an in-memory fallback tree. Recovery copies also survive interruption.
  func restore(_ archive: Archive, keepOriginals: Bool,
               write: (Data, URL) throws -> Void = PrivateFiles.write) throws {
    try archive.validateConfirmed()
    let encoder = JSONEncoder()
    let newPrefs = try encoder.encode(archive.prefs)
    let files = [(menu, try encoder.encode(archive.tree)),
                 (rules, try Configuration(rules: archive.rules).encoded())]
    try PrivateFiles.prepare(directory)
    let originals = try files.map { try PrivateFiles.read($0.0) }
    let recoveryRoot = directory.appending(path: "Recovery", directoryHint: .isDirectory)
    try PrivateFiles.prepare(recoveryRoot)
    let recovery = recoveryRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try PrivateFiles.prepare(recovery)
    for (i, file) in files.enumerated() {
      if let bytes = originals[i] {
        try PrivateFiles.write(bytes, to: recovery.appending(path: file.0.lastPathComponent))
      }
    }
    if let previous = defaults.object(forKey: key) {
      if let bytes = previous as? Data {
        try PrivateFiles.write(bytes, to: recovery.appending(path: "preferences.json"))
      } else {
        let bytes = try PropertyListSerialization.data(fromPropertyList: previous, format: .binary, options: 0)
        try PrivateFiles.write(bytes, to: recovery.appending(path: "preferences.plist"))
      }
    }
    var replaced = 0
    do {
      for (url, bytes) in files {
        try write(bytes, url)
        replaced += 1
      }
    } catch {
      do {
        for i in (0..<replaced).reversed() {
          if let bytes = originals[i] {
            try PrivateFiles.write(bytes, to: files[i].0)
          } else {
            try FileManager.default.removeItem(at: files[i].0)
          }
        }
      } catch {
        menuBlocked = true
        throw Issue(L("恢复失败，原始配置保存在 \(recovery.path)"))
      }
      throw error
    }
    defaults.set(newPrefs, forKey: key)
    if let order = archive.dashboard { defaults.set(QuickLayout(order).storage, forKey: "dashboard.modules") }
    if let extra = archive.extensions { defaults.set(extra, forKey: "finderExtraExtensions") }
    if let language = archive.language { defaults.set(language, forKey: AppLanguage.preference) }
    if !keepOriginals && !blocked { try? FileManager.default.removeItem(at: recovery) }
    preferencesBlocked = false
    menuBlocked = false
  }
}
