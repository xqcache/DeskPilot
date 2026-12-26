import XCTest

@testable import DeskPilot

final class DriveTests: XCTestCase {
  let device = DriveDevice(id: "a", name: "SSD", external: false)

  func testSelectionPersistsIndependentlyOfStatusItems() throws {
    let old = Data(#"{"enabled":["disk"],"split":false,"gigabytes":true,"interval":2}"#.utf8)
    var prefs = try JSONDecoder().decode(BarPreferences.self, from: old)
    XCTAssertTrue(prefs.drives.isEmpty)
    prefs.drives = [device, DriveDevice(id: "b", name: "SSD", external: true)]
    XCTAssertTrue(prefs.barDrives.isEmpty)
    prefs.drives[1].inBar = true
    XCTAssertEqual(prefs.barDrives.map(\.id), ["b"])
    prefs.drives[1].visible = false
    XCTAssertTrue(prefs.barDrives.isEmpty)
    XCTAssertTrue(prefs.valid)
    XCTAssertEqual(
      try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(prefs)), prefs)
    prefs.drives.append(device)
    XCTAssertFalse(prefs.valid)
  }

  func testReplugIgnoresBSDNumberAndDisambiguatesSameModel() {
    let a = DriveProbe.identity([["DiskUUID": "A", "DeviceIdentifier": "disk4s2"]])
    let b = DriveProbe.identity([["DiskUUID": "A", "DeviceIdentifier": "disk9s2"]])
    XCTAssertNotNil(a)
    XCTAssertEqual(a, b)
    XCTAssertNotEqual(a, DriveProbe.identity([["DiskUUID": "B", "DeviceIdentifier": "disk4s2"]]))
    XCTAssertNotNil(DriveProbe.identity([["VolumeUUID": "usb"]]))
    XCTAssertNil(DriveProbe.identity([["DeviceIdentifier": "disk4"]]))
  }

  func testSMARTReadingsAndWarnings() {
    var value = DriveReport(device: device, size: 500)
    DriveProbe.applySMART(
      [
        "temperature": ["current": 51], "smart_status": ["passed": true],
        "nvme_smart_health_information_log": [
          "critical_warning": 0, "temperature_sensors": [51, 39],
        ],
      ], to: &value)
    XCTAssertEqual(value.degrees, "51°C")
    XCTAssertEqual(value.healthy, true)
    DriveProbe.applySMART(
      ["nvme_smart_health_information_log": ["critical_warning": 2]], to: &value)
    XCTAssertEqual(value.healthy, false)
    var missing = DriveReport(device: device, size: 500)
    DriveProbe.applySMART(["temperature": ["current": 65535]], to: &missing)
    XCTAssertNil(missing.temperature)
    XCTAssertNil(missing.healthy)
    XCTAssertNil(missing.usedPercent)
    XCTAssertEqual(missing.degrees, "—")
  }

  func testAPFSSpaceCountsContainersNotVolumes() {
    let parts: [DriveProbe.Row] = [
      ["Content": "EFI", "DeviceIdentifier": "disk0s1"],
      ["Content": "Apple_APFS", "DeviceIdentifier": "disk0s2"],
      ["Content": "Apple_APFS_Recovery", "DeviceIdentifier": "disk0s3"],
    ]
    var container: DriveProbe.Row = [
      "PhysicalStores": [["DeviceIdentifier": "disk0s2"]],
      "CapacityCeiling": Int64(1000), "CapacityFree": Int64(400), "Volumes": [1, 2, 3],
    ]
    let space = DriveProbe.space(parts, containers: [container]) { _ in
      XCTFail()
      return nil
    }
    XCTAssertEqual(space?.0, 400)
    XCTAssertEqual(space?.1, 1000)
    container["PhysicalStores"] = [["DeviceIdentifier": "disk0s2"], ["DeviceIdentifier": "disk4"]]
    XCTAssertNil(DriveProbe.space(parts, containers: [container]) { _ in nil })
  }

  func testUSBVolumesAndUnknownSpace() {
    let parts = [["DeviceIdentifier": "disk6s1"], ["DeviceIdentifier": "disk6s2"]]
    let space = DriveProbe.space(parts, containers: []) { _ in
      ["VolumeSize": Int64(400), "FreeSpace": Int64(100)]
    }
    XCTAssertEqual(space?.0, 200)
    XCTAssertEqual(space?.1, 800)
    let value = DriveReport(device: device, size: 820, free: space?.0, capacity: space?.1)
    XCTAssertEqual(value.usedPercent, 75)
    XCTAssertNil(DriveProbe.space(parts, containers: []) { _ in ["FreeSpace": 0] })
  }
}
