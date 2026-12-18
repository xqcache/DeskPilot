import AppKit
import CoreBluetooth

struct BatteryDevice: Identifiable, Codable, Equatable {
  let id: String
  let name: String
  var category = ""
  var visible = true
  var text = false

  var symbol: String {
    let key = (category + " " + name).lowercased()
    if ["mouse", "鼠标", "mx master"].contains(where: key.contains) { return "computermouse" }
    if ["ear", "head", "buds", "airpods", "耳机", "audio"].contains(where: key.contains) {
      return "headphones"
    }
    if key.contains("keyboard") || key.contains("键盘") { return "keyboard" }
    if key.contains("remote") || key.contains("遥控") { return "appletvremote.gen4" }
    if key.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
    return "battery.75"
  }
}

struct BatteryReport: Identifiable, Equatable {
  let device: BatteryDevice
  var id: String { device.id }
  var level: Int?
  var detail = ""
  var label: String { level.map { "\($0)%" } ?? "—" }

  // Some headsets only publish separate earbud levels. Show the lower earbud,
  // never substitute the charging case for the headset.
  static func system(_ data: Data) -> [BatteryReport] {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let info = (json["SPBluetoothDataType"] as? [[String: Any]])?.first,
      let connected = info["device_connected"] as? [[String: [String: Any]]]
    else { return [] }
    return connected.flatMap { entry in
      entry.compactMap { name, properties -> BatteryReport? in
        guard let address = properties["device_address"] as? String, !address.isEmpty else {
          return nil
        }
        let id = "bt-" + address.lowercased().replacingOccurrences(of: ":", with: "-")
        let device = BatteryDevice(
          id: id, name: name, category: properties["device_minorType"] as? String ?? "")
        var main: Int?
        var sides: [Int] = []
        var parts: [String] = []
        for key in properties.keys.sorted() where key.lowercased().contains("battery") {
          let raw = String(describing: properties[key]!).replacingOccurrences(of: "%", with: "")
          guard let n = Int(raw.trimmingCharacters(in: .whitespaces)), (0...100).contains(n) else {
            continue
          }
          let field = key.lowercased()
          if field.contains("left") {
            sides.append(n)
            parts.append("左耳 \(n)%")
          } else if field.contains("right") {
            sides.append(n)
            parts.append("右耳 \(n)%")
          } else if field.contains("case") {
            parts.append("盒 \(n)%")
          } else if field.contains("level") || field.contains("percent") {
            main = n
          }
        }
        return BatteryReport(
          device: device, level: main ?? sides.min(), detail: parts.joined(separator: " · "))
      }
    }
  }

  static func merged(ble: [BatteryReport], system: [BatteryReport]) -> [BatteryReport] {
    // Omit redundant unsupported rows, but never collapse supported devices by name.
    let all = ble + system
    let supported = Set(all.filter { $0.level != nil }.map { $0.device.name })
    var ids = Set<String>()
    return all.filter {
      ($0.level != nil || !supported.contains($0.device.name)) && ids.insert($0.id).inserted
    }.sorted { ($0.device.name, $0.id) < ($1.device.name, $1.id) }
  }
}

extension BarPreferences {
  var devices: [BatteryDevice] {
    get { batteryDevices ?? [] }
    set { batteryDevices = newValue.isEmpty ? nil : newValue }
  }
  var visibleDevices: [BatteryDevice] { devices.filter(\.visible) }
  mutating func addBattery(_ report: BatteryReport) {
    guard let level = report.level, (0...100).contains(level),
      !devices.contains(where: { $0.id == report.id })
    else { return }
    devices.append(report.device)
  }
}

