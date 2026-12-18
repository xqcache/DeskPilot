import XCTest

@testable import DeskPilot

final class RemoteTests: XCTestCase {
  func testOnlyKnownNamesAndXiaomiKeyboardReports() {
    for n in ["MI RC", "Xiaomi Bluetooth Remote 2", "Xiaomi Bluetooth Remote 2 Pro", "小米蓝牙语音遥控器"] {
      XCTAssertTrue(RemoteDevice.matches(n))
    }
    XCTAssertFalse(RemoteDevice.matches("Xiaomi Bluetooth Mouse"))
    XCTAssertNil(RemoteKey.report(2, [0x3e, 0, 0, 0, 0, 0]))
    XCTAssertNil(RemoteKey.report(1, [1]))
    XCTAssertNil(RemoteKey.report(1, [1, 1, 1, 1, 1, 1]))
    XCTAssertEqual(RemoteKey.report(1, [1, 0x52, 0x80, 0, 0, 0, 0]), [.up, .louder])
    XCTAssertEqual(RemoteKey.report(1, [0, 0, 0x3e, 0, 0, 0, 0, 0]), [.voice])
    XCTAssertEqual(RemoteKey.report(1, [0, 0, 0, 0, 0, 0]), [])
    XCTAssertEqual(Set(RemoteKey.usages.values), Set(RemoteKey.allCases))
  }
  func testPacketBoundariesAndSync() {
    var d = RemoteStream()
    XCTAssertFalse(d.configure([11, 1, 0, 1, 3, 0, 120]))
    XCTAssertFalse(d.configure([11, 1, 0, 2, 3, 255, 255]))
    XCTAssertTrue(d.configure([11, 1, 0, 2, 3, 0, 2]))
    XCTAssertFalse(d.begin([4, 1, 1, 35]))
    XCTAssertTrue(d.begin([4, 1, 2, 35]))
    XCTAssertTrue(d.receive(Data([0x17])).isEmpty)
    XCTAssertEqual(d.receive(Data([0x00])).map { Int($0 * 32768) }, [1, 12, 14, 15])
    d.synchronize([10, 0, 0, 0, 0xff, 0xff, 0])
    XCTAssertEqual(d.receive(Data([0, 0])).first, -1 / Float(32768))
    d.finish()
    XCTAssertTrue(d.receive(Data([1, 2, 3])).isEmpty)
  }
  func testOneHundredVoiceSessions() {
    var d = RemoteStream()
    var g = RemoteGestures()
    let p = RemotePreferences()
    XCTAssertTrue(d.configure([11, 1, 0, 2, 3, 0, 120]))
    for i in 0..<100 {
      let t = Double(i) * 100
      XCTAssertEqual(g.update([.voice], at: t, app: "", prefs: p), [.dictate])
      XCTAssertTrue(g.speaking)
      XCTAssertTrue(g.update([.voice], at: t + 10, app: "", prefs: p).isEmpty)
      XCTAssertTrue(d.begin([4, 1, 2, UInt8(i)]))
      XCTAssertTrue(d.receive(Data(repeating: 255, count: 60)).isEmpty)
      let pcm = d.receive(Data(repeating: 255, count: 181))
      XCTAssertEqual(pcm.count, 480)
      XCTAssertTrue(pcm.allSatisfy { (-1...1).contains($0) })
      d.finish()
      XCTAssertTrue(g.update([], at: t + 45, app: "", prefs: p).isEmpty)
      XCTAssertFalse(g.speaking)
      XCTAssertNil(g.next)
    }
  }
  func testRepeatsAndRelease() {
    var g = RemoteGestures()
    let p = RemotePreferences()
    XCTAssertEqual(g.update([.up], at: 0, app: "", prefs: p), [.key(Combo(126, 0))])
    XCTAssertTrue(g.advance(349, p).isEmpty)
    XCTAssertEqual(g.advance(350, p), [.key(Combo(126, 0))])
    XCTAssertEqual(g.next, 430)
    XCTAssertTrue(g.update([], at: 429, app: "", prefs: p).isEmpty)
    XCTAssertNil(g.next)
    for i in 1...1000 {
      let t = Double(i) * 500
      XCTAssertEqual(g.update([.louder], at: t, app: "", prefs: p), [.system(.louder)])
      XCTAssertTrue(g.update([], at: t + 45, app: "", prefs: p).isEmpty)
      XCTAssertNil(g.next)
    }
  }
  func testDoubleAndLongPress() {
    var p = RemotePreferences()
    var g = RemoteGestures()
    p.global[RemoteKey.ok.rawValue] = KeyPlan(
      .system(.play), twice: .system(.next), hold: .system(.mute))
    func event(_ down: Bool, _ t: Double) -> [RemoteAction] {
      g.update(down ? [.ok] : [], at: t, app: "", prefs: p)
    }
    XCTAssertTrue(event(true, 0).isEmpty)
    XCTAssertTrue(event(false, 60).isEmpty)
    XCTAssertEqual(event(true, 180), [.system(.next)])
    XCTAssertTrue(event(false, 200).isEmpty)
    XCTAssertNil(g.next)
    XCTAssertTrue(event(true, 300).isEmpty)
    XCTAssertEqual(g.advance(750, p), [.system(.mute)])
    XCTAssertTrue(event(false, 800).isEmpty)
    XCTAssertTrue(event(true, 900).isEmpty)
    XCTAssertTrue(event(false, 950).isEmpty)
    XCTAssertEqual(g.advance(1200, p), [.system(.play)])
  }
  func testScopesAndBackups() throws {
    let old = try JSONEncoder().encode(Preferences())
    XCTAssertNil(try JSONDecoder().decode(Preferences.self, from: old).remote)
    var p = RemotePreferences()
    XCTAssertTrue(p.valid)
    p.change(.up, app: "", plan: KeyPlan(.system(.mute)))
    XCTAssertEqual(p.mapping(.up, app: "example").tap, .system(.mute))
    p.change(.up, app: "example", plan: KeyPlan())
    XCTAssertTrue(p.mapping(.up, app: "example").disabled)
    XCTAssertEqual(p.mapping(.up, app: "other").tap, .system(.mute))
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    archive.prefs.remote = p
    let data = try JSONEncoder().encode(archive)
    let restored = try JSONDecoder().decode(Archive.self, from: data)
    XCTAssertEqual(restored.prefs.remote, p)
    try restored.validate()
    archive.prefs.remote?.intervalMS = 0
    XCTAssertThrowsError(try archive.validate())
    p.change(.up, app: "example", plan: nil)
    XCTAssertEqual(p.mapping(.up, app: "example").tap, .system(.mute))
    XCTAssertFalse(KeyPlan(.system(.sleep), repeatTap: true).valid)
    XCTAssertFalse(KeyPlan(.key(Combo(200, 0))).valid)
  }
  func testNoFallbackForMissingSelectedMic() {
    let own = LoopDevice(id: LoopDevice.own, name: "DeskPilot Mic", device: 7)
    let other = LoopDevice(id: "MiRemoteV2ch_UID", name: "MiRemoteV 2ch", device: 5)
    XCTAssertEqual(LoopDevice.selected("", in: [other, own]), own)
    XCTAssertNil(LoopDevice.selected(own.id, in: [other]))
    XCTAssertNil(LoopDevice.selected("", in: []))
  }

