import AppKit

extension NSScreen {
  var did: CGDirectDisplayID {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}
final class Monitors: ObservableObject {
  struct Display: Identifiable {
    let id: CGDirectDisplayID
    var name: String
    var identity: String = ""
    var softwareChoice: Bool?
    var service: IOAVService?
    var maxBright: UInt16 = 0, maxVolume: UInt16 = 0
    var brightness = 100.0, volume = 0.0
    var software = true
    var dim = 100.0
  }
  @Published var list: [Display] = []
  @Published var message = ""
  @Published var probing = false
  private var covers = [CGDirectDisplayID: NSWindow]()
  private let queue = DispatchQueue(label: "local.deskpilot.ddc")
  private var pending = [String: DispatchWorkItem]()
  private var generation = 0
  private var suspended: [Display]?
  private(set) var paused = false
  private var previousVolume: [CGDirectDisplayID: Double] = [:]
  func adjust(_ key: Int, execute: Bool = true, display: UInt32? = nil) -> Bool {
    guard !paused, !probing,
      let d = list.first(where: { $0.id == (display ?? NSScreen.main?.did) }) ?? list.first
    else { return false }
    let sound = key == 0 || key == 1 || key == 7
    guard [0, 1, 2, 3, 7].contains(key), !sound || d.maxVolume > 0 else { return false }
    if !execute { return true }
    let before = sound ? d.volume : d.software ? d.dim : d.brightness
    let minValue = (!sound && d.software) ? 15.0 : 0.0
    var next = min(100, max(minValue, before + ([0, 2].contains(key) ? 6.25 : -6.25)))
    if key == 7 {
      if before > 0 {
        previousVolume[d.id] = before
        next = 0
      } else {
        next = previousVolume[d.id] ?? 30
      }
    }
    set(d.id, next, volume: sound)
    return true
  }
  func reset() {
    generation += 1
    pending.values.forEach { $0.cancel() }
    pending.removeAll()
    covers.values.forEach { $0.orderOut(nil) }
    covers.removeAll()
    list = []
    suspended = nil
    previousVolume.removeAll()
    probing = false
    message = ""
  }
  func setPaused(_ value: Bool) {
    guard value != paused else { return }
    paused = value
    if value {
      let previous = list
      reset()
      suspended = previous.map { item in
        var saved = item
        saved.service = nil
        return saved
      }
    }
  }

  static func connected() -> [Display] {
    NSScreen.screens.map { screen in
      let id = screen.did
      // Identity is only used in memory. A numeric display ID can be reused
      // by a different monitor at the same resolution.
      let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
      let identity = uuid.map { CFUUIDCreateString(nil, $0) as String }
        ?? "\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id)):\(CGDisplaySerialNumber(id))"
      return Display(id: id, name: screen.localizedName, identity: identity)
    }
  }

