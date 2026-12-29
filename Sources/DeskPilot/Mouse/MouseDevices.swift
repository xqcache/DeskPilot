import AppKit
import IOKit.hid

struct MouseDevice: Identifiable, Equatable {
  var id: String, name: String, transport: String, buttons: Set<Int>
  var battery: Int? = nil
  // The model ID groups mappings, but a battery belongs to one physical mouse.
  var bluetoothID: String?
  var addressID: String?
  var isBluetooth: Bool {
    transport.localizedCaseInsensitiveContains("bluetooth") || transport.uppercased() == "BLE"
  }
  var batteryIDs: [String] {
    isBluetooth ? [bluetoothID, addressID].compactMap { $0 } : []
  }
  func batteryLevel(in reports: [BatteryReport]) -> Int? {
    guard isBluetooth else { return nil }
    for id in batteryIDs {
      if let value = reports.first(where: { $0.id == id })?.level, (0...100).contains(value) {
        return value
      }
    }
    return battery.flatMap { (0...100).contains($0) ? $0 : nil }
  }
  var master: Bool { name.lowercased().contains("mx master 3s") || id == "1133:45108" }
  var logitech: Bool { id.hasPrefix("1133:") }
  var controls: [Int] {
    var ids = buttons
    if master {
      ids.formUnion([2, 3, 4, MouseKey.thumb, MouseKey.mode, MouseKey.left, MouseKey.right])
    }
    return ids.sorted()
  }
  // Some Logitech descriptors reserve up to 16 buttons regardless of the attached mouse.
  mutating func trimReservedButtons() {
    if master || (logitech && name.lowercased().contains("receiver")) {
      buttons = buttons.filter { $0 <= 4 || $0 >= MouseKey.thumb }
    }
  }
  func availableControls(_ learned: Set<Int>?) -> [Int] {
    Set(controls).union(learned ?? []).sorted()
  }
  // A composite keyboard may also conform to the mouse usage via its media interface.
  static func isPointerInterface(page: Int?, usage: Int?) -> Bool {
    page == 1 && usage == 2
  }
  static func inspect(_ d: IOHIDDevice) -> Self? {
    func prop(_ key: String) -> Any? { IOHIDDeviceGetProperty(d, key as CFString) }
    let vendor = prop(kIOHIDVendorIDKey) as? Int ?? 0
    let product = prop(kIOHIDProductIDKey) as? Int ?? 0
    let name = prop(kIOHIDProductKey) as? String ?? L("通用鼠标")
    let page = prop(kIOHIDPrimaryUsagePageKey) as? Int
    let usage = prop(kIOHIDPrimaryUsageKey) as? Int
    let boltControl = vendor == 1133 && product == 0xc548 && page == 0xff00
    // Digitizers / Touch Pad can expose an additional pointer collection.
    guard
      boltControl
        || (isPointerInterface(page: page, usage: usage)
          && !IOHIDDeviceConformsTo(d, 0x0d, 0x05)
          && prop(kIOHIDBuiltInKey) as? Bool != true)
    else { return nil }
    let elements = IOHIDDeviceCopyMatchingElements(d, nil, 0) as? [IOHIDElement] ?? []
    var keys = Set<Int>()
    for el in elements {
      let page = IOHIDElementGetUsagePage(el)
      let code = IOHIDElementGetUsage(el)
      if page == 9 && (1...32).contains(code) { keys.insert(Int(code) - 1) }
      if page == 1 && code == 56 { keys.formUnion([MouseKey.up, MouseKey.down]) }
      if page == 12 && code == 0x238 { keys.formUnion([MouseKey.left, MouseKey.right]) }
    }
    let transport = prop(kIOHIDTransportKey) as? String ?? "HID"
    let id =
      vendor == 0 && product == 0
      ? "generic:" + name.replacingOccurrences(of: "|", with: "") : "\(vendor):\(product)"
    var device = Self(
      id: id, name: name, transport: transport, buttons: keys,
      battery: prop("BatteryPercent") as? Int)
    if device.isBluetooth {
      if let uid = prop("PhysicalDeviceUniqueID") as? String {
        device.bluetoothID = UUID(uuidString: uid)?.uuidString
      }
      if let address = prop("DeviceAddress") as? String, !address.isEmpty {
        device.addressID = BatteryReport.addressID(address)
      }
    }
    device.trimReservedButtons()
    return device
  }
}