  func testMissingScriptDoesNotDisableOtherMappings() {
    var p = RemotePreferences()
    let missing = Rule(
      name: "脚本", kind: .shell, fromFile: true, file: "/nonexistent/DeskPilot/test.sh")
    p.change(.ok, app: "", plan: KeyPlan(.rule(missing)))
    XCTAssertTrue(p.valid)
    XCTAssertFalse(p.restorable)
    XCTAssertEqual(p.mapping(.up, app: "").tap, .key(Combo(126, 0)))
    p.change(.ok, app: "", plan: KeyPlan(hold: .dictate))
    XCTAssertFalse(p.valid)
  }

  func testShortcutReleaseOnInterruptionAndReplacement() {
    var events = [String]()
    var shortcut = VoiceShortcut(send: { key, down in
      events.append(key.label + (down ? "+" : "-"))
    })
    let fn = Combo(63, 0)
    shortcut.press(fn)
    shortcut.press(fn)
    shortcut.press(Combo(49, Combo.ctrl))
    shortcut.release()
    shortcut.release()
    XCTAssertNil(shortcut.held)
    XCTAssertEqual(events, ["fn+", "fn-", "⌃空格+", "⌃空格-"])
  }
  func testModelNumbersNeverGuessedForGenericName() {
    let id = UUID()
    XCTAssertEqual(RemoteDevice(id: id, name: "RC001").display, "小米蓝牙遥控器 2")
    XCTAssertEqual(RemoteDevice(id: id, name: "Xiaomi Bluetooth Remote 2 Pro").model, "RC003")
    XCTAssertNil(RemoteDevice(id: id, name: "小米蓝牙语音遥控器").model)
  }