  // Rebuild only after an actual connection change or an explicit DDC scan.
  // A surviving screen keeps its dimmer and manual mode. Hardware handles
  // must be matched again before they can receive writes.
  func scan(hardware: Bool, screens: [Display]? = nil) {
    guard !paused else { return }
    let current = screens ?? Self.connected()
    let previous = suspended ?? list
    let oldIDs = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0.identity) })
    let newIDs = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0.identity) })
    if !hardware, suspended == nil, oldIDs == newIDs {
      for screen in NSScreen.screens where covers[screen.did]?.frame != screen.frame {
        covers[screen.did]?.setFrame(screen.frame, display: true)
      }
      return
    }
    suspended = nil
    generation += 1
    let token = generation
    pending.values.forEach { $0.cancel() }
    pending.removeAll()
    previousVolume = previousVolume.filter { oldIDs[$0.key] == newIDs[$0.key] && newIDs[$0.key] != nil }
    for id in Array(covers.keys) where oldIDs[id] != newIDs[id] {
      covers.removeValue(forKey: id)?.orderOut(nil)
    }
    var probe = hardware || probing
    list = current.map { screen in
      let same = previous.filter { $0.identity == screen.identity }
      let exact = same.first { $0.id == screen.id }
      let unique = !screen.identity.isEmpty && same.count == 1
        && current.filter { $0.identity == screen.identity }.count == 1
      guard let saved = exact ?? (unique ? same.first : nil) else { return screen }
      var item = screen
      item.dim = saved.dim
      item.softwareChoice = saved.softwareChoice
      if saved.maxBright > 0 || saved.maxVolume > 0 { probe = true }
      return item
    }
    for display in list {
      cover(display, display.softwareChoice == false ? 100 : display.dim)
    }
    message = ""
    probing = false
    guard probe, Arm64DDC.isArm64, !list.isEmpty else { return }
    probing = true
    let ids = list.map(\.id).filter { CGDisplayIsBuiltin($0) == 0 }
    queue.async { [weak self] in
      let matches = Arm64DDC.getServiceMatches(displayIDs: ids)
      for match in matches where !match.dummy && !match.discouraged && match.matchScore >= 2 {
        guard let service = match.service else { continue }
        let b = Arm64DDC.read(service: service, command: 0x10, numOfRetryAttemps: 1)
        let v = Arm64DDC.read(service: service, command: 0x62, numOfRetryAttemps: 1)
        DispatchQueue.main.async { [weak self] in
          guard let self, token == self.generation,
            let i = self.list.firstIndex(where: { $0.id == match.displayID })
          else { return }
          var d = self.list[i]
          d.service = service
          if let b, b.max > 0, b.current <= b.max {
            d.maxBright = b.max
            d.brightness = Double(b.current) * 100 / Double(b.max)
            d.software = d.softwareChoice ?? false
            self.cover(d, d.software ? d.dim : 100)
          }
          if let v, v.max > 0, v.max <= 255, v.current <= v.max {
            d.maxVolume = v.max
            d.volume = Double(v.current) * 100 / Double(v.max)
          }
          self.list[i] = d
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, token == self.generation else { return }
        self.probing = false
        if self.list.allSatisfy({ $0.maxBright == 0 }) {
          self.message = L("未检测到可用的 DDC 亮度控制，可使用软件调光。")
        }
      }
    }
  }
  private func cover(_ d: Display, _ percent: Double) {
    guard percent < 100, let screen = NSScreen.screens.first(where: { $0.did == d.id }) else {
      covers.removeValue(forKey: d.id)?.orderOut(nil)
      return
    }
    let w =
      covers[d.id]
      ?? NSWindow(
        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    if w.frame != screen.frame { w.setFrame(screen.frame, display: true) }
    w.backgroundColor = .black
    w.isOpaque = false
    w.ignoresMouseEvents = true
    w.level = .statusBar
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    w.alphaValue = min(0.85, (100 - percent) / 100)
    w.orderFrontRegardless()
    covers[d.id] = w
  }
  func useSoftware(_ id: UInt32, _ value: Bool) {
    guard !paused, !probing, let i = list.firstIndex(where: { $0.id == id }),
          value || list[i].maxBright > 0 else { return }
    list[i].software = value
    list[i].softwareChoice = value
    pending["\(id)-16"]?.cancel()
    cover(list[i], value ? list[i].dim : 100)
  }
  func set(_ id: UInt32, _ value: Double, volume: Bool = false) {
    guard !paused, let i = list.firstIndex(where: { $0.id == id }), !probing else { return }
    let d = list[i]
    if d.software && !volume {
      list[i].dim = value
      cover(d, value)
      return
    }
    guard let service = d.service else { return }
    let limit = volume ? d.maxVolume : d.maxBright
    guard limit > 0 else { return }
    if volume { list[i].volume = value } else { list[i].brightness = value }
    let cmd: UInt8 = volume ? 0x62 : 0x10
    let key = "\(id)-\(cmd)"
    pending[key]?.cancel()
    let token = generation
    let task = DispatchWorkItem { [weak self] in
      let raw = UInt16((max(0, min(value, 100)) * Double(limit) / 100).rounded())
      if !Arm64DDC.write(service: service, command: cmd, value: raw) {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.generation == token else { return }
          self.message = L("写入失败，请检查显示器 DDC/CI 设置并重新检测。")
        }
      }
    }
    pending[key] = task
    queue.asyncAfter(deadline: .now() + 0.09, execute: task)
  }
}
