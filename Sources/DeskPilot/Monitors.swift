import AppKit

extension NSScreen {
  var did: CGDirectDisplayID {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}
final class Monitors: ObservableObject {
  struct Display: Identifiable {
    let id: CGDirectDisplayID
    let name: String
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
  private var previousVolume: [CGDirectDisplayID: Double] = [:]
  func adjust(_ key: Int, execute: Bool = true, display: UInt32? = nil) -> Bool {
    guard !probing,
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
    probing = false
    message = ""
  }
  func scan(hardware: Bool) {
    reset()
    let token = generation
    list = NSScreen.screens.map { Display(id: $0.did, name: $0.localizedName) }
    guard hardware, Arm64DDC.isArm64 else { return }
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
            d.software = false
            self.cover(d, 100)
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
    guard let i = list.firstIndex(where: { $0.id == id }) else { return }
    list[i].software = value
    pending["\(id)-16"]?.cancel()
    cover(list[i], value ? list[i].dim : 100)
  }
  func set(_ id: UInt32, _ value: Double, volume: Bool = false) {
    guard let i = list.firstIndex(where: { $0.id == id }), !probing else { return }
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
    let task = DispatchWorkItem { [weak self] in
      let raw = UInt16((max(0, min(value, 100)) * Double(limit) / 100).rounded())
      if !Arm64DDC.write(service: service, command: cmd, value: raw) {
        DispatchQueue.main.async { [weak self] in self?.message = L("写入失败，请检查显示器 DDC/CI 设置并重新检测。") }
      }
    }
    pending[key] = task
    queue.asyncAfter(deadline: .now() + 0.09, execute: task)
  }
}
