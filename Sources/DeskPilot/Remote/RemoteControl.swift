import AppKit
import UserNotifications

final class RemoteControl: ObservableObject {
  @Published var status = "未连接"
  @Published var keyStatus = "未连接"
  @Published var error = ""
  @Published var saved = [RemoteDevice]()
  @Published var nearby = [RemoteDevice]()
  @Published var active: RemoteDevice?
  @Published var battery: Int?
  @Published var charging = false
  @Published var scanning = false
  @Published var keysReady = false
  @Published var speaking = false
  @Published var received = false
  @Published var decoded = false
  @Published var held = Set<RemoteKey>()
  @Published var last: RemoteKey?
  @Published var devices = [LoopDevice]()
  @Published var sources = [VoiceSource]()
  @Published var tab = 0
  @Published var fixedApp = ""
  private var mappingApp: String {
    fixedApp.isEmpty ? NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" : fixedApp
  }
  var canTestKeys: Bool { keysReady && hid.canTest }
  @Published var testKeys = false {
    didSet {
      guard testKeys != oldValue else { return }
      hid.testing = testKeys
      last = nil
      reset()
    }
  }
  @Published var micTest = false { didSet { if micTest != oldValue { reset() } } }
  private let link = RemoteLink(), hid = RemoteHID()
  let voice = VoiceSession()
  let usage: RemoteUsage
  private var started: Date?
  private var delivered: Int64 = 0
  private var options = RemotePreferences(), gestures = RemoteGestures()
  private var timer: DispatchWorkItem?, watchdog: DispatchWorkItem?
  private var observers = [NSObjectProtocol]()
  private var warned = false, requested = false
  private var lastAudio = 0.0
  var recording: () -> Bool = { false }
  var runRule: ((Rule) -> Void)?
  private let registry = "remoteDevices"
  private var now: Double { ProcessInfo.processInfo.systemUptime * 1000 }
  init(preview: Bool = false) {
    usage = RemoteUsage(preview ? nil : .standard)
    voice.onSourceTimeout = { [weak self] in
      self?.error = L("未能切换到目标输入法，请确认输入法已启用后再试。")
      self?.finish(abort: true)
    }
    link.status = { [weak self] in self?.status = $0 }
    link.results = { [weak self] in self?.nearby = $0 }
    link.scanning = { [weak self] in self?.scanning = $0 }
    link.modelRead = { [weak self] in self?.updateModel($0) }
    hid.modelRead = { [weak self] number in
      guard let self, self.link.modelNumber == nil else { return }
      self.updateModel(number)
    }
    link.connected = { [weak self] in self?.connected($0) }
    link.lost = { [weak self] in self?.disconnected() }
    link.batteryValue = { [weak self] percent, charge in
      if let percent { self?.battery = percent }
      if let charge { self?.charging = charge }
      self?.checkBattery()
    }
    link.command = { [weak self] in self?.control($0) }
    link.bytes = { [weak self] in self?.audio($0) }
    hid.clearsInput = { [weak self] key in
      guard let self, !self.recording() else { return false }
      return self.options.mapping(key, app: self.mappingApp).clearsInput
    }
    hid.report = { [weak self] in self?.buttons($0) }
    hid.changed = { [weak self] text, ready in
      self?.keyStatus = text
      self?.keysReady = ready
      if !ready || self?.hid.canTest == false { self?.testKeys = false }
      if !ready { self?.reset() }
    }
  }
  func configure(_ p: RemotePreferences) {
    if p.selectedProfileID != options.selectedProfileID
      || (!fixedApp.isEmpty && fixedApp != "*" && p.bindings.apps[fixedApp] == nil)
    {
      fixedApp = ""
    }
    guard p != options else { return }
    let old = options
    options = p
    if !p.recordUsage { started = nil }
    usage.setRecording(p.enabled && p.valid && p.recordUsage)
    guard p.enabled else {
      stop()
      return
    }
    guard p.valid else {
      stop()
      error = L("遥控器配置无效，请检查映射和脚本文件。")
      return
    }
    error = ""
    if old.exclusive != p.exclusive || old.selectedProfileID != p.selectedProfileID
      || old.bindings != p.bindings
    {
      reset()
    }
    if old.lowBattery != p.lowBattery { checkBattery() }
    if !old.enabled || observers.isEmpty {
      saved =
        (try? JSONDecoder().decode(
          [RemoteDevice].self, from: UserDefaults.standard.data(forKey: registry) ?? Data())) ?? []
      let nc = NSWorkspace.shared.notificationCenter
      observers.append(
        nc.addObserver(
          forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
          self?.gestures.cancelTargetedGestures()
        })
      for event in [
        NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
        NSWorkspace.screensDidSleepNotification,
      ] {
        observers.append(
          nc.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
            self?.link.stop(shutdown: true)
            self?.reset()
          })
      }
      for event in [
        NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        NSWorkspace.screensDidWakeNotification,
      ] {
        observers.append(
          nc.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
            self?.resume()
          })
      }
      refresh()
      resume()
    } else {
      link.updateAuto(p.reconnect)
      if old.exclusive != p.exclusive && active != nil { attachKeys() }
      if !old.reconnect && p.reconnect && active == nil { resume() }
    }
  }
  func resume() {
    guard options.enabled, active == nil else { return }
    link.start(preferred: saved.first?.id, reconnect: options.reconnect)
  }
  func refresh() {
    devices = LoopDevice.list()
    sources = VoiceSource.list()
    if active != nil && (!keysReady || !CGPreflightListenEventAccess() || !AXIsProcessTrusted()) {
      attachKeys()
    }
  }
  func stop() {
    usage.setRecording(false)
    for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    observers.removeAll()
    link.stop(shutdown: true)
    disconnected()
    testKeys = false
    micTest = false
    error = ""
  }
  func search() { if options.enabled { link.scan() } }
  func cancelSearch() { link.stopScan() }
  func connect(_ d: RemoteDevice) {
    guard options.enabled else { return }
    error = ""
    link.connect(d.id)
  }
  func disconnect() { link.disconnect() }
  func forget(_ d: RemoteDevice) {
    if active?.id == d.id || (active == nil && saved.first == d) { disconnect() }
    saved.removeAll { $0.id == d.id }
    saveDevices()
  }
  private func saveDevices() {
    UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: registry)
  }
  private func updateModel(_ number: String) {
    guard var device = active, device.modelNumber != number else { return }
    device.modelNumber = number
    active = device
    if let i = saved.firstIndex(where: { $0.id == device.id }) {
      saved[i] = device
      saveDevices()
    }
  }
  var illustratedDevice: RemoteDevice? { active ?? saved.first }
  private func connected(_ device: RemoteDevice) {
    var d = device
    if d.modelNumber == nil { d.modelNumber = saved.first(where: { $0.id == d.id })?.modelNumber }
    active = d
    saved.removeAll { $0.id == d.id }
    saved.insert(d, at: 0)
    saveDevices()
    attachKeys()
    checkBattery()
  }
  func attachKeys() {
    reset()
    keysReady = false
    keyStatus = "等待按键设备"
    if active != nil { hid.open(exclusive: options.exclusive) }
  }
  private func disconnected() {
    testKeys = false
    reset()
    hid.close()
    active = nil
    battery = nil
    charging = false
    keysReady = false
    keyStatus = "未连接"
    received = false
    decoded = false
    last = nil
    warned = false
  }
  private func checkBattery() {
    guard let active, let battery, options.lowBattery > 0 else { return }
    if battery > options.lowBattery || charging {
      warned = false
      return
    }
    guard !warned else { return }
    warned = true
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert]) { allowed, _ in
      if allowed {
        let content = UNMutableNotificationContent()
        content.title = active.display
        content.body = L("电量剩余 \(battery)%，请及时充电或更换电池。")
        center.add(
          UNNotificationRequest(
            identifier: "DeskPilot.Remote.LowBattery", content: content, trigger: nil))
      }
    }
  }
  private func reset() {
    timer?.cancel()
    held = []
    gestures = RemoteGestures()
    finish(abort: true)
  }
  private func buttons(_ raw: Set<RemoteKey>) {
    guard keysReady, options.enabled, active != nil, !recording(), AXIsProcessTrusted()
    else {
      reset()
      return
    }
    guard raw != held else { return }
    let pressed = raw.subtracting(held)
    if let key = pressed.first { last = key }
    if !testKeys && !micTest { usage.press(pressed) }
    held = raw
    guard !testKeys else { return }
    let app = mappingApp
    let bindings = options.bindings
    let keys = raw.filter { hid.seized || bindings.handlesShared($0, app: app) }
    let wasSpeaking = gestures.speaking
    let actions = gestures.update(keys, at: now, app: app, prefs: options)
    // Once the matching press arrives, either release or AUDIO_STOP ends the session.
    if requested && wasSpeaking && !gestures.speaking { finish(abort: false) }
    run(actions)
  }
  private func run(_ actions: [RemoteGestures.Delivery]) {
    timer?.cancel()
    guard !testKeys, keysReady, !recording(), AXIsProcessTrusted() else {
      reset()
      return
    }
    for delivery in actions {
      guard let action = delivery.resolve() else { continue }
      switch action {
      case .none: break
      case .rule(let r): if r.enabled { runRule?(r) }
      case .system(let s): InputEvents.perform(s)
      case .key(let k): InputEvents.tap(k)
      case .dictate: begin()
      }
    }
    if let due = gestures.next {
      let task = DispatchWorkItem { [weak self] in
        guard let self else { return }
        let list = self.gestures.advance(self.now, self.options)
        self.run(list)
      }
      timer = task
      DispatchQueue.main.asyncAfter(deadline: .now() + max(0, due - now) / 1000, execute: task)
    }
  }
  private func begin() {
    guard !requested, gestures.speaking, link.decoder.frameBytes > 0 else { return }
    requestVoice(fromPeripheral: false)
  }
  private func requestVoice(fromPeripheral: Bool) {
    // Do not let the previous drain timer release a new push-to-talk gesture.
    voice.cancel()
    error = ""
    received = false
    decoded = false
    devices = LoopDevice.list()
    guard LoopDevice.selected(options.microphone, in: devices) != nil else {
      error = L("未找到虚拟麦克风，请在高级设置中管理驱动。")
      return
    }
    guard fromPeripheral || link.write(Data([12, 0])) else {
      error = L("无法打开遥控器麦克风。")
      return
    }
    requested = true
    lastAudio = now
    armTimeout()
  }
  private func armTimeout() {
    watchdog?.cancel()
    let task = DispatchWorkItem { [weak self] in
      guard let self, self.requested else { return }
      if self.now - self.lastAudio > 1650 {
        self.error = L("遥控器语音超时，请松开后重试。")
        self.finish(abort: true)
      } else {
        self.armTimeout()
      }
    }
    watchdog = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: task)
  }
  private func control(_ data: [UInt8]) {
    guard !testKeys else {
      if data.first == 4, data.count >= 4 { link.write(Data([13, data[3]])) }
      return
    }
    switch data.first {
    case 8: if gestures.speaking { begin() }
    case 4:
      guard data.count >= 4 else { return }
      // Firmware 2671 sends AUDIO_START before the matching HID press.
      // Accept it once and avoid requesting a second stream on the HID edge.
      if !requested {
        let app = mappingApp
        guard options.enabled, active != nil, keysReady, !testKeys, !recording(),
          options.mapping(.voice, app: app).hold == .dictate
        else {
          link.write(Data([13, data[3]]))
          return
        }
        requestVoice(fromPeripheral: true)
        guard requested else {
          link.write(Data([13, data[3]]))
          return
        }
      }
      guard !speaking else { return }
      guard link.decoder.begin(data) else {
        error = L("不支持当前语音编码。")
        finish(abort: true)
        return
      }
      do {
        try voice.begin(options, monitor: micTest)
        delivered = 0
        started = micTest || !usage.recording ? nil : Date()
        speaking = true
      } catch {
        self.error = error.localizedDescription
        finish(abort: true)
      }
    case 10: link.decoder.synchronize(data)
    case 0: if requested { finish(abort: false, notify: false) }
    default: break
    }
  }
  private func audio(_ data: Data) {
    guard speaking, requested else { return }
    lastAudio = now
    if !received { received = true }
    let samples = link.decoder.receive(data)
    guard !samples.isEmpty else { return }
    if !decoded { decoded = true }
    if voice.play(samples) {
      delivered += Int64(samples.count)
    } else {
      error = L("音频输出中断，请检查虚拟麦克风。")
      finish(abort: true)
    }
  }
  private func finish(abort: Bool, notify: Bool = true) {
    if notify && requested { link.write(Data([13, link.decoder.session ?? 0])) }
    if let started { usage.voice(samples: delivered, started: started) }
    started = nil
    delivered = 0
    requested = false
    watchdog?.cancel()
    link.decoder.finish()
    speaking = false
    if abort { voice.cancel() } else { voice.end() }
  }
}