final class MouseDevices: ObservableObject {
  @Published var connected = [MouseDevice]()
  @Published var testing = false {
    didSet {
      if testing != oldValue {
        onTest?()
        last = nil
        observed = []
      }
    }
  }
  @Published var last: Int?
  @Published var observed = Set<Int>()
  @Published var status = ""
  @Published var hardware = [String: LogiSettings]()
  var onTest: (() -> Void)?, lost: (() -> Void)?
  var vendorPress: ((String, Int, Bool) -> Void)?
  var latestModel = ""
  var latestApp = "" { didSet { if latestApp != oldValue && !enabled.isEmpty { syncLinks() } } }
  private var lastPoint: CGPoint?
  private var workspaces = [CGRect]()
  private var refreshScreens: UInt64 = 0
  private var pendingHover = false
  func track(_ event: CGEvent) {
    let point = event.location
    // Keep the last workspace point while the pointer travels into the menu bar.
    if event.timestamp >= refreshScreens {
      let screens = NSScreen.screens
      let top = screens.first?.frame.maxY ?? 0
      workspaces = screens.map { screen in
        var rect = screen.visibleFrame
        rect.origin.y = top - rect.maxY
        return rect
      }
      refreshScreens = event.timestamp &+ 1_000_000_000
    }
    guard workspaces.contains(where: { $0.contains(point) }) else { return }
    lastPoint = point
    guard !enabled.isEmpty, !pendingHover else { return }
    pendingHover = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
      guard let self else { return }
      self.pendingHover = false
      self.resolvePointer()
    }
  }
  func resolvePointer() {
    guard let point = lastPoint else { return }
    let target = MouseTarget.at(point)
    if !target.app.isEmpty, target.app != latestApp {
      latestApp = target.app
    }
  }
  private var manager: IOHIDManager?
  private var devices = [UInt64: MouseDevice]()
  private var links = [UInt64: LogiLink]()
  private var lastInput: [Int: (String, Double)] = [:]
  private var enabled = Set<String>()
  private var config = MouseConfig()
  private static func registry(_ device: IOHIDDevice) -> UInt64 {
    var id: UInt64 = 0
    IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id)
    return id
  }
  // When available, use the original HID sender, never the most recently moved mouse.
  private typealias HIDEvent = @convention(c) (CGEvent) -> OpaquePointer?
  private typealias Sender = @convention(c) (OpaquePointer) -> UInt64
  private static let hid = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventGetHIDEvent").map
  { unsafeBitCast($0, to: HIDEvent.self) }
  private static let sender = dlsym(
    UnsafeMutableRawPointer(bitPattern: -2), "IOHIDEventGetSenderID"
  ).map { unsafeBitCast($0, to: Sender.self) }
  private func modelID(_ device: MouseDevice) -> String {
    guard device.id == "1133:50504" else { return device.id }
    let paired = devices.values.filter { $0.transport == "Logi Bolt" }
    return paired.count == 1 ? paired[0].id : ""
  }
  func model(_ event: CGEvent, key: Int) -> String {
    if let raw = Self.hid?(event), let id = Self.sender?(raw), id != 0 {
      if let model = devices[id] { return modelID(model) }
    }
    if let recent = lastInput[key], abs(recent.1 - Double(event.timestamp) / 1e9) < 0.015 {
      return recent.0
    }
    return ""
  }
  private func value(_ v: IOHIDValue) {
    let el = IOHIDValueGetElement(v)
    let p = IOHIDElementGetUsagePage(el)
    let u = IOHIDElementGetUsage(el)
    guard p == 9 || (p == 1 && u == 56) || (p == 12 && u == 0x238),
      let dev = devices[Self.registry(IOHIDElementGetDevice(el))]
    else { return }
    let time = Double(IOHIDValueGetTimeStamp(v))
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    lastInput[p == 9 ? Int(u) - 1 : -1] = (
      modelID(dev), time * Double(base.numer) / Double(base.denom) / 1e9
    )
  }
  func configure(_ c: MouseConfig, active: Bool) {
    config = c
    enabled = active ? c.vendor : []
    syncLinks()
  }
  func syncLinks() {
    for (n, link) in links {
      guard let id = devices[n]?.id else { continue }
      var keys = Set<Int>()
      if enabled.contains(id) {
        let r = config.resolved(MouseScope(model: id, app: latestApp))
        if r.gestures == true, let key = r.gestureButton { keys.insert(key) }
        if r.mapping == true {
          for k in [MouseKey.thumb, MouseKey.mode]
          where r.actions.contains(where: {
            $0.key.hasPrefix("\(k):") && $0.value != .native && $0.value != .run(.none)
          }) {
            keys.insert(k)
          }
        }
        if testing { keys.formUnion([MouseKey.thumb, MouseKey.mode]) }
      }
      link.divert(keys)
    }
  }
  func apply(_ device: String, _ settings: LogiSettings) {
    guard let link = links.first(where: { devices[$0.key]?.id == device })?.value else { return }
    link.write(settings)
  }
  // Device battery reads are scoped to the settings inspector, independent
  // of the menu bar and of background input monitoring.
  let batteries = BatteryMonitor()
  private var monitoring = false
  private var inspecting = false
  private var paused = false
  var needsHID: Bool { !paused && (monitoring || inspecting) }
  func setPaused(_ value: Bool) {
    guard paused != value else { return }
    paused = value
    batteries.pause(paused || !inspecting)
    if needsHID { start() } else { stop() }
  }
  func setMonitoring(_ on: Bool) {
    monitoring = on
    if on { start() } else if !needsHID { stop() }
  }
  func inspect(_ on: Bool) {
    guard inspecting != on else { return }
    inspecting = on
    batteries.pause(paused || !inspecting)
    if !on { testing = false }
    if on { rescan() } else if !needsHID { stop() }
  }
  func rescan() {
    guard needsHID else { return }
    if manager == nil {
      start()
      return
    }
    if !status.isEmpty && CGPreflightListenEventAccess() {
      stop()
      status = ""
      start()
      return
    }
    for l in links.values { l.read() }
  }
  private func start() {
    guard needsHID, manager == nil else { return }
    let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    manager = m
    let filters: [[String: Int]] = [
      [kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 2],
      [kIOHIDVendorIDKey: 1133, kIOHIDProductIDKey: 0xc548, kIOHIDDeviceUsagePageKey: 0xff00],
    ]
    IOHIDManagerSetDeviceMatchingMultiple(m, filters as CFArray)
    let ctx = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(
      m,
      { ctx, _, _, d in
        guard let ctx else { return }
        Unmanaged<MouseDevices>.fromOpaque(ctx).takeUnretainedValue().update(d, true)
      }, ctx)
    IOHIDManagerRegisterDeviceRemovalCallback(
      m,
      { ctx, _, _, d in
        guard let ctx else { return }
        Unmanaged<MouseDevices>.fromOpaque(ctx).takeUnretainedValue().update(d, false)
      }, ctx)
    let values: [[String: Int]] = [
      [kIOHIDElementUsagePageKey: 9],
      [kIOHIDElementUsagePageKey: 1, kIOHIDElementUsageKey: 56],
      [kIOHIDElementUsagePageKey: 12, kIOHIDElementUsageKey: 0x238],
    ]
    IOHIDManagerSetInputValueMatchingMultiple(m, values as CFArray)
    IOHIDManagerRegisterInputValueCallback(
      m,
      { ctx, _, _, v in
        guard let ctx else { return }
        Unmanaged<MouseDevices>.fromOpaque(ctx).takeUnretainedValue().value(v)
      }, ctx)
    IOHIDManagerRegisterInputReportCallback(
      m,
      { ctx, status, sender, _, id, ptr, n in
        guard let ctx, let sender, status == 0, id == 17 || id == 16, n >= 6, n <= 20 else {
          return
        }
        let owner = Unmanaged<MouseDevices>.fromOpaque(ctx).takeUnretainedValue()
        let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
        guard CFGetTypeID(device) == IOHIDDeviceGetTypeID(),
          let link = owner.links[MouseDevices.registry(device)]
        else { return }
        var bytes = Array(UnsafeBufferPointer(start: ptr, count: n))
        if n == 19 || n == 6 { bytes.insert(UInt8(id), at: 0) }
        link.receive(bytes)
      }, ctx)
    let opened = IOHIDManagerOpen(m, 0)
    IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    if opened != 0 { status = L("未能读取部分设备，请检查输入监控权限。") }
  }
  func stop() {
    guard manager != nil || !links.isEmpty || lastPoint != nil || !lastInput.isEmpty else { return }
    for link in links.values { link.close() }
    links.removeAll()
    if let m = manager {
      IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerClose(m, 0)
    }
    manager = nil
    last = nil
    observed.removeAll()
    refreshScreens = 0
    workspaces.removeAll()
    lastPoint = nil
    latestModel = ""
    latestApp = ""
    status = ""
    devices.removeAll()
    connected = []
    hardware = [:]
    lastInput = [:]
  }
  private func publish() {
    connected = Dictionary(grouping: devices.values, by: \.id).compactMap { $0.value.first }.sorted
    { $0.name < $1.name }

  }
  private func update(_ d: IOHIDDevice, _ added: Bool) {
    let n = Self.registry(d)
    if !added {
      links.removeValue(forKey: n)?.close()
      if let old = devices.removeValue(forKey: n) { hardware[old.id] = nil }
      lastInput = [:]
      lost?()
      publish()
      return
    }
    guard n != 0, let dev = MouseDevice.inspect(d) else { return }
    let bolt = dev.id == "1133:50504"
    let mouse = MouseDevice.isPointerInterface(
      page: IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int,
      usage: IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsageKey as CFString) as? Int)
    if mouse {
      devices[n] = dev
      publish()
    }
    guard dev.logitech && ((mouse && dev.transport.contains("Bluetooth")) || (bolt && !mouse))
    else { return }
    let link = LogiLink(device: d, bolt: bolt)
    links[n] = link
    link.changed = { [weak self] result in
      guard let self, self.links[n] != nil else { return }
      if bolt {
        guard let name = result.name else { return }
        let model = MouseDevice(
          id: name.lowercased().contains("mx master 3s") ? "1133:45108" : "logi:" + name,
          name: name, transport: "Logi Bolt", buttons: [0, 1, 2, 3, 4, 1010, 1011])
        self.devices[n] = model
        self.publish()
      }
      guard let id = self.devices[n]?.id else { return }
      self.hardware[id] = result
      self.syncLinks()
    }
    link.press = { [weak self] key, down in
      guard let self, let id = self.devices[n]?.id else { return }
      self.vendorPress?(id, key, down)
    }
    link.read()
  }
}
