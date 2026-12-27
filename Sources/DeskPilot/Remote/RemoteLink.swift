import AppKit
import CoreBluetooth
import IOKit.hid

struct RemoteDevice: Identifiable, Codable, Equatable {
  let id: UUID
  var name: String
  var modelNumber: String?
  static func normalizedModel(_ value: String?) -> String? {
    guard
      let model = value?.trimmingCharacters(
        in: CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
      ).uppercased(),
      !model.isEmpty, model.count <= 32
    else { return nil }
    return model
  }
  var usesRC003Artwork: Bool { model == "RC003" }
  static func matches(_ name: String) -> Bool {
    [
      "mi rc", "xiaomi bluetooth remote 2", "xiaomi bluetooth remote 2 pro", "小米蓝牙语音遥控器",
      "小米蓝牙遥控器 2", "小米蓝牙遥控器 2 pro", "rc001", "rc003",
    ].contains(name.trimmed.lowercased())
  }
  var display: String {
    switch model {
    case "RC003": return L("小米蓝牙遥控器 2 Pro")
    case "RC001": return L("小米蓝牙遥控器 2")
    default: return name
    }
  }
  var model: String? {
    if let reported = Self.normalizedModel(modelNumber) { return reported }
    switch name.trimmed.lowercased() {
    case "rc003", "xiaomi bluetooth remote 2 pro", "小米蓝牙遥控器 2 pro": return "RC003"
    case "rc001", "xiaomi bluetooth remote 2", "小米蓝牙遥控器 2": return "RC001"
    default: return nil
    }
  }
  var detail: String {
    [model, String(id.uuidString.suffix(4))].compactMap { $0 }.joined(separator: " · ")
  }
}

// HID reports are limited to the Xiaomi remote keyboard collection.
final class RemoteHID {
  private var manager: IOHIDManager?
  var report: (Set<RemoteKey>) -> Void = { _ in }
  var changed: (String, Bool) -> Void = { _, _ in }
  private var devices = [UInt64: Set<UInt64>]()
  private var exclusiveIDs = Set<UInt64>()
  private let filterKeys = RemoteKeyFilter()
  private var heldUsages = Set<UInt8>()
  var testing = false
  var clearsInput: (RemoteKey) -> Bool = { _ in false }
  var modelRead: (String) -> Void = { _ in }
  var canTest: Bool { seized || filterKeys.available }
  private var preferExclusive = false
  var seized: Bool { devices.count == 1 && devices.keys.allSatisfy(exclusiveIDs.contains) }

  // The sender can be the HID device itself or its child keyboard event service.
  // Rebuild on service publication, never walk the registry in the key callback.
  private var servicePort: IONotificationPortRef?
  private var serviceIterator: io_iterator_t = 0

  private func stopWatchingServices() {
    if serviceIterator != 0 { IOObjectRelease(serviceIterator) }
    serviceIterator = 0
    if let servicePort { IONotificationPortDestroy(servicePort) }
    servicePort = nil
  }

