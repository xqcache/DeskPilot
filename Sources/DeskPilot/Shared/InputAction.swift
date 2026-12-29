import Foundation

enum SystemAction: String, Codable, CaseIterable {
  case louder = "提高音量"
  case quieter = "降低音量"
  case mute = "切换静音"
  case brighter = "提高亮度"
  case dim = "降低亮度"
  case play = "播放或暂停"
  case next = "下一首"
  case previous = "上一首"
  case clearInput = "清空输入"
  case context = "鼠标右键"
  case desktop = "显示桌面"
  case mission = "调度中心"
  case sleep = "关闭显示器"
  var media: Int? {
    switch self {
    case .louder: return 0
    case .quieter: return 1
    case .brighter: return 2
    case .dim: return 3
    case .mute: return 7
    case .play: return 16
    case .next: return 17
    case .previous: return 18
    default: return nil
    }
  }
}
enum InputAction: Codable, Equatable {
  case none
  case key(Combo)
  case system(SystemAction)
  case rule(Rule)
  var title: String {
    switch self {
    case .none: return L("未设置")
    case .key(let k): return k.label
    case .system(let s): return s.rawValue.uiText
    case .rule(let r): return r.enabled ? r.name : r.name + " · " + L("已禁用")
    }
  }
  var repeatable: Bool {
    switch self {
    case .key: return true
    case .system(let s): return [.louder, .quieter, .brighter, .dim].contains(s)
    default: return false
    }
  }
  var valid: Bool {
    switch self {
    case .key(let c): return c.code < 128 && c.modifiers & ~Combo.mask == 0
    case .rule(let r):
      return (r.enabled || r.kind == .shell || r.kind == .appleScript)
        && !r.name.trimmed.isEmpty && r.combo == nil
    default: return true
    }
  }
}
