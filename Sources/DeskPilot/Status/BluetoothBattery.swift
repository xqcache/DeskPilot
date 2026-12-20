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