  private func watchServices() {
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    servicePort = port
    let result = IOServiceAddMatchingNotification(
      port, kIOFirstMatchNotification, IOServiceMatching("IOHIDEventService"),
      { context, iterator in
        guard let context else { return }
        Unmanaged<RemoteHID>.fromOpaque(context).takeUnretainedValue().servicesChanged(iterator)
      }, Unmanaged.passUnretained(self).toOpaque(), &serviceIterator)
    guard result == KERN_SUCCESS,
      let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue()
    else {
      stopWatchingServices()
      return
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    servicesChanged(serviceIterator)
  }

  private func servicesChanged(_ iterator: io_iterator_t) {
    guard iterator == serviceIterator, iterator != 0 else { return }
    // Drain even unrelated services to re-arm the notification. Only the
    // attached remote's subtree may contribute new sender IDs.
    while true {
      let entry = IOIteratorNext(iterator)
      if entry == 0 { break }
      IOObjectRelease(entry)
    }
    guard devices.count == 1, !seized, let id = devices.keys.first else { return }
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
    guard root != 0 else { return }
    defer { IOObjectRelease(root) }
    let current = Self.senders(for: root, id: id)
    if current != devices[id] {
      devices[id] = current
      filterKeys.updateSenders(current)
    }
  }

  private static func senders(for service: io_service_t, id: UInt64) -> Set<UInt64> {
    var ids: Set<UInt64> = [id]
    var iterator: io_iterator_t = 0
    guard
      IORegistryEntryCreateIterator(
        service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator
      ) == KERN_SUCCESS
    else { return ids }
    defer { IOObjectRelease(iterator) }
    while true {
      let entry = IOIteratorNext(iterator)
      guard entry != 0 else { break }
      defer { IOObjectRelease(entry) }
      var child: UInt64 = 0
      if IOObjectConformsTo(entry, "IOHIDEventService") != 0
        || IOObjectConformsTo(entry, "IOHIDInterface") != 0,
        IORegistryEntryGetRegistryEntryID(entry, &child) == KERN_SUCCESS
      {
        ids.insert(child)
      }
    }
    return ids
  }

  private func update(_ device: IOHIDDevice, added: Bool) {
    let service = IOHIDDeviceGetService(device)
    var id: UInt64 = 0
    guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return }
    if added {
      guard devices[id] == nil else { return }
      devices[id] = Self.senders(for: service, id: id)
      if preferExclusive {
        IOHIDDeviceClose(device, 0)
        let code = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        if code == kIOReturnSuccess {
          exclusiveIDs.insert(id)
        } else if IOHIDDeviceOpen(device, 0) != kIOReturnSuccess {
          devices[id] = nil
          changed("遥控器按键接入失败", false)
          return
        }
      }
    } else {
      exclusiveIDs.remove(id)
      devices[id] = nil
    }
    if added && devices.count == 1 {
      let number =
        IOHIDDeviceGetProperty(device, "ModelNumber" as CFString) as? String
        ?? IORegistryEntryCreateCFProperty(service, "ModelNumber" as CFString, nil, 0)?
        .takeRetainedValue() as? String
      if let value = RemoteDevice.normalizedModel(number) { modelRead(value) }
    }
    heldUsages = []
    stopWatchingServices()
    if !seized, devices.count == 1, let senders = devices.values.first {
      filterKeys.start(senders: senders)
      watchServices()
    } else {
      filterKeys.stop()
    }
    changed(
      devices.count == 1
        ? (seized ? "已接入" : "已接入 · 兼容模式") : devices.isEmpty ? "等待遥控器唤醒" : "请只连接一只小米遥控器",
      devices.count == 1)
  }
  func open(exclusive: Bool) {
    close()
    guard CGPreflightListenEventAccess(), AXIsProcessTrusted() else {
      changed("请开启输入监控和辅助功能", false)
      return
    }
    let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    manager = m
    let filter: [String: Int] = [
      kIOHIDVendorIDKey: 0x2717, kIOHIDProductIDKey: 0x32B8,
      kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 6,
    ]
    IOHIDManagerSetDeviceMatching(m, filter as CFDictionary)
    let ctx = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(
      m,
      { ctx, _, _, device in
        guard let ctx else { return }
        Unmanaged<RemoteHID>.fromOpaque(ctx).takeUnretainedValue().update(device, added: true)
      }, ctx)
    IOHIDManagerRegisterDeviceRemovalCallback(
      m,
      { ctx, _, _, device in
        guard let ctx else { return }
        Unmanaged<RemoteHID>.fromOpaque(ctx).takeUnretainedValue().update(device, added: false)
      }, ctx)
    IOHIDManagerRegisterInputReportCallback(
      m,
      { ctx, status, _, _, identifier, data, n in
        guard let ctx, status == 0, n >= 6, n <= 9 else { return }
        let monitor = Unmanaged<RemoteHID>.fromOpaque(ctx).takeUnretainedValue()
        guard monitor.devices.count == 1,
          let keys = RemoteKey.report(identifier, Array(UnsafeBufferPointer(start: data, count: n)))
        else { return }
        if !monitor.seized {
          let usages = Set(UnsafeBufferPointer(start: data, count: n).suffix(6))
          let new = usages.subtracting(monitor.heldUsages)
          monitor.heldUsages = usages
          // Suppress the native key too (e.g. Return would submit the field).
          let voice = usages.first { RemoteKey.usages[$0] == .voice }
          monitor.filterKeys.arm(
            Set(
              new.compactMap { usage -> Int64? in
                guard let key = RemoteKey.usages[usage] else { return nil }
                return RemoteNativeKey.code(
                  usage, intercept: monitor.testing || monitor.clearsInput(key))
              }),
            heldVoice: voice.flatMap { RemoteNativeKey.code($0, intercept: true) })
        }
        monitor.report(keys)
      }, ctx)
    preferExclusive = exclusive
    let status = IOHIDManagerOpen(m, 0)
    IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    if status != kIOReturnSuccess {
      close()
      changed("按键接入失败，请检查输入监控", false)
    }
  }
  func close() {
    stopWatchingServices()
    if let m = manager {
      IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerClose(m, 0)
    }
    filterKeys.stop()
    heldUsages = []
    exclusiveIDs.removeAll()
    manager = nil
    devices.removeAll()
  }
  deinit { close() }
}