// Independent central. Query only peripherals already connected to macOS.
// No pairing, scanning, HID capture or device-specific remote protocol.
final class BatteryMonitor: NSObject, ObservableObject, CBCentralManagerDelegate,
  CBPeripheralDelegate
{
  @Published private(set) var reports: [BatteryReport] = []
  @Published private(set) var message = ""
  @Published private(set) var loading = false
  var changed: () -> Void = {}
  private var wanted = Set<String>()
  private var browsing = false
  private var suspended = false
  private var timer: Timer?
  private var central: CBCentralManager?
  private var links = [String: CBPeripheral]()
  private var ble = [String: BatteryReport]()
  private var classic: [BatteryReport] = []
  private var query: Process?
  private let service = CBUUID(string: "180F")
  private let level = CBUUID(string: "2A19")
  private var active: Bool { !suspended && (browsing || !wanted.isEmpty) }
  func select(_ devices: [BatteryDevice]) {
    let next = Set(devices.map(\.id))
    guard wanted != next else { return }
    wanted = next
    refresh()
  }
  func browse(_ flag: Bool) {
    browsing = flag
    refresh()
  }
  func pause(_ flag: Bool) {
    suspended = flag
    refresh()
  }
  func example(_ values: [BatteryReport]) { reports = values }
  func refresh() {
    guard active else {
      timer?.invalidate()
      timer = nil
      release(except: [])
      central?.delegate = nil
      central = nil
      cancelQuery()
      publish()
      return
    }
    if timer == nil {
      let tick = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
        self?.refresh()
      }
      tick.tolerance = 5
      timer = tick
    }
    if central == nil {
      central = CBCentralManager(
        delegate: self, queue: .main,
        options: [CBCentralManagerOptionShowPowerAlertKey: false])
    } else if let central {
      centralManagerDidUpdateState(central)
    }
  }
  private func publish() {
    let next = BatteryReport.merged(ble: Array(ble.values), system: classic)
    if next != reports {
      reports = next
      changed()
    }
  }
  private func cancelQuery() {
    if let query, query.isRunning { query.terminate() }
    query = nil
    classic = []
    loading = false
  }
  private func systemLevels() {
    guard browsing || wanted.contains(where: { $0.hasPrefix("bt-") }) else {
      cancelQuery()
      return
    }
    guard query == nil else { return }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    task.arguments = ["SPBluetoothDataType", "-json", "-timeout", "8"]
    let output = Pipe()
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch {
      classic = []
      return
    }
    query = task
    loading = true
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let data = output.fileHandleForReading.readDataToEndOfFile()
      task.waitUntilExit()
      let result = BatteryReport.system(data)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.query === task else { return }
        self.query = nil
        self.loading = false
        self.classic = result.filter { self.browsing || self.wanted.contains($0.id) }
        self.publish()
      }
    }
  }
  private func release(except keep: Set<String>) {
    for (id, device) in links where !keep.contains(id) {
      device.delegate = nil
      if let central, central.state == .poweredOn { central.cancelPeripheralConnection(device) }
      links[id] = nil
      ble[id] = nil
    }
  }
  func centralManagerDidUpdateState(_ manager: CBCentralManager) {
    guard active, manager === central else { return }
    guard manager.state == .poweredOn else {
      message =
        manager.state == .unauthorized
        ? "请在「隐私与安全性 → 蓝牙」中允许 DeskPilot。"
        : manager.state == .poweredOff ? "请先打开 Mac 蓝牙。" : "正在准备蓝牙…"
      release(except: [])
      cancelQuery()
      publish()
      return
    }
    message = ""
    systemLevels()
    let devices = manager.retrieveConnectedPeripherals(withServices: [
      service, CBUUID(string: "1812"),
    ])
    .filter { browsing || wanted.contains($0.identifier.uuidString) }
    release(except: Set(devices.map { $0.identifier.uuidString }))
    for device in devices {
      let id = device.identifier.uuidString
      if let link = links[id] {
        if link.state == .connected { read(link, retry: true) }
        continue
      }
      links[id] = device
      ble[id] = BatteryReport(device: BatteryDevice(id: id, name: device.name ?? "蓝牙设备"))
      device.delegate = self
      manager.connect(device)
    }
    publish()
  }
  func centralManager(_ manager: CBCentralManager, didConnect device: CBPeripheral) {
    guard manager === central, links[device.identifier.uuidString] === device else { return }
    device.discoverServices([service])
  }
  func centralManager(
    _ manager: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?
  ) {
    let id = device.identifier.uuidString
    guard manager === central, links[id] === device else { return }
    links[id] = nil
    ble[id] = nil
    publish()
  }
  func centralManager(
    _ manager: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?
  ) {
    centralManager(manager, didDisconnectPeripheral: device, error: error)
  }
  func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
    guard links[device.identifier.uuidString] === device else { return }
    guard error == nil, device.services?.contains(where: { $0.uuid == service }) == true else {
      ble[device.identifier.uuidString]?.level = nil
      publish()
      return
    }
    for item in device.services ?? [] where item.uuid == service {
      device.discoverCharacteristics([level], for: item)
    }
  }
  func peripheral(
    _ device: CBPeripheral, didDiscoverCharacteristicsFor item: CBService, error: Error?
  ) {
    guard item.uuid == service else { return }
    read(device)
  }
  private func read(_ device: CBPeripheral, retry: Bool = false) {
    guard links[device.identifier.uuidString] === device else { return }
    guard
      let characteristic = device.services?.first(where: { $0.uuid == service })?
        .characteristics?.first(where: { $0.uuid == level && $0.properties.contains(.read) })
    else {
      ble[device.identifier.uuidString]?.level = nil
      publish()
      if retry { device.discoverServices([service]) }
      return
    }
    device.readValue(for: characteristic)
  }
  func peripheral(
    _ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    let id = device.identifier.uuidString
    guard links[id] === device, characteristic.uuid == level else { return }
    if error == nil, let data = characteristic.value, data.count == 1, let byte = data.first,
      byte <= 100
    {
      ble[id]?.level = Int(byte)
    } else {
      ble[id]?.level = nil
    }
    publish()
  }
}
