import AppKit
import XCTest

@testable import DeskPilot

final class BatteryTests: XCTestCase {
  func testIndependentPanelAndMenuSelections() throws {
    var prefs = BarPreferences()
    let first = BatteryDevice(id: "mouse", name: "鼠标")
    prefs.addBattery(BatteryReport(device: first, level: 48))
    XCTAssertTrue(prefs.barDevices.isEmpty)
    XCTAssertEqual(prefs.visibleDevices, [first])
    XCTAssertEqual(prefs.monitoredDevices, [first])
    prefs.setBatteryMenu(first.id, true)
    XCTAssertEqual(prefs.monitoredDevices, [first])
    prefs.setBatteryPanel(first.id, false)
    XCTAssertEqual(prefs.barDevices.map(\.id), [first.id])
    XCTAssertTrue(prefs.visibleDevices.isEmpty)
    XCTAssertEqual(try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(prefs)), prefs)
    prefs.setBatteryMenu(first.id, false)
    XCTAssertTrue(prefs.monitoredDevices.isEmpty)
  }

  func testLegacyVisibleDevicesStayInBothLocationsUntilEdited() throws {
    var old = BarPreferences()
    old.devices = [BatteryDevice(id: "a", name: "A"), BatteryDevice(id: "b", name: "B", visible: false)]
    var prefs = try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(old))
    XCTAssertNil(prefs.batteryMenuIDs)
    XCTAssertEqual(prefs.barDevices.map(\.id), ["a"])
    prefs.setBatteryPanel("b", true)
    XCTAssertEqual(prefs.barDevices.map(\.id), ["a"])
    XCTAssertEqual(prefs.visibleDevices.map(\.id), ["a", "b"])
    prefs.devices.removeFirst()
    XCTAssertTrue(prefs.barDevices.isEmpty)
    XCTAssertEqual(prefs.monitoredDevices.map(\.id), ["b"])
  }

  func testSelectionIsUnlimitedAndKeyedByDevice() throws {
    var p = BarPreferences()
    for i in 0..<20 {
      let item = BatteryReport(device: BatteryDevice(id: String(i), name: "相同型号"), level: i)
      p.addBattery(item)
      p.addBattery(item)
    }
    for bad in [nil, -1, 101] as [Int?] {
      p.addBattery(BatteryReport(device: BatteryDevice(id: "bad", name: "未上报"), level: bad))
    }
    XCTAssertEqual(p.visibleDevices.count, 20)
    XCTAssertTrue(p.sampled.isEmpty)
    p.devices[0].visible = false
    p.devices[1].text = true
    XCTAssertEqual(p.visibleDevices.count, 19)
    XCTAssertEqual(try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(p)), p)
    p.resetDisplay()
    XCTAssertFalse(p.devices[0].visible)
    XCTAssertFalse(p.devices[1].text)
    p.devices.removeAll { $0.id == "1" }
    XCTAssertEqual(p.visibleDevices.count, 18)
    let duplicate = p.devices[0]
    p.devices.append(duplicate)
    XCTAssertFalse(p.valid)
  }

  func testConnectedSystemReportsAndEarbuds() throws {
    let data = Data(
      """
      {"SPBluetoothDataType":[{"device_connected":[
        {"Headphones":{"device_address":"AA:01","device_batteryLevelLeft":"70%",
          "device_batteryLevelRight":" 42 %","device_batteryLevelCase":"12%"}},
        {"Mouse":{"device_address":"AA:02","device_batteryLevelMain":"0%"}},
        {"Mouse":{"device_address":"AA:03","device_batteryLevelMain":100}},
        {"Case":{"device_address":"AA:04","device_batteryLevelCase":"80%"}},
        {"Unknown":{"device_address":"AA:05","device_batteryLevelMain":"250%"}}
      ],"device_not_connected":[{"Old":{"device_address":"AA:06","device_batteryLevelMain":"99%"}}]}]}
      """.utf8)
    let items = BatteryReport.system(data)
    XCTAssertEqual(items.count, 5)
    XCTAssertEqual(items.map(\.level), [42, 0, 100, nil, nil])
    XCTAssertTrue(items[0].detail.contains("盒 12%"))
    XCTAssertEqual(BatteryReport.system(Data()).count, 0)
    let merged = BatteryReport.merged(ble: [items[1]], system: items)
    XCTAssertEqual(merged.count, 5)
    XCTAssertEqual(merged.filter { $0.device.name == "Mouse" }.count, 2)
  }

  func testBatteryWidthsAndDisconnect() async {
    await MainActor.run {
      _ = NSApplication.shared
      for name in ["蓝牙遥控器", "无线鼠标", "AirPods", "Accessory"] {
        var device = BatteryDevice(id: name, name: name)
        for text in [true, false] {
          device.text = text
          let sizes = [nil, 4, 42, 100].map {
            StatusController.batteryImage(device, level: $0, mode: .comfortable).size.width
          }
          XCTAssertEqual(Set(sizes).count, 1)
          let full = StatusController.batteryImage(device, level: 100, mode: .compact).size.width
          let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
          let label = text ? String(name.prefix(8)) + " 100%" : "100%"
          let measured = (label as NSString).size(withAttributes: [.font: font]).width
          XCTAssertEqual(sizes[0], ceil(measured) + (text ? 0 : 18))
          XCTAssertEqual(full, sizes[0])
          XCTAssertEqual(
            StatusController.batteryImage(device, level: 100, mode: .spacious).size.width, full + 18
          )
          XCTAssertLessThan(
            StatusController.batteryImage(device, level: 4, mode: .compact).size.width, sizes[0])
        }
      }
    }
  }
}