struct RemoteReconnect {
  var enabled = false
  var preferred: UUID?
  var paused = false

  var target: UUID? { enabled && !paused ? preferred : nil }

  func waitsForWake(_ id: UUID) -> Bool { target == id }
}

final class RemoteLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  private static func channel(_ digit: String) -> CBUUID {
    CBUUID(string: "AB5E000" + digit + "-5A21-4F05-BC7D-AF01F617B664")
  }
  private let service = channel("1"), tx = channel("2"), voice = channel("3"),
    control = channel("4")
  private let deviceInfo = CBUUID(string: "180A"), modelCharacteristic = CBUUID(string: "2A24")
  private(set) var modelNumber: String?
  var modelRead: (String) -> Void = { _ in }
  private let battery = CBUUID(string: "180F"), level = CBUUID(string: "2A19"),
    charge = CBUUID(string: "2BED")
  private var central: CBCentralManager?
  private var current: CBPeripheral?
  private var pool = [UUID: CBPeripheral]()
  private var channels = [CBUUID: CBCharacteristic]()
  private var requested = false
  private var wanted: UUID?
  private var reconnectPolicy = RemoteReconnect()
  private var auto: Bool { reconnectPolicy.enabled }
  private var browsing = false, waitingForWake = false
  private var retries = 0
  private var timeout: DispatchWorkItem?, retry: DispatchWorkItem?, scanEnd: DispatchWorkItem?
  var status: (String) -> Void = { _ in }
  var results: ([RemoteDevice]) -> Void = { _ in }
  var lost: () -> Void = {}
  var connected: (RemoteDevice) -> Void = { _ in }
  var batteryValue: (Int?, Bool?) -> Void = { _, _ in }
  var bytes: (Data) -> Void = { _ in }
  var command: ([UInt8]) -> Void = { _ in }
  var scanning: (Bool) -> Void = { _ in }
  var decoder = RemoteStream()
  func start(preferred: UUID?, reconnect: Bool) {
    reconnectPolicy.enabled = reconnect
    reconnectPolicy.preferred = preferred
    if current == nil { wanted = reconnectPolicy.target }
    if central == nil {
      central = CBCentralManager(
        delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    } else {
      resume()
    }
  }
  func updateAuto(_ on: Bool) {
    if on && !auto { reconnectPolicy.paused = false }
    reconnectPolicy.enabled = on
    if !on {
      if waitingForWake { stop(); return }
      retry?.cancel()
      if current == nil { wanted = nil }
    }
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard central === self.central else { return }
    if central.state == .poweredOn {
      resume()
      return
    }
    stopScan()
    retry?.cancel()
    if !auto { wanted = nil }
    clear()
    pool.removeAll()
    results([])
    switch central.state {
    case .unauthorized: status("请允许 DeskPilot 使用蓝牙")
    case .poweredOff: status("系统蓝牙已关闭")
    case .unsupported: status("此 Mac 不支持低功耗蓝牙")
    default: status("正在准备蓝牙…")
    }
  }
  private func resume() {
    guard let central, central.state == .poweredOn else { return }
    if browsing { scan() }
    guard let id = wanted, current == nil else { return }
    if let known = central.retrieveConnectedPeripherals(withServices: [service]).first(where: { $0.identifier == id })
      ?? central.retrievePeripherals(withIdentifiers: [id]).first {
      pool[id] = known
      connect(id)
    } else {
      scan()
    }
  }
  func scan() {
    browsing = true
    guard let central, central.state == .poweredOn else {
      status("请检查蓝牙开关和权限")
      return
    }
    stopScan()
    browsing = true
    pool.removeAll()
    results([])
    scanning(true)
    central.scanForPeripherals(withServices: nil, options: nil)
    let item = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.stopScan()
      if self.wanted != nil && self.current == nil { self.recover("未找到遥控器，请按任意键唤醒") }
    }
    scanEnd = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: item)
    for device in central.retrieveConnectedPeripherals(withServices: [service]) {
      found(device)
    }
  }
  func stopScan() {
    scanEnd?.cancel()
    browsing = false
    if central?.isScanning == true { central?.stopScan() }
    scanning(false)
  }
  private func found(_ device: CBPeripheral) {
    guard device.identifier != current?.identifier,
      RemoteDevice.matches(device.name ?? "") || device.identifier == wanted
    else { return }
    pool[device.identifier] = device
    results(
      pool.values.map { RemoteDevice(id: $0.identifier, name: $0.name ?? "小米蓝牙语音遥控器") }.sorted {
        $0.name < $1.name
      })
    if wanted == device.identifier && current == nil { connect(device.identifier) }
  }
  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi _: NSNumber
  ) {
    guard central === self.central, browsing else { return }
    found(peripheral)
  }
  func disconnect() {
    reconnectPolicy.paused = true
    stop()
  }
  func connect(_ id: UUID) {
    reconnectPolicy.paused = false
    guard let central, central.state == .poweredOn else {
      if central?.state == .unknown || central?.state == .resetting {
        wanted = id
        status("正在准备蓝牙…")
      } else {
        status("请开启蓝牙并允许访问")
      }
      return
    }
    guard current?.identifier != id else { return }
    retry?.cancel()
    stopScan()
    clear()
    wanted = id
    guard let device = pool[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else {
      scan()
      return
    }
    current = device
    device.delegate = self
    // A pending CoreBluetooth connection delivers didConnect on wake.
    // Cancelling it on a timer leaves gaps while the remote is asleep.
    waitingForWake = reconnectPolicy.waitsForWake(id)
    if waitingForWake {
      status("等待遥控器唤醒，按任意键自动连接")
    } else {
      status("正在连接…")
      armTimeout("连接超时，请唤醒遥控器并检查设备占用")
    }
    central.connect(device, options: nil)
  }
  private func armTimeout(_ reason: String) {
    timeout?.cancel()
    let item = DispatchWorkItem { [weak self] in self?.recover(reason) }
    timeout = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: item)
  }
  private func clear() {
    waitingForWake = false
    timeout?.cancel()
    if let old = current {
      lost()
      current = nil
      old.delegate = nil
      if central?.state == .poweredOn { central?.cancelPeripheralConnection(old) }
    }
    modelNumber = nil
    channels.removeAll()
    requested = false
    decoder = RemoteStream()
  }
  func stop(shutdown: Bool = false) {
    wanted = nil
    retries = 0
    retry?.cancel()
    stopScan()
    clear()
    status("未连接")
    if shutdown {
      central?.delegate = nil
      central = nil
      pool.removeAll()
      results([])
    }
  }
  private func recover(_ reason: String) {
    clear()
    status(reason)
    guard wanted != nil, auto else {
      wanted = nil
      return
    }
    retry?.cancel()
    retries = min(6, retries + 1)
    let item = DispatchWorkItem { [weak self] in self?.resume() }
    retry = item
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(1 << retries), execute: item)
  }
  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
    guard c === central, p === current else { return }
    waitingForWake = false
    armTimeout("语音服务响应超时，请检查设备占用")
    status("正在检查语音服务…")
    p.discoverServices([service, battery, deviceInfo])
  }
  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    if c === central, p === current { recover("连接失败，请检查系统蓝牙配对") }
  }
  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?)
  {
    guard c === central, p === current, p.state == .disconnected else { return }
    if decoder.frameBytes > 0 && reconnectPolicy.waitsForWake(p.identifier) {
      // Re-arm immediately after a live session. Failed handshakes still back off.
      clear()
      resume()
    } else {
      recover("遥控器已断开")
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard p === current else { return }
    guard let services = p.services, services.contains(where: { $0.uuid == service }) else {
      recover("没有找到遥控器语音服务")
      return
    }
    for s in services {
      if s.uuid == service { p.discoverCharacteristics([tx, voice, control], for: s) }
      if s.uuid == deviceInfo { p.discoverCharacteristics([modelCharacteristic], for: s) }
      if s.uuid == battery { p.discoverCharacteristics([level, charge], for: s) }
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    guard p === current else { return }
    for ch in s.characteristics ?? [] {
      channels[ch.uuid] = ch
      if ch.uuid == modelCharacteristic {
        if ch.properties.contains(.read) { p.readValue(for: ch) }
      } else if ch.uuid == level || ch.uuid == charge {
        if ch.properties.contains(.read) { p.readValue(for: ch) }
        if ch.properties.contains(.notify) { p.setNotifyValue(true, for: ch) }
      } else if ch.uuid == control || ch.uuid == voice {
        p.setNotifyValue(true, for: ch)
      }
    }
    if s.uuid == service && [voice, control, tx].contains(where: { channels[$0] == nil }) {
      recover("语音通道不完整")
    }
  }
  func peripheral(
    _ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?
  ) {
    guard p === current, ch.uuid == control || ch.uuid == voice else { return }
    guard error == nil else {
      recover("无法订阅语音数据")
      return
    }
    if !requested, channels[control]?.isNotifying == true, channels[voice]?.isNotifying == true {
      requested = true
      write(RemoteStream.query)
    }
  }
  @discardableResult func write(_ data: Data) -> Bool {
    guard let current, current.state == .connected, let ch = channels[tx] else { return false }
    let response = !ch.properties.contains(.writeWithoutResponse)
    guard response ? ch.properties.contains(.write) : current.canSendWriteWithoutResponse else {
      return false
    }
    current.writeValue(data, for: ch, type: response ? .withResponse : .withoutResponse)
    return true
  }
  func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
    guard p === current, error == nil, let data = ch.value, !data.isEmpty else { return }
    if ch.uuid == modelCharacteristic {
      if let model = RemoteDevice.normalizedModel(String(data: data, encoding: .utf8)) {
        modelNumber = model
        modelRead(model)
      }
      return
    }
    if ch.uuid == level {
      if let b = data.first, b <= 100 { batteryValue(Int(b), nil) }
      return
    }
    if ch.uuid == charge {
      let a = Array(data)
      if a.count >= 3 && a[0] & 1 != 0 && a[1] & 1 != 0 {
        let state = (a[1] >> 5) & 3
        if state == 1 || state == 3 { batteryValue(nil, state == 3) }
      }
      return
    }
    if ch.uuid == voice {
      bytes(data)
      return
    }
    guard ch.uuid == control, requested else { return }
    if data.first == 11 && decoder.frameBytes == 0 {
      guard decoder.configure(Array(data)) else {
        stop()
        status("遥控器未提供 16 kHz 音频")
        return
      }
      timeout?.cancel()
      retries = 0
      reconnectPolicy.preferred = p.identifier
      status("已连接")
      connected(
        RemoteDevice(id: p.identifier, name: p.name ?? "小米蓝牙语音遥控器", modelNumber: modelNumber))
    } else if decoder.frameBytes > 0 {
      command(Array(data))
    }
  }
}
