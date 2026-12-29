import AppKit
import XCTest

@testable import DeskPilot

final class MouseTests: XCTestCase {
  func testMouseBatteryUsesPhysicalDeviceNotProfileOrName() {
    var mouse = MouseDevice(
      id: "1133:45108", name: "MX Master 3S", transport: "Bluetooth Low Energy",
      buttons: [], bluetoothID: "one", addressID: BatteryReport.addressID("AA-BB-CC-DD-EE-FF"))
    let reports = [
      BatteryReport(device: BatteryDevice(id: "two", name: mouse.name), level: 97),
      BatteryReport(device: BatteryDevice(id: "one", name: "Renamed"), level: 50),
      BatteryReport(device: BatteryDevice(id: "bt-aa-bb-cc-dd-ee-ff", name: mouse.name), level: 70),
    ]
    XCTAssertEqual(mouse.batteryLevel(in: reports), 50)
    mouse.bluetoothID = "two"
    XCTAssertEqual(mouse.batteryLevel(in: reports), 97)
    mouse.bluetoothID = nil
    XCTAssertEqual(mouse.batteryLevel(in: reports), 70)
    mouse.addressID = nil
    XCTAssertNil(mouse.batteryLevel(in: reports))
  }

  func testMouseBatteryTransportAndBounds() {
    var mouse = MouseDevice(
      id: "1:2", name: "Mouse", transport: "BLE", buttons: [], bluetoothID: "id")
    for level in [-1, 0, 100, 101] {
      mouse.battery = level
      XCTAssertEqual(mouse.batteryLevel(in: []), (0...100).contains(level) ? level : nil)
    }
    mouse.battery = 50
    for transport in ["USB", "Logi Bolt"] {
      mouse.transport = transport
      XCTAssertTrue(mouse.batteryIDs.isEmpty)
      XCTAssertNil(mouse.batteryLevel(in: []))
    }
  }