  func testLegacyProfileAndNamedProfilesRoundTrip() throws {
    var initial = RemotePreferences()
    initial.change(.ok, app: "", plan: KeyPlan(.system(.play)))
    initial.change(.ok, app: "example", plan: KeyPlan(.system(.next)))
    let data = try JSONEncoder().encode(initial)
    let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(fields["profiles"])
    XCTAssertNil(fields["selectedProfileID"])
    var p = try JSONDecoder().decode(RemotePreferences.self, from: data)
    XCTAssertEqual(p.profileName, "全局默认")
    XCTAssertTrue(p.addProfile("  演示  "))
    XCTAssertEqual(p.profileName, "演示")
    XCTAssertEqual(p.mapping(.ok, app: "example"), RemoteKey.ok.defaults)
    let presentation = try XCTUnwrap(p.selectedProfileID)
    p.change(.ok, app: "", plan: KeyPlan(.key(Combo(49, 0))))
    XCTAssertTrue(p.addProfile("影音"))
    p.change(.ok, app: "", plan: KeyPlan(.system(.mute)))
    p.change(.ok, app: "example", plan: KeyPlan(.system(.previous)))
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    archive.prefs.remote = p
    let restored = try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(archive))
    try restored.validate()
    var decoded = try XCTUnwrap(restored.prefs.remote)
    XCTAssertEqual(decoded, p)
    XCTAssertEqual(decoded.profileName, "影音")
    XCTAssertEqual(decoded.mapping(.ok, app: "example").tap, .system(.previous))
    XCTAssertEqual(decoded.mapping(.ok, app: "other").tap, .system(.mute))
    decoded.selectProfile(presentation)
    XCTAssertEqual(decoded.mapping(.ok, app: "example").tap, .key(Combo(49, 0)))
    decoded.selectProfile(nil)
    XCTAssertEqual(decoded.bindings, initial.bindings)
  }

  func testCopyRenameResetAndDeleteAreIsolated() throws {
    var p = RemotePreferences()
    p.change(.up, app: "", plan: KeyPlan(.system(.next)))
    p.change(.ok, app: "player", plan: KeyPlan(.system(.play)))
    let initial = p
    XCTAssertTrue(p.addProfile("电影", copying: true))
    let film = try XCTUnwrap(p.selectedProfileID)
    XCTAssertEqual(p.bindings, initial.bindings)
    p.change(.up, app: "", plan: KeyPlan(.system(.previous)))
    p.change(.ok, app: "player", plan: KeyPlan())
    XCTAssertTrue(p.addProfile("副本", copying: true))
    let copy = try XCTUnwrap(p.selectedProfileID)
    XCTAssertNotEqual(copy, film)
    XCTAssertTrue(p.renameProfile("阅读"))
    XCTAssertEqual(p.selectedProfileID, copy)
    p.bindings = RemoteBindings()
    p.selectProfile(film)
    XCTAssertEqual(p.mapping(.up, app: "").tap, .system(.previous))
    XCTAssertTrue(p.mapping(.ok, app: "player").disabled)
    p.deleteProfile()
    XCTAssertNil(p.selectedProfileID)
    XCTAssertEqual(p.bindings, initial.bindings)
    p.selectProfile(film)
    XCTAssertNil(p.selectedProfileID)
    p.selectProfile(copy)
    XCTAssertEqual(p.profileName, "阅读")
    XCTAssertEqual(p.bindings, RemoteBindings())
    p.deleteProfile()
    p.deleteProfile()
    XCTAssertEqual(p, initial)
  }

  func testProfileNamesAndInactiveMappingValidation() throws {
    var p = RemotePreferences()
    XCTAssertFalse(p.renameProfile("替换默认"))
    for name in ["  ", "全局默认", "a\nb", String(repeating: "a", count: 41)] {
      XCTAssertFalse(p.addProfile(name))
    }
    XCTAssertTrue(p.addProfile("Demo"))
    XCTAssertFalse(p.addProfile(" demo "))
    XCTAssertFalse(p.addProfile("Ｄｅｍｏ"))
    XCTAssertTrue(p.addProfile("音乐"))
    XCTAssertFalse(p.renameProfile("DEMO"))
    p.change(.up, app: "", plan: KeyPlan(hold: .dictate))
    p.selectProfile(nil)
    XCTAssertFalse(p.valid)
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    archive.prefs.remote = p
    XCTAssertThrowsError(try archive.validate())
  }

  func testMalformedProfileSelectionCannotBeImported() throws {
    var p = RemotePreferences()
    p.addProfile("阅读")
    var fields = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
    fields["selectedProfileID"] = UUID().uuidString
    let invalid = try JSONDecoder().decode(
      RemotePreferences.self, from: JSONSerialization.data(withJSONObject: fields))
    XCTAssertFalse(invalid.restorable)
    fields.removeValue(forKey: "selectedProfileID")
    let items = try XCTUnwrap(fields["profiles"] as? [[String: Any]])
    fields["profiles"] = items + items
    let duplicate = try JSONDecoder().decode(
      RemotePreferences.self, from: JSONSerialization.data(withJSONObject: fields))
    XCTAssertFalse(duplicate.valid)
  }
}
