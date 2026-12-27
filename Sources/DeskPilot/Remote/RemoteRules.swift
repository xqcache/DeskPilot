import AppKit

enum RemoteKey: String, Codable, CaseIterable, Identifiable {
  case voice = "语音"
  case up = "方向上"
  case down = "方向下"
  case left = "方向左"
  case right = "方向右"
  case ok = "确认"
  case back = "返回"
  case home = "主页"
  case menu = "菜单"
  case louder = "音量＋"
  case quieter = "音量－"
  case tv = "电视"
  case power = "电源"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .voice: return "mic.fill"
    case .up: return "arrow.up"
    case .down: return "arrow.down"
    case .left: return "arrow.left"
    case .right: return "arrow.right"
    case .ok: return "return"
    case .back: return "arrow.uturn.backward"
    case .home: return "house"
    case .menu: return "line.3.horizontal"
    case .louder: return "speaker.plus"
    case .quieter: return "speaker.minus"
    case .tv: return "tv"
    case .power: return "power"
    }
  }
  static let usages: [UInt8: Self] = [
    0x3e: .voice, 0x0c: .voice, 0x52: .up, 0x51: .down, 0x50: .left, 0x4f: .right,
    0x28: .ok, 0xf1: .back, 0x4a: .home, 0x65: .menu, 0x80: .louder, 0x81: .quieter,
    0x35: .tv, 0x66: .power,
  ]
  static func report(_ id: UInt32, _ data: [UInt8]) -> Set<Self>? {
    guard id == 1,
      data.count == 6 || (data.count == 7 && data.first == 1) || data.count == 8
        || (data.count == 9 && data.first == 1)
    else { return nil }
    let bytes = data.suffix(6)
    guard !bytes.contains(where: { (1...3).contains($0) }) else { return nil }
    return Set(bytes.compactMap { usages[$0] })
  }
  var defaults: KeyPlan {
    switch self {
    case .voice: return KeyPlan(hold: .dictate)
    case .up: return KeyPlan(.key(Combo(126, 0)), repeatTap: true)
    case .down: return KeyPlan(.key(Combo(125, 0)), repeatTap: true)
    case .left: return KeyPlan(.key(Combo(123, 0)), repeatTap: true)
    case .right: return KeyPlan(.key(Combo(124, 0)), repeatTap: true)
    case .ok: return KeyPlan(.key(Combo(36, 0)))
    case .back: return KeyPlan(.key(Combo(51, 0)), twice: .system(.clearInput))
    case .home: return KeyPlan(.system(.desktop), hold: .system(.mission))
    case .menu: return KeyPlan(.system(.context))
    case .louder: return KeyPlan(.system(.louder), repeatTap: true)
    case .quieter: return KeyPlan(.system(.quieter), repeatTap: true)
    case .tv: return KeyPlan(.system(.play), hold: .system(.mute))
    case .power: return KeyPlan(hold: .system(.sleep))
    }
  }
}

// Preserve the on-disk names of existing actions. Only the remote supports dictation.
enum RemoteAction: Codable, Equatable {
  case none, dictate
  case key(Combo)
  case system(SystemAction)
  case rule(Rule)

  private var input: InputAction? {
    switch self {
    case .none: return InputAction.none
    case .key(let key): return .key(key)
    case .system(let action): return .system(action)
    case .rule(let rule): return .rule(rule)
    case .dictate: return nil
    }
  }
  var title: String { input?.title ?? L("按住说话") }
  var valid: Bool { input?.valid ?? true }
  var repeatable: Bool { input?.repeatable ?? false }
}
struct KeyPlan: Codable, Equatable {
  var tap: RemoteAction, twice: RemoteAction, hold: RemoteAction
  var repeatTap: Bool
  init(
    _ tap: RemoteAction = .none, twice: RemoteAction = .none, hold: RemoteAction = .none,
    repeatTap: Bool = false
  ) {
    self.tap = tap
    self.twice = twice
    self.hold = hold
    self.repeatTap = repeatTap
  }
  var clearsInput: Bool { [tap, twice, hold].contains(.system(.clearInput)) }
  var disabled: Bool { self == KeyPlan() }
  var valid: Bool {
    tap.valid && twice.valid && hold.valid && tap != .dictate && twice != .dictate
      && (!repeatTap || (tap.repeatable && hold == .none))
      && (hold != .dictate || (tap == .none && twice == .none))
  }
}
struct RemoteBindings: Codable, Equatable {
  var global = [String: KeyPlan]()
  var apps = [String: [String: KeyPlan]]()
  // In shared mode macOS handles ordinary navigation. The Xiaomi back usage
  // still needs a synthetic Backspace, just as voice needs push-to-talk.
  func handlesShared(_ key: RemoteKey, app: String) -> Bool {
    key == .voice || key == .back || global[key.rawValue] != nil || apps[app]?[key.rawValue] != nil
  }
  var restorable: Bool {
    for map in [global] + Array(apps.values) {
      for plan in map.values {
        for case .rule(let rule) in [plan.tap, plan.twice, plan.hold] where rule.problem != nil {
          return false
        }
      }
    }
    return true
  }
  var valid: Bool {
    guard apps.count < 500, apps[""] == nil, apps["*"] == nil else { return false }
    for map in [global] + Array(apps.values) {
      for (raw, plan) in map {
        guard let key = RemoteKey(rawValue: raw), plan.valid, plan.hold != .dictate || key == .voice
        else { return false }
      }
    }
    return true
  }
}