  func testMergedNavigation() {
    XCTAssertEqual(
      Page.features.filter { [.finder, .mouse, .status].contains($0) }, [.finder, .mouse, .status])
    XCTAssertEqual(Page.modules.filter { $0 == .mouse }.count, 1)
    XCTAssertFalse(Page.modules.contains(.status))
    XCTAssertFalse(Page.allCases.contains { $0.rawValue == "滚动来缩放" })
  }
  func testMigrateZoomOnly() throws {
    var p = Preferences()
    p.mouse = false
    p.zoom = true
    p.side = true
    p.exceptions = ["com.example"]
    p.reverse = true
    let old = try JSONEncoder().encode(p)
    var decoded = try JSONDecoder().decode(Preferences.self, from: old)
    decoded.migrateMouse()
    XCTAssertTrue(decoded.mouse && decoded.zoom)
    XCTAssertFalse(decoded.preview(MouseScope()).smooth)
    XCTAssertFalse(decoded.preview(MouseScope()).reverse)
    XCTAssertEqual(decoded.mouseConfig?.resolved(MouseScope()).mapping, false)
    XCTAssertEqual(decoded.preview(MouseScope(app: "com.google.Chrome")).zoomMode, .off)
    decoded.mouse = false
    decoded.migrateMouse()
    XCTAssertFalse(decoded.mouse)
    XCTAssertTrue(decoded.zoom)
  }
  func testMigrationPreservesExceptionsAndMappings() throws {
    var p = Preferences()
    p.mouse = true
    p.side = true
    p.back = .pin
    p.forward = .pass
    p.exceptions = ["com.microsoft.VSCode"]
    p.accelerate = nil
    p.migrateMouse()
    let scope = MouseScope(model: "mouse", app: "com.microsoft.VSCode")
    XCTAssertFalse(p.preview(scope).smooth)
    XCTAssertNil(p.preview(scope).accelerate)
    XCTAssertEqual(p.preview(scope).zoomMode, .keys)
    XCTAssertEqual(p.mouseConfig?.resolved(scope).plan(3).single.title, SideAction.pin.rawValue)
    XCTAssertEqual(p.mouseConfig?.resolved(scope).plan(4).single, .native)
    p.zoom = false
    XCTAssertEqual(p.preview(scope).zoomMode, .keys)
    XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p)), p)
  }
  func testSparseFieldAndTriggerInheritance() {
    var c = MouseConfig()
    c.profiles["|"] = MouseProfile(smooth: false, speed: 45)
    c.profiles["M|"] = MouseProfile(speed: 52, rate: 2, actions: ["3:1:0": .forward])
    c.profiles["|A"] = MouseProfile(speed: 60, actions: ["3:0:0": .disabled])
    c.profiles["M|A"] = MouseProfile(speed: 77, actions: ["3:2:0": .back])
    let scope = MouseScope(model: "M", app: "A")
    let v = c.resolved(scope)
    XCTAssertEqual(v.speed, 77)
    XCTAssertEqual(v.smooth, false)
    XCTAssertEqual(v.rate, 2)
    XCTAssertEqual(v.plan(3).single, .disabled)
    XCTAssertEqual(v.plan(3).double, .forward)
    XCTAssertEqual(v.plan(3).hold, .back)
    c.profiles["M|A"] = nil
    XCTAssertEqual(c.resolved(scope).speed, 60)
    XCTAssertEqual(c.resolved(MouseScope(model: "M")).speed, 52)
    XCTAssertEqual(c.resolved(MouseScope()).speed, 45)
    XCTAssertEqual(c.apps("M"), ["A"])
  }
  func testSmartNavigation() {
    XCTAssertEqual(MouseAction.back.shortcut("com.microsoft.VSCode"), Combo(27, Combo.ctrl))
    XCTAssertEqual(
      MouseAction.forward.shortcut("com.microsoft.VSCode"), Combo(27, Combo.ctrl | Combo.shift))
    XCTAssertEqual(MouseAction.back.shortcut("com.apple.finder"), Combo(33, Combo.cmd))
    XCTAssertEqual(MouseAction.forward.shortcut("com.apple.Safari"), Combo(30, Combo.cmd))
    XCTAssertNil(MouseAction.native.shortcut("com.microsoft.VSCode"))
  }
  func testModifierAndRepeat() {
    var p = MouseProfile.defaults
    p.actions[MouseKey.slot(3, 0, Combo.opt)] = .forward
    XCTAssertEqual(p.plan(3, mods: Wheel.mods([.maskAlternate])).single, .forward)
    XCTAssertEqual(p.plan(3, mods: Combo.shift).single, .back)
    p.repeats[MouseKey.slot(3)] = true
    XCTAssertTrue(p.plan(3).repeating)
    p.actions[MouseKey.slot(3, 2)] = .forward
    XCTAssertFalse(p.plan(3).repeating)
  }
  func testGestureThresholdAndDirections() {
    XCTAssertNil(MouseKey.direction(CGPoint(x: 28, y: 0), threshold: 30))
    for i in 0..<8 {
      let a = Double(i) * Double.pi / 4
      XCTAssertEqual(MouseKey.direction(CGPoint(x: sin(a) * 60, y: -cos(a) * 60), threshold: 30), i)
    }
  }
  func testSettingsBoundsAndBackup() {
    var c = MouseConfig()
    XCTAssertTrue(c.valid)
    c.intervalMS = 0
    XCTAssertFalse(c.valid)
    c.intervalMS = 60
    c.profiles["|"] = MouseProfile(speed: 999)
    XCTAssertFalse(c.valid)
    // Voice actions are not valid mouse actions, including in older backups.
    XCTAssertThrowsError(
      try JSONDecoder().decode(
        MouseAction.self, from: Data(#"{"run":{"_0":{"dictate":{}}}}"#.utf8)))
  }
  func testExistingButtonActionsDecodeWithoutTheRemote() throws {
    let saved = Data(
      #"[{"run":{"_0":{"key":{"_0":{"code":51,"modifiers":0}}}}},{"run":{"_0":{"system":{"_0":"提高音量"}}}}]"#
        .utf8)
    let actions = try JSONDecoder().decode([MouseAction].self, from: saved)
    XCTAssertEqual(actions, [.run(.key(Combo(51, 0))), .run(.system(.louder))])
    XCTAssertTrue(actions.allSatisfy { $0.valid && $0.repeatable })
  }
  func testLogiPacketAndLayout() {
    let report = LogiLink.packet(255, 0, 0, [0x22, 0x01])
    XCTAssertEqual(report.count, 20)
    XCTAssertEqual(Array(report.prefix(6)), [17, 255, 0, 13, 34, 1])
    let m = MouseDevice(
      id: "1133:45108", name: "MX Master 3S", transport: "BLE", buttons: [0, 1, 2, 3, 4, 7])
    XCTAssertTrue(m.controls.contains(7))
    XCTAssertTrue(m.controls.contains(MouseKey.thumb))
    XCTAssertTrue(MouseKey.name(7).contains("7"))
  }
  func testCompositeKeyboardDoesNotAppearAsMouse() {
    XCTAssertFalse(MouseDevice.isPointerInterface(page: 1, usage: 6))
    XCTAssertFalse(MouseDevice.isPointerInterface(page: 12, usage: 1))
    XCTAssertFalse(MouseDevice.isPointerInterface(page: nil, usage: nil))
    XCTAssertFalse(MouseDevice.isPointerInterface(page: 0xff00, usage: 1))
    XCTAssertTrue(MouseDevice.isPointerInterface(page: 1, usage: 2))
  }
  func testReservedButtonsAndLearnedControls() {
    let raw = Set(0...15).union([MouseKey.up, MouseKey.down])
    var master = MouseDevice(id: "1133:45108", name: "MX Master 3S", transport: "BLE", buttons: raw)
    master.trimReservedButtons()
    XCTAssertEqual(master.controls.count, 11)
    XCTAssertFalse(master.controls.contains(7))
    XCTAssertTrue(master.availableControls([7]).contains(7))
    var other = MouseDevice(id: "1:2", name: "Gaming Mouse", transport: "USB", buttons: raw)
    other.trimReservedButtons()
    XCTAssertTrue(other.controls.contains(15))
  }
  func testStatistics() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("statistics.sqlite3")
    let original = try StatisticsDB(url: url)
    try original.prepareRemote()
    try original.storeRemote([20_261_201: RemoteTotals(samples: 16000, sessions: 1)])
    let s = MouseUsage()
    let p = MouseScope(model: "M", app: "A")
    let now = UsagePeriod.calendar.date(
      from: DateComponents(year: 2026, month: 12, day: 20, hour: 15))!
    s.load(url)
    s.add(p, key: 3, steps: 11, zoom: 2, gesture: 1, at: now)
    s.add(MouseScope(model: "N", app: "B"), key: 4, at: now.addingTimeInterval(-86400))
    s.flush()
    let t = MouseUsage()
    t.load(url)
    XCTAssertEqual(t.totals(.day, at: now).count, 1)
    XCTAssertEqual(t.totals(.week, at: now).count, 2)
    XCTAssertEqual(t.totals(.week, model: "M", at: now).apps, ["A": 1])
    XCTAssertEqual(t.totals(.year, at: now).scroll, 11)
    XCTAssertEqual(t.totals(.year, at: now).zoom, 2)
    XCTAssertEqual(t.totals(.year, at: now).gestures, 1)
    t.clear()
    XCTAssertEqual(t.totals(.all, at: now), MouseTotals())
    XCTAssertEqual(try original.loadRemote()[20_261_201]?.sessions, 1)
  }
}

extension MouseTests {
  func testTapSuppressionAndTestMode() async throws {
    try await MainActor.run {
      var p = Preferences()
      p.mouse = true
      p.side = true
      p.migrateMouse()
      let w = Wheel(preview: p.mouseRuntime)
      let ev = try XCTUnwrap(
        CGEvent(
          mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero,
          mouseButton: CGMouseButton(rawValue: 3)!))
      ev.location = CGPoint(x: -99999, y: -99999)
      ev.setIntegerValueField(.mouseEventButtonNumber, value: 3)
      w.devices.testing = true
      XCTAssertTrue(w.handle(.otherMouseDown, ev))
      XCTAssertEqual(w.devices.last, 3)
      XCTAssertTrue(w.handle(.otherMouseUp, ev))
      XCTAssertFalse(w.handle(.otherMouseUp, ev))
      let escape = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true))
      escape.flags = []
      XCTAssertTrue(w.handle(.keyDown, escape))
      XCTAssertFalse(w.devices.testing)
      ev.setIntegerValueField(.mouseEventButtonNumber, value: 0)
      XCTAssertFalse(w.handle(.leftMouseDown, ev))
      XCTAssertFalse(w.handle(.leftMouseUp, ev))
    }
  }
  func testDisabledZoomLeavesMappingAndMasterPausePassesThrough() async throws {
    try await MainActor.run {
      let ev = try XCTUnwrap(
        CGEvent(
          mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero,
          mouseButton: CGMouseButton(rawValue: 3)!))
      ev.location = CGPoint(x: -99999, y: -99999)
      ev.setIntegerValueField(.mouseEventButtonNumber, value: 3)
      var p = Preferences()
      p.mouse = true
      p.side = true
      p.zoom = false
      p.trigger = .back
      p.migrateMouse()
      p.mouseConfig?.profiles["|"]?.actions["3:0:0"] = .disabled
      let w = Wheel(preview: p.mouseRuntime)
      XCTAssertTrue(w.handle(.otherMouseDown, ev))
      XCTAssertTrue(w.handle(.otherMouseUp, ev))
      p.mouse = false
      p.zoom = true
      let off = Wheel(preview: p.mouseRuntime)
      XCTAssertFalse(off.handle(.otherMouseDown, ev))
      XCTAssertFalse(off.handle(.otherMouseUp, ev))
      XCTAssertFalse(off.handle(.scrollWheel, ev))
    }
  }
  func testMouseAppMenuIncludesDeskPilotWithoutChangingFrontApp() async {
    await MainActor.run {
      let model = Model(smoke: true, previewDirectory: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString))
      let id = "local.xqliang.DeskPilot"
      let finder = TargetApp("com.apple.finder")
      model.apps = [finder]
      model.front = finder
      let list = model.appsIncludingSelf(currentID: id)
      XCTAssertEqual(list.filter { $0.id == id }.map(\.pid), [getpid()])
      XCTAssertEqual(model.apps, [finder])
      XCTAssertEqual(model.target, finder)
      model.apps = list
      XCTAssertEqual(model.appsIncludingSelf(currentID: id), list)
    }
  }

  func testDeskPilotWindowUsesOwnScrollRulesAndIgnoresGeneratedEvents() async throws {
    try await MainActor.run {
      let target = MouseTarget(pid: getpid(), number: 42, app: "local.xqliang.DeskPilot")
      var prefs = MouseRuntime(mouse: true)
      prefs.config.profiles["|"] = MouseProfile(smooth: false, reverse: false)
      let key = MouseScope(app: target.app).id
      prefs.config.profiles[key] = MouseProfile(reverse: true)
      let wheel = Wheel(preview: prefs)
      defer { wheel.stop() }
      let event = try XCTUnwrap(
        CGEvent(
          scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
      event.flags = []
      XCTAssertFalse(wheel.handle(.scrollWheel, event) { _ in target })
      XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -1)
      XCTAssertEqual(wheel.devices.latestApp, target.app)

      prefs.config.profiles[key] = MouseProfile(smooth: true)
      let smooth = Wheel(preview: prefs)
      defer { smooth.stop() }
      XCTAssertTrue(smooth.handle(.scrollWheel, event) { _ in target })
      let frame = try XCTUnwrap(smooth.nextScrollEvent(dtMs: 10) { _ in target })
      XCTAssertFalse(smooth.handle(.scrollWheel, frame) { _ in
        XCTFail("Generated scroll events must bypass target lookup")
        return target
      })
      XCTAssertNil(smooth.nextScrollEvent(dtMs: 10) { _ in MouseTarget(number: 43) })
    }
  }

  // Start far outside any display to distinguish the wheel's original
  // coordinates from the live Quartz location. Never post to the desktop.
  private func startScroll(_ wheel: Wheel) throws -> CGPoint {
    let event = try XCTUnwrap(
      CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
    event.flags = []
    event.location = CGPoint(x: -99999, y: -99999)
    XCTAssertTrue(wheel.handle(.scrollWheel, event))
    return event.location
  }

  func testScrollTailKeepsLivePointerAndStopsAtWindowBoundary() async throws {
    try await MainActor.run {
      let wheel = Wheel(preview: MouseRuntime(mouse: true))
      defer { wheel.stop() }
      let origin = try startScroll(wheel)
      for _ in 0..<3 {
        var checked: CGPoint?
        let frame = try XCTUnwrap(
          wheel.nextScrollEvent(dtMs: 10) { point in
            checked = point
            return MouseTarget()
          })
        XCTAssertNotEqual(frame.location, origin)
        XCTAssertEqual(checked, frame.location)
        XCTAssertFalse(wheel.handle(.scrollWheel, frame))
      }
      XCTAssertNil(wheel.nextScrollEvent(dtMs: 10) { _ in MouseTarget(number: 2) })
      XCTAssertNil(wheel.nextScrollEvent(dtMs: 10) { _ in MouseTarget() })
    }
  }

  func testPointerMovementAllowsScrollingButClickAndDragCancelTail() async throws {
    try await MainActor.run {
      let wheel = Wheel(preview: MouseRuntime(mouse: true))
      defer { wheel.stop() }
      for type: CGEventType in [.leftMouseDown, .leftMouseDragged, .rightMouseDragged] {
        let origin = try startScroll(wheel)
        let event = try XCTUnwrap(
          CGEvent(
            mouseEventSource: nil, mouseType: .mouseMoved,
            mouseCursorPosition: CGPoint(x: origin.x + 40, y: origin.y), mouseButton: .left))
        XCTAssertFalse(wheel.handle(.mouseMoved, event))
        XCTAssertNotNil(wheel.nextScrollEvent(dtMs: 10) { _ in MouseTarget() })
        XCTAssertFalse(wheel.handle(type, event))
        XCTAssertNil(wheel.nextScrollEvent(dtMs: 10) { _ in MouseTarget() })
      }
    }
  }

  func testModifiedWheelCancelsClick() async throws {
    let expectation = expectation(description: "no click after wheel")
    expectation.isInverted = true
    let w = try await MainActor.run {
      var p = Preferences()
      p.mouse = true
      p.side = true
      p.zoom = true
      p.trigger = .back
      p.zoomMode = .keys
      p.back = .smooth
      p.migrateMouse()
      let w = Wheel(preview: p.mouseRuntime)
      w.runRule = { _ in expectation.fulfill() }
      let ev = try XCTUnwrap(
        CGEvent(
          mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero,
          mouseButton: CGMouseButton(rawValue: 3)!))
      ev.location = CGPoint(x: -99999, y: -99999)
      ev.setIntegerValueField(.mouseEventButtonNumber, value: 3)
      XCTAssertTrue(w.handle(.otherMouseDown, ev))
      let wheel = try XCTUnwrap(
        CGEvent(
          scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0
        ))
      wheel.location = ev.location
      XCTAssertTrue(w.handle(.scrollWheel, wheel))
      XCTAssertTrue(w.handle(.otherMouseUp, ev))
      return w
    }
    await fulfillment(of: [expectation], timeout: 0.15)
    await MainActor.run { w.stop() }
  }
}

extension MouseTests {
  func testContextClickNeverReentersButtonMapping() {
    var config = MouseConfig()
    config.protect = false
    config.profiles["|"] = MouseProfile(mapping: true, actions: [
      MouseKey.slot(1): .run(.system(.context))
    ])
    let wheel = Wheel(preview: MouseRuntime(mouse: true, config: config))
    var events: [CGEventType] = []
    InputEvents.contextClick(at: .zero) { event in
      events.append(event.type)
      XCTAssertTrue(InputEvents.isSyntheticPointer(event))
      XCTAssertFalse(wheel.handle(event.type, event))
    }
    XCTAssertEqual(events, [.rightMouseDown, .rightMouseUp])
  }
  func testLegacyDisabledModifiersRemainExplicitlyDisabled() {
    var p = Preferences()
    p.accelerate = nil
    p.swap = nil
    p.bypass = nil
    p.migrateMouse()
    let rules = p.preview(MouseScope())
    XCTAssertNil(rules.accelerate)
    XCTAssertNil(rules.swap)
    XCTAssertNil(rules.bypass)
    XCTAssertEqual(p.mouseConfig?.resolved(MouseScope()).accelerate, MouseBoost.none)
  }
}

extension MouseTests {
  @MainActor func testPreviewNeverStartsLiveDeviceInspection() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = Model(smoke: true, previewDirectory: folder)
    model.page = .mouse
    model.setSettingsVisible(true)
    XCTAssertFalse(model.wheel.devices.needsHID)
    model.setSettingsVisible(false)
    model.page = .home
    XCTAssertFalse(model.wheel.devices.needsHID)
  }

  func testSuspendedMouseRejectsBothMonitoringAndInspection() {
    let devices = MouseDevices()
    XCTAssertFalse(devices.needsHID)
    devices.setPaused(true)
    devices.setMonitoring(true)
    devices.inspect(true)
    XCTAssertFalse(devices.needsHID)
    devices.setMonitoring(false)
    devices.testing = true
    devices.inspect(false)
    XCTAssertFalse(devices.testing)
    devices.setPaused(false)
    XCTAssertFalse(devices.needsHID)
  }
}
