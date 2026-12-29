import SwiftUI

struct MouseScope: Hashable {
  var model = "", app = ""
  var id: String { model + "|" + app }
  var global: Bool { model.isEmpty && app.isEmpty }
  var chain: [String] {
    var ids = ["|"]
    if !model.isEmpty { ids.append(model + "|") }
    if !app.isEmpty { ids.append("|" + app) }
    if !model.isEmpty && !app.isEmpty { ids.append(id) }
    return ids
  }
}

enum MouseAction: Codable, Equatable {
  case native, disabled, back, forward
  case run(InputAction)
  var title: String {
    switch self {
    case .native: return L("系统默认")
    case .disabled: return L("已禁用")
    case .back: return L("智能后退")
    case .forward: return L("智能前进")
    case .run(let action): return action.title
    }
  }
  var valid: Bool {
    guard case .run(let action) = self else { return true }
    if case .rule(let r) = action { return action.valid && r.definitionProblem == nil }
    return action.valid
  }
  var repeatable: Bool {
    if case .run(let action) = self { return action.repeatable }
    return self == .back || self == .forward
  }
  func shortcut(_ bundle: String) -> Combo? {
    if case .run(.key(let key)) = self { return key }
    guard self == .back || self == .forward else { return nil }
    if [
      "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.visualstudio.code.oss",
      "com.todesktop.230313mzl4w4u92",
    ].contains(bundle) {
      return Combo(27, self == .back ? Combo.ctrl : Combo.ctrl | Combo.shift)
    }
    return Combo(self == .back ? 33 : 30, Combo.cmd)
  }
}
struct MousePlan {
  var single: MouseAction = .native, double: MouseAction = .run(.none),
    hold: MouseAction = .run(.none)
  var repeating = false
  var pureNative: Bool { single == .native && double == .run(.none) && hold == .run(.none) }
}
enum MouseKey {
  // CG button numbers are zero-based. Keep vendor buttons outside the CG range.
  static let thumb = 1000, mode = 1001, up = 1010, down = 1011, left = 1012, right = 1013
  static var names: [Int: String] { [
    0: L("左键"), 1: L("右键"), 2: L("中键"), 3: L("后退键"), 4: L("前进键"), thumb: L("手势键"), mode: L("模式切换键"), up: L("滚轮向上"),
    down: L("滚轮向下"), left: L("横向滚轮向左"), right: L("横向滚轮向右"),
  ] }
  static func name(_ key: Int) -> String { names[key] ?? L("按键 \(key)") }
  static func slot(_ button: Int, _ press: Int = 0, _ mods: UInt32 = 0) -> String {
    "\(button):\(press):\(mods)"
  }
  static var directions: [String] { [L("向上"), L("右上"), L("向右"), L("右下"), L("向下"), L("左下"), L("向左"), L("左上")] }
  static let arrows = [
    "arrow.up", "arrow.up.right", "arrow.right", "arrow.down.right", "arrow.down",
    "arrow.down.left", "arrow.left", "arrow.up.left",
  ]
  static func direction(_ delta: CGPoint, threshold: Double) -> Int? {
    guard hypot(delta.x, delta.y) >= threshold else { return nil }
    return (Int((atan2(delta.x, -delta.y) * 4 / .pi).rounded()) + 8) % 8
  }
}
enum MouseBoost: String, Codable, CaseIterable {
  case none = "无"
  case ctrl = "⌃ Control"
  case option = "⌥ Option"
  case shift = "⇧ Shift"
  case cmd = "⌘ Command"
  case both = "⌃⌥ Control + Option"
  var trigger: Trigger? { Trigger(rawValue: rawValue) }
}
struct MouseProfile: Codable, Equatable {
  var smooth: Bool?, vertical: Bool?, horizontal: Bool?, reverse: Bool?
  var speed: Double?, rate: Double?, dead: Double?, duration: Double?
  var accelerate: MouseBoost?, swap: MouseBoost?, bypass: MouseBoost?
  var trigger: Trigger?, zoomMode: ZoomMode?, power: Double?, invertZoom: Bool?, continuous: Bool?,
    inertia: Bool?
  var mapping: Bool?, gestures: Bool?, gestureButton: Int?, threshold: Double?, hud: Bool?,
    freeze: Bool?
  var actions = [String: MouseAction](), repeats = [String: Bool]()
  mutating func clearZoom() {
    trigger = nil
    zoomMode = nil
    power = nil
    invertZoom = nil
    continuous = nil
    inertia = nil
  }
  mutating func clearScroll() {
    smooth = nil
    vertical = nil
    horizontal = nil
    reverse = nil
    speed = nil
    rate = nil
    dead = nil
    duration = nil
    accelerate = nil
    swap = nil
    bypass = nil
  }
  mutating func overlay(_ v: Self) {
    smooth = v.smooth ?? smooth
    vertical = v.vertical ?? vertical
    horizontal = v.horizontal ?? horizontal
    reverse = v.reverse ?? reverse
    speed = v.speed ?? speed
    rate = v.rate ?? rate
    dead = v.dead ?? dead
    duration = v.duration ?? duration
    accelerate = v.accelerate ?? accelerate
    swap = v.swap ?? swap
    bypass = v.bypass ?? bypass
    trigger = v.trigger ?? trigger
    zoomMode = v.zoomMode ?? zoomMode
    power = v.power ?? power
    invertZoom = v.invertZoom ?? invertZoom
    continuous = v.continuous ?? continuous
    inertia = v.inertia ?? inertia
    mapping = v.mapping ?? mapping
    gestures = v.gestures ?? gestures
    gestureButton = v.gestureButton ?? gestureButton
    threshold = v.threshold ?? threshold
    hud = v.hud ?? hud
    freeze = v.freeze ?? freeze
    actions.merge(v.actions) { _, new in new }
    repeats.merge(v.repeats) { _, new in new }
  }
  static var defaults: Self {
    var p = Self(
      smooth: true, vertical: true, horizontal: false, reverse: false, speed: 52, rate: 1, dead: 0,
      duration: 190, accelerate: .option, swap: .shift, bypass: MouseBoost.none, trigger: .ctrl,
      zoomMode: .pinch, power: 1, invertZoom: false, continuous: false, inertia: false,
      mapping: true, gestures: false, gestureButton: MouseKey.thumb, threshold: 30, hud: true,
      freeze: true)
    p.actions = [
      "3:0:0": .back, "4:0:0": .forward, "g0": .run(.system(.mission)), "g2": .forward,
      "g4": .run(.system(.desktop)), "g6": .back,
    ]
    return p
  }
  func plan(_ key: Int, mods: UInt32 = 0) -> MousePlan {

    func get(_ i: Int) -> MouseAction {
      actions[MouseKey.slot(key, i, mods)] ?? actions[MouseKey.slot(key, i)]
        ?? (i == 0 ? .native : .run(.none))
    }
    let hold = get(2)
    return MousePlan(
      single: get(0), double: get(1), hold: hold,
      repeating: hold == .run(.none) && get(0).repeatable
        && (repeats[MouseKey.slot(key, 0, mods)] ?? repeats[MouseKey.slot(key)] ?? false))
  }
  var valid: Bool {
    (8...180).contains(speed ?? 52) && (0.5...5).contains(rate ?? 1) && (0...10).contains(dead ?? 0)
      && (40...650).contains(duration ?? 190) && (0.25...3).contains(power ?? 1)
      && (8...160).contains(threshold ?? 30) && actions.count < 2048
      && actions.values.allSatisfy(\.valid)
  }
}
struct MouseConfig: Codable, Equatable {
  var profiles = [String: MouseProfile]()
  var record = false, protect = true
  var doubleMS = 250, holdMS = 450, delayMS = 350, intervalMS = 80
  var emergency = Combo(53, Combo.ctrl | Combo.opt | Combo.cmd)
  var remembered = [String: String]()
  var learned = [String: Set<Int>]()
  var vendor = Set<String>()
  var valid: Bool {
    profiles.count < 4096 && profiles.values.allSatisfy(\.valid) && emergency.valid
      && (100...600).contains(doubleMS) && (250...1200).contains(holdMS)
      && (200...1200).contains(delayMS) && (40...500).contains(intervalMS)
  }
  func resolved(_ s: MouseScope) -> MouseProfile {
    var p = MouseProfile.defaults
    for id in s.chain { if let part = profiles[id] { p.overlay(part) } }
    return p
  }
  func apps(_ model: String) -> [String] {
    let ids = profiles.keys.compactMap { id -> String? in
      let pair = id.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
      guard pair.count == 2, pair[0].isEmpty || pair[0] == model, !pair[1].isEmpty else {
        return nil
      }
      return String(pair[1])
    }
    return Set(ids).sorted()
  }
}

// Only the options consumed by the event tap cross the app boundary.
struct MouseRuntime {
  var mouse = false, zoom = false, media = false
  var config = MouseConfig()
}

struct ScrollSettings {
  let smooth, vertical, horizontal, reverse, invertZoom, continuous, inertia: Bool
  let speed, rate, dead, duration, power: Double
  let trigger: Trigger
  let zoomMode: ZoomMode
  let accelerate, swap, bypass: Trigger?
  init(_ profile: MouseProfile) {
    smooth = profile.smooth ?? true
    vertical = profile.vertical ?? true
    horizontal = profile.horizontal ?? false
    reverse = profile.reverse ?? false
    speed = profile.speed ?? 52
    rate = profile.rate ?? 1
    dead = profile.dead ?? 0
    duration = profile.duration ?? 190
    trigger = profile.trigger ?? .ctrl
    zoomMode = profile.zoomMode ?? .pinch
    power = profile.power ?? 1
    invertZoom = profile.invertZoom ?? false
    continuous = profile.continuous ?? false
    inertia = profile.inertia ?? false
    accelerate = profile.accelerate?.trigger
    swap = profile.swap?.trigger
    bypass = profile.bypass?.trigger
  }
}