struct RemoteProfile: Identifiable, Codable, Equatable {
  let id: UUID
  var name: String
  var bindings: RemoteBindings
}

struct RemotePreferences: Codable, Equatable {
  var enabled = false, reconnect = true, exclusive = true, typing = true, switchIME = true,
    overlay = true
  // Keep the original preference for microphone-only sessions.
  private var typingOverlay: Bool?
  var showVoiceOverlay: Bool {
    get { typing ? (typingOverlay ?? false) : overlay }
    set { if typing { typingOverlay = newValue } else { overlay = newValue } }
  }
  var lowBattery = 10, doubleMS = 250, holdMS = 450, startMS = 350, intervalMS = 80
  var microphone = "", inputSource = ""
  var shortcut = Combo(63, 0)
  // Keep the original keys for the default profile so old preferences and backups
  // decode without rewriting any existing global or per-application rules.
  var global = [String: KeyPlan]()
  var apps = [String: [String: KeyPlan]]()
  private(set) var profiles: [RemoteProfile]?
  private(set) var selectedProfileID: UUID?
  static let defaultName = "全局默认"
  private var selectedIndex: Int? {
    guard let selectedProfileID else { return nil }
    return profiles?.firstIndex { $0.id == selectedProfileID }
  }
  var profileName: String {
    guard let index = selectedIndex else { return Self.defaultName.uiText }
    return profiles?[index].name ?? Self.defaultName.uiText
  }
  var bindings: RemoteBindings {
    get {
      if let index = selectedIndex, let profiles { return profiles[index].bindings }
      return RemoteBindings(global: global, apps: apps)
    }
    set {
      if let index = selectedIndex {
        profiles?[index].bindings = newValue
      } else {
        global = newValue.global
        apps = newValue.apps
      }
    }
  }
  func mapping(_ key: RemoteKey, app: String) -> KeyPlan {
    let active = bindings
    return active.apps[app]?[key.rawValue] ?? active.global[key.rawValue] ?? key.defaults
  }
  mutating func change(_ key: RemoteKey, app: String, plan: KeyPlan?) {
    if app.isEmpty {
      bindings.global[key.rawValue] = plan
    } else {
      bindings.apps[app, default: [:]][key.rawValue] = plan
    }
  }
  private static func normalized(_ name: String) -> String {
    name.trimmed.folding(
      options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
  }
  func nameProblem(_ name: String, renaming: Bool = false) -> String? {
    let value = name.trimmed
    if value.isEmpty { return L("请输入配置名称。") }
    if value.count > 40 { return L("配置名称最多 40 个字符。") }
    if value.rangeOfCharacter(from: .controlCharacters) != nil { return L("配置名称不能包含换行或控制字符。") }
    let key = Self.normalized(value)
    if key == Self.normalized(Self.defaultName)
      || profiles?.contains(where: {
        (!renaming || $0.id != selectedProfileID) && Self.normalized($0.name) == key
      }) == true
    {
      return L("已存在同名配置，请换一个名称。")
    }
    return nil
  }
  mutating func selectProfile(_ id: UUID?) {
    guard id == nil || profiles?.contains(where: { $0.id == id }) == true else { return }
    selectedProfileID = id
  }
  @discardableResult mutating func addProfile(_ name: String, copying: Bool = false) -> Bool {
    guard nameProblem(name) == nil else { return false }
    let profile = RemoteProfile(
      id: UUID(), name: name.trimmed, bindings: copying ? bindings : RemoteBindings())
    if profiles == nil { profiles = [] }
    profiles?.append(profile)
    selectedProfileID = profile.id
    return true
  }
  @discardableResult mutating func renameProfile(_ name: String) -> Bool {
    guard let index = selectedIndex, nameProblem(name, renaming: true) == nil else { return false }
    profiles?[index].name = name.trimmed
    return true
  }
  mutating func deleteProfile() {
    guard let index = selectedIndex else { return }
    profiles?.remove(at: index)
    selectedProfileID = nil
    if profiles?.isEmpty == true { profiles = nil }
  }
  private var allBindings: [RemoteBindings] {
    [RemoteBindings(global: global, apps: apps)] + (profiles ?? []).map(\.bindings)
  }
  var restorable: Bool { valid && allBindings.allSatisfy(\.restorable) }
  var valid: Bool {
    guard [0, 5, 10, 15, 20].contains(lowBattery), (150...600).contains(doubleMS),
      (250...1500).contains(holdMS),
      (200...1200).contains(startMS), (40...400).contains(intervalMS),
      RemoteAction.key(shortcut).valid, selectedProfileID == nil || selectedIndex != nil
    else { return false }
    var ids = Set<UUID>()
    var names = Set([Self.normalized(Self.defaultName)])
    for item in profiles ?? [] {
      guard ids.insert(item.id).inserted, names.insert(Self.normalized(item.name)).inserted,
        item.name == item.name.trimmed, !item.name.isEmpty, item.name.count <= 40,
        item.name.rangeOfCharacter(from: .controlCharacters) == nil
      else { return false }
    }
    return allBindings.allSatisfy(\.valid)
  }
}

// Times are monotonic milliseconds. A single timer runs only while a deadline is pending.
struct RemoteGestures {
  private struct Press {
    let plan: KeyPlan
    var due: Double?, emitted: Bool
  }
  private var held = [RemoteKey: Press]()
  private var pending = [RemoteKey: (until: Double, plan: KeyPlan)]()
  // A delayed Backspace or double tap must not land in a newly activated app.
  mutating func cancelTextGestures() {
    pending = pending.filter { !$0.value.plan.clearsInput }
    for (key, press) in held where press.plan.clearsInput {
      held[key]?.due = nil
      held[key]?.emitted = true
    }
  }
  var next: Double? { (held.values.compactMap(\.due) + pending.values.map(\.until)).min() }
  var speaking: Bool { held[.voice]?.plan.hold == .dictate }
  mutating func advance(_ now: Double, _ prefs: RemotePreferences) -> [RemoteAction] {
    var out = [RemoteAction]()
    for (key, wait) in pending where now >= wait.until {
      out.append(wait.plan.tap)
      pending[key] = nil
    }
    for (key, var press) in held {
      guard let due = press.due, now >= due else { continue }
      if press.plan.repeatTap {
        out.append(press.plan.tap)
        press.due = now + Double(prefs.intervalMS)
      } else {
        out.append(press.plan.hold)
        press.due = nil
      }
      press.emitted = true
      held[key] = press
    }
    return out.filter { $0 != .none }
  }
  mutating func update(
    _ keys: Set<RemoteKey>, at now: Double, app: String, prefs p: RemotePreferences
  ) -> [RemoteAction] {
    var out = advance(now, p)
    for (key, press) in held where !keys.contains(key) {
      held[key] = nil
      if press.emitted { continue }
      if press.plan.twice == .none {
        out.append(press.plan.tap)
      } else {
        pending[key] = (now + Double(p.doubleMS), press.plan)
      }
    }
    for key in keys where held[key] == nil {
      let plan = p.mapping(key, app: app)
      var press = Press(plan: plan, due: nil, emitted: false)
      if let first = pending.removeValue(forKey: key), first.plan == plan {
        out.append(plan.twice)
        press.emitted = true
      } else if plan.hold == .dictate {
        out.append(.dictate)
        press.emitted = true
      } else if plan.hold != .none {
        press.due = now + Double(p.holdMS)
      } else {
        if plan.twice == .none {
          out.append(plan.tap)
          press.emitted = true
        }
        if plan.repeatTap { press.due = now + Double(p.startMS) }
      }
      held[key] = press
    }
    return out.filter { $0 != .none }
  }
}
