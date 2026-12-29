import Foundation
import os

enum AppLanguage: String, CaseIterable {
  case system, chinese = "zh-Hans", english = "en"
  static let preference = "DeskPilotInterfaceLanguage"

  func resolved(preferred: [String] = Locale.preferredLanguages) -> Self {
    guard self == .system else { return self }
    for identifier in preferred {
      switch Locale(identifier: identifier).language.languageCode?.identifier {
      case "zh": return .chinese
      case "en": return .english
      default: continue
      }
    }
    return .english
  }

  // The un-sandboxed Finder launcher reads the host's preference on each menu
  // request. Neither the host nor the extension overrides Apple's language list.
  private static let defaults: UserDefaults = {
    if Bundle.main.bundleIdentifier == "local.xqliang.DeskPilot.Menu.Launcher" {
      return UserDefaults(suiteName: "local.xqliang.DeskPilot") ?? .standard
    }
    return .standard
  }()
  // The signed read-only XPC test runs the packaged launcher inside a
  // separate probe extension. It must never read the user's menus or language.
  static let isMenuProbe: Bool = {
    guard Bundle.main.bundleIdentifier == "local.xqliang.DeskPilot.Menu.Launcher" else { return false }
    let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    return host.pathExtension == "appex" && Bundle(url: host)?.bundleIdentifier == "local.xqliang.DeskProbe"
  }()
  static var selection: Self {
    if isMenuProbe { return .chinese }
    if CommandLine.arguments.contains("--render") {
      return Self(rawValue: ProcessInfo.processInfo.environment["DESKPILOT_PREVIEW_LANGUAGE"] ?? "") ?? .chinese
    }
    return Self(rawValue: defaults.string(forKey: preference) ?? "") ?? .system
  }

  private static let language = OSAllocatedUnfairLock(initialState: selection.resolved())
  static var current: Self { language.withLock { $0 } }
  static func refresh() {
    let updated = selection.resolved()
    language.withLock { $0 = updated }
  }

  // Chinese source strings are also the fallback for unpackaged Swift tests.
  static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:))
  func text(_ key: String, bundle: Bundle? = englishBundle) -> String {
    guard self == .english, let bundle else { return key }
    return bundle.localizedString(forKey: key, value: key, table: nil)
  }
}

extension String {
  // Only for interface labels, never user-provided names, paths or scripts.
  var uiText: String { AppLanguage.current.text(self) }
}

// Look up the template before inserting dynamic data. Reordered arguments,
// literal percent signs and braces inside user-supplied values are safe.
struct InterfaceString: ExpressibleByStringInterpolation {
  let key: String
  let arguments: [String]
  init(stringLiteral value: String) { key = value; arguments = [] }
  init(stringInterpolation value: StringInterpolation) {
    key = value.key
    arguments = value.arguments
  }
  struct StringInterpolation: StringInterpolationProtocol {
    var key = ""
    var arguments: [String] = []
    init(literalCapacity: Int, interpolationCount: Int) {
      key.reserveCapacity(literalCapacity)
      arguments.reserveCapacity(interpolationCount)
    }
    mutating func appendLiteral(_ literal: String) { key += literal }
    mutating func appendInterpolation<T>(_ value: T) {
      key += "{\(arguments.count)}"
      arguments.append(String(describing: value))
    }
  }
  func render(_ template: String) -> String {
    guard !arguments.isEmpty else { return template }
    var result = ""
    var rest = template[...]
    while let start = rest.firstIndex(of: "{"),
          let end = rest[start...].firstIndex(of: "}"),
          let i = Int(rest[rest.index(after: start)..<end]), arguments.indices.contains(i) {
      result += rest[..<start]
      result += arguments[i]
      rest = rest[rest.index(after: end)...]
    }
    return result + rest
  }
}

func L(_ value: InterfaceString, compact: Bool = false) -> String {
  if compact, AppLanguage.current == .english, let bundle = AppLanguage.englishBundle {
    let key = value.key + ".compact"
    return value.render(bundle.localizedString(forKey: key, value: value.key.uiText, table: nil))
  }
  return value.render(value.key.uiText)
}
