extension BarPreferences {
  var devices: [BatteryDevice] {
    get { batteryDevices ?? [] }
    set {
      batteryDevices = newValue.isEmpty ? nil : newValue
      if let ids = batteryMenuIDs {
        batteryMenuIDs = newValue.isEmpty ? nil : ids.intersection(newValue.map(\.id))
      }
    }
  }
  // Before per-surface selection, visible meant both. Preserve that choice until edited.
  var visibleDevices: [BatteryDevice] { devices.filter(\.visible) }
  private var menuIDs: Set<String> { batteryMenuIDs ?? Set(visibleDevices.map(\.id)) }
  var barDevices: [BatteryDevice] {
    let ids = menuIDs
    return devices.filter { ids.contains($0.id) }
  }
  var monitoredDevices: [BatteryDevice] {
    let ids = menuIDs
    return devices.filter { $0.visible || ids.contains($0.id) }
  }

  mutating func setBatteryMenu(_ id: String, _ shown: Bool) {
    guard devices.contains(where: { $0.id == id }) else { return }
    var ids = menuIDs
    if shown { ids.insert(id) } else { ids.remove(id) }
    batteryMenuIDs = ids
  }

  mutating func setBatteryPanel(_ id: String, _ shown: Bool) {
    guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
    batteryMenuIDs = menuIDs
    devices[index].visible = shown
  }

  mutating func addBattery(_ report: BatteryReport) {
    guard let level = report.level, (0...100).contains(level),
      !devices.contains(where: { $0.id == report.id })
    else { return }
    batteryMenuIDs = menuIDs
    devices.append(report.device)
  }
}
