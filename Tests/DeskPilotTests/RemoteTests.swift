import AppKit
import SwiftUI
import XCTest

@testable import DeskPilot

final class RemoteTests: XCTestCase {
  func testWaitForWakeOnlyForLastSuccessfulRemote() {
    let id = UUID()
    var policy = RemoteReconnect(enabled: true)
    XCTAssertNil(policy.target)
    policy.preferred = id
    XCTAssertTrue(policy.waitsForWake(id))
    XCTAssertFalse(policy.waitsForWake(UUID()))
    policy.enabled = false
    XCTAssertFalse(policy.waitsForWake(id))
  }

  func testManualDisconnectSurvivesWake() {
    let id = UUID()
    var policy = RemoteReconnect(enabled: true, preferred: id)
    policy.paused = true
    policy.preferred = id
    XCTAssertNil(policy.target)
    XCTAssertFalse(policy.waitsForWake(id))
    policy.paused = false
    XCTAssertEqual(policy.target, id)
  }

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
  func testUsageAcrossNewYearAndMonday() throws {
    let suite = "DeskPilot-test-" + UUID().uuidString
    let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { storage.removePersistentDomain(forName: suite) }
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "test.sqlite3")
    let usage = RemoteUsage(storage, url: url)
    usage.setRecording(true)
    usage.flush()
    func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
      UsagePeriod.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    let today = date(2027, 1, 2)
    for day in [date(2026, 12, 27), date(2026, 12, 28), date(2027, 1, 1), today] {
      usage.press([.voice, .ok], at: day)
      usage.voice(samples: 16_000 * 30, started: day)
    }
    usage.press([], at: today)
    usage.voice(samples: 0, started: today)
    usage.flush()
    let restored = RemoteUsage(storage, url: url)
    restored.setRecording(true)
    restored.flush()
    XCTAssertEqual(restored.totals(.day, at: today).sessions, 1)
    XCTAssertEqual(restored.totals(.week, at: today).sessions, 3)
    XCTAssertEqual(restored.totals(.week, at: today).duration, "1 分 30 秒")
    XCTAssertEqual(restored.totals(.year, at: today).sessions, 2)
    XCTAssertEqual(restored.totals(.all, at: today).count, 8)
    XCTAssertEqual(restored.totals(.year, at: today).presses[RemoteKey.voice.rawValue], 2)
    XCTAssertEqual(restored.totals(.day, at: date(2027, 1, 3)), RemoteTotals())
    XCTAssertEqual(restored.totals(.week, at: date(2027, 1, 4)), RemoteTotals())
  }
  func testOverlayMigrationAndModePreferences() throws {
    var p = RemotePreferences()
    let old = try JSONEncoder().encode(p)
    XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("typingOverlay"))
    p = try JSONDecoder().decode(RemotePreferences.self, from: old)
    XCTAssertFalse(p.showVoiceOverlay)
    p.showVoiceOverlay = true
    p.typing = false
    XCTAssertTrue(p.showVoiceOverlay)
    p.showVoiceOverlay = false
    var restored = try JSONDecoder().decode(RemotePreferences.self, from: JSONEncoder().encode(p))
    XCTAssertFalse(restored.showVoiceOverlay)
    restored.typing = true
    XCTAssertTrue(restored.showVoiceOverlay)
  }
  func testVoicePanelPlacementAndResizing() {
    let large = VoicePosition(
      area: CGRect(x: -1920, y: 60, width: 1920, height: 1000), size: CGSize(width: 260, height: 60)
    )
    XCTAssertEqual(large.bounded(CGPoint(x: -2000, y: 1200)), CGPoint(x: -1920, y: 1000))
    let anchor = large.fractions(CGPoint(x: -1090, y: 530))
    XCTAssertEqual(anchor, [0.5, 0.5])
    let small = VoicePosition(area: CGRect(x: 0, y: 20, width: 800, height: 600), size: large.size)
    XCTAssertEqual(small.origin(anchor, typing: true), CGPoint(x: 270, y: 290))
    XCTAssertEqual(small.origin(nil, typing: false).y, 52)
    XCTAssertGreaterThan(small.origin(nil, typing: true).y, 52)
    XCTAssertEqual(small.origin([.nan, 1], typing: false), small.origin(nil, typing: false))
  }
  func testFirmware2671VoicePressAndNativeRepeats() {
    XCTAssertEqual(RemoteKey.report(1, [1, 0x3e, 0, 0, 0, 0, 0]), [.voice])
    XCTAssertEqual(RemoteKey.report(1, [1, 0x0c, 0, 0, 0, 0, 0]), [.voice])
    var stream = RemoteStream()
    XCTAssertTrue(stream.configure([11, 1, 0, 2, 3, 0, 120, 0, 0]))
    XCTAssertTrue(stream.begin([4, 1, 2, 1]))
    var gestures = RemoteGestures(focus: { .local(1) })
    let prefs = RemotePreferences()
    XCTAssertEqual(prefs.shortcut.code, 63)
    XCTAssertEqual(gestures.update([.voice], at: 10, app: "", prefs: prefs).map(\.action), [.dictate])
    XCTAssertEqual(stream.receive(Data(repeating: 0, count: 120)).count, 240)
    var edges = RemoteKeyEdges()
    edges.arm([96], now: 0)
    XCTAssertFalse(edges.consume(34, down: true, repeated: false, now: 0.001))
    XCTAssertTrue(edges.consume(96, down: true, repeated: false, now: 0.002))
    for i in 1...75 {
      XCTAssertTrue(edges.consume(96, down: true, repeated: true, now: Double(i) / 15))
    }
    XCTAssertTrue(edges.consume(96, down: false, repeated: false, now: 5.1))
    XCTAssertFalse(edges.consume(96, down: true, repeated: false, now: 5.2))
  }
  func testArtworkUsesReportedModelAcrossDifferentRemotes() throws {
    let a = RemoteDevice(id: UUID(), name: "小米蓝牙语音遥控器", modelNumber: "RC003")
    let b = RemoteDevice(id: UUID(), name: "MI RC", modelNumber: " rc003\u{0} ")
    XCTAssertNotEqual(a.id, b.id)
    XCTAssertTrue(a.usesRC003Artwork)
    XCTAssertTrue(b.usesRC003Artwork)
    XCTAssertEqual(a.display, b.display)
    XCTAssertFalse(RemoteDevice(id: a.id, name: a.name, modelNumber: "RC001").usesRC003Artwork)
    XCTAssertFalse(
      RemoteDevice(id: a.id, name: "Xiaomi Bluetooth Remote 2 Pro", modelNumber: "RC003A")
        .usesRC003Artwork)
    let old = RemoteDevice(id: UUID(), name: a.name)
    XCTAssertFalse(
      try JSONDecoder().decode(RemoteDevice.self, from: JSONEncoder().encode(old)).usesRC003Artwork)
  }
  private var centers: [RemoteKey: CGPoint] {
    [
      .power: CGPoint(x: 56, y: 68), .voice: CGPoint(x: 188, y: 68), .ok: CGPoint(x: 122, y: 228),
      .up: CGPoint(x: 122, y: 145), .down: CGPoint(x: 122, y: 310), .left: CGPoint(x: 38, y: 228),
      .right: CGPoint(x: 200, y: 228), .back: CGPoint(x: 69, y: 385), .home: CGPoint(x: 69, y: 481),
      .menu: CGPoint(x: 69, y: 577), .tv: CGPoint(x: 175, y: 577), .louder: CGPoint(x: 175, y: 385),
      .quieter: CGPoint(x: 175, y: 481),
    ]
  }
  func testHandsetEveryButtonHasOneMatchingHitTarget() {
    XCTAssertEqual(centers.count, RemoteKey.allCases.count)
    let rect = CGRect(x: 0, y: 0, width: 244 * 0.39, height: 390)
    for (key, point) in centers {
      let p = CGPoint(x: point.x * 0.39, y: point.y * 0.39)
      XCTAssertEqual(
        RemoteKey.allCases.filter { HandsetRegion(key: $0).path(in: rect).contains(p) }, [key])
    }
  }
  func testAppConfigurationRowsRespondAcrossTheirFullWidth() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      let ids = ["", "com.apple.Terminal", "com.apple.finder"]
      var selections = [String]()
      let binding = Binding<String>(
        get: { selections.last ?? "" }, set: { selections.append($0) })
      let host = NSHostingView(rootView: VStack(spacing: 0) {
        ForEach(ids, id: \.self) { RemoteAppRow(id: $0, selection: binding) }
      }.frame(width: 204))
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled],
        backing: .buffered, defer: false)
      window.contentView = host
      window.alphaValue = 0
      window.orderFrontRegardless()
      defer { window.orderOut(nil) }
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
      host.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      for x: CGFloat in [20, 54, 136, 198] {
        for row in [1, 2, 0] {
          let y = host.bounds.height * (CGFloat(row) + 0.5) / CGFloat(ids.count)
          let point = CGPoint(x: x, y: host.isFlipped ? y : host.bounds.height - y)
          let count = selections.count
          for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(
              NSEvent.mouseEvent(
                with: type, location: host.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
          }
          RunLoop.current.run(until: Date().addingTimeInterval(0.02))
          XCTAssertEqual(Array(selections.dropFirst(count)), [ids[row]], "Click at \(point)")
        }
      }
    }
  }

  func testMouseSelectsOnlyTheClickedHandsetKey() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      var picked = [RemoteKey]()
      let remote = RemoteDevice(id: UUID(), name: "小米蓝牙语音遥控器", modelNumber: "RC003")
      let host = NSHostingView(
        rootView: Handset(device: remote, selected: .ok, held: []) { picked.append($0) }.padding(20)
      )
      let w = NSWindow(
        contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled],
        backing: .buffered, defer: false)
      w.contentView = host
      host.layoutSubtreeIfNeeded()
      w.displayIfNeeded()
      @MainActor func click(_ p: CGPoint) throws {
        let pos = CGPoint(
          x: host.bounds.midX + (p.x - 122) * 0.39,
          y: host.bounds.midY + (p.y - 500) * 0.39 * (host.isFlipped ? 1 : -1))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try XCTUnwrap(
            NSEvent.mouseEvent(
              with: type, location: host.convert(pos, to: nil),
              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: w.windowNumber,
              context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
          let target = try XCTUnwrap(host.hitTest(host.convert(pos, to: host.superview)))
          if type == .leftMouseDown {
            target.mouseDown(with: event)
          } else {
            target.mouseUp(with: event)
          }
        }
      }
      for key in RemoteKey.allCases {
        picked.removeAll()
        try click(try XCTUnwrap(centers[key]))
        XCTAssertEqual(picked, [key], key.rawValue)
      }
      picked.removeAll()
      try click(CGPoint(x: 122, y: 772))
      XCTAssertTrue(picked.isEmpty)
    }
  }
  func testNativeKeyCodesForInterceptedAndUnmappedButtons() {
    for (usage, key) in RemoteKey.usages {
      XCTAssertNotNil(RemoteNativeKey.code(usage, intercept: true))
      XCTAssertEqual(RemoteNativeKey.code(usage, intercept: false) != nil, key == .voice)
    }
    XCTAssertNil(RemoteNativeKey.code(0x04, intercept: true))
    XCTAssertNil(RemoteNativeKey.media(0x0002_0a00))
  }
  func testVolumeTestSuppressesOnlyMatchingPressRepeatAndRelease() throws {
    for (usage, media) in [(UInt8(0x80), 0), (UInt8(0x81), 1)] {
      var edges = RemoteKeyEdges()
      let code = try XCTUnwrap(RemoteNativeKey.code(usage, intercept: true))
      edges.arm([code], now: 0)
      func handle(_ id: Int, _ flags: Int, _ time: Double) throws -> Bool {
        let event = try XCTUnwrap(RemoteNativeKey.media((id << 16) | flags))
        return edges.consume(event.code, down: event.down, repeated: event.repeated, now: time)
      }
      XCTAssertFalse(try handle(1 - media, 0xa00, 0.002))
      XCTAssertTrue(try handle(media, 0xa00, 0.004))
      XCTAssertTrue(try handle(media, 0xa01, 1))
      XCTAssertTrue(try handle(media, 0xb00, 1.1))
      XCTAssertFalse(try handle(media, 0xa00, 1.2))
    }
  }
  func testOrderRecoveryOnlyForActiveInputMethodAheadOfRemoteTap() {
    var order = RemoteTapOrder()
    var ours = CGEventTapInformation()
    ours.tapPoint = .cghidEventTap
    ours.options = .defaultTap
    ours.enabled = true
    ours.tappingProcess = 10
    ours.eventsOfInterest = RemoteKeyFilter.mask
    ours.eventTapID = 1
    var ime = ours
    ime.eventTapID = 2
    ime.tappingProcess = 11
    ime.eventsOfInterest = 0x2001c0a
    func candidate(_ list: [CGEventTapInformation], at time: Double = 10) -> UInt32? {
      order.candidate(list, owner: 10, mask: RemoteKeyFilter.mask, now: time) { $0 == 11 }
    }
    XCTAssertNil(candidate([ours, ime]))
    XCTAssertNil(candidate([ime]))
    var other = ime
    other.tappingProcess = 12
    XCTAssertNil(candidate([other, ours]))
    other = ime
    other.enabled = false
    XCTAssertNil(candidate([other, ours]))
    other = ime
    other.options = .listenOnly
    XCTAssertNil(candidate([other, ours]))
    other = ime
    other.tapPoint = .cgSessionEventTap
    XCTAssertNil(candidate([other, ours]))
    other = ime
    other.eventsOfInterest = 1 << CGEventType.flagsChanged.rawValue
    XCTAssertNil(candidate([other, ours]))
    other = ime
    other.processBeingTapped = 23
    XCTAssertNil(candidate([other, ours]))

    XCTAssertEqual(candidate([ime, ours]), 2)
    // A failed installation leaves the same repair eligible for a retry.
    XCTAssertEqual(candidate([ime, ours]), 2)
    order.didRepair(2, now: 10)
    XCTAssertNil(candidate([ime, ours], at: 12))
    ime.eventTapID = 3
    XCTAssertNil(candidate([ime, ours], at: 10.5))
    XCTAssertEqual(candidate([ime, ours], at: 12), 3)
    XCTAssertNil(candidate([ours, ime], at: 12))
  }

  func testLateRemoteKeyboardServiceAndReconnection() {
    let filter = RemoteKeyFilter()
    filter.updateSenders([10, 11])
    XCTAssertFalse(filter.isRemoteSender(12))
    filter.updateSenders([10, 11, 12])
    XCTAssertTrue(filter.isRemoteSender(12))
    XCTAssertFalse(filter.isRemoteSender(20))
    filter.updateSenders([30, 31])
    XCTAssertFalse(filter.isRemoteSender(12))
    XCTAssertTrue(filter.isRemoteSender(31))
    filter.stop()
    XCTAssertFalse(filter.isRemoteSender(31))
  }

  func testVoiceSenderFiltersFirstEventBeforeHIDAndPreservesPhysicalKeyboard() {
    for code: Int64 in [96, 34] {
      var edges = RemoteKeyEdges()
      XCTAssertTrue(edges.consume(code, down: true, repeated: false, now: 0, fromRemote: true))
      edges.arm([code], now: 0.01, heldVoice: code)
      for repeatKey in [false, true] {
        XCTAssertFalse(
          edges.consume(code, down: true, repeated: repeatKey, now: 0.02, fromRemote: false))
      }
      XCTAssertFalse(
        edges.consume(code, down: false, repeated: false, now: 0.03, fromRemote: false))
      XCTAssertTrue(edges.consume(code, down: true, repeated: true, now: 2))
      XCTAssertTrue(edges.consume(code, down: true, repeated: true, now: 3, fromRemote: true))
      edges.arm([], now: 4)
      XCTAssertTrue(edges.consume(code, down: false, repeated: false, now: 4.01, fromRemote: true))
      XCTAssertFalse(edges.consume(code, down: true, repeated: true, now: 4.1))
      XCTAssertFalse(edges.consume(code, down: true, repeated: false, now: 4.2))
      XCTAssertFalse(edges.consume(36, down: true, repeated: false, now: 4.3, fromRemote: true))
    }
  }

  func testVoiceReportAfterNativeKeyDownFiltersOnlyMatchingRepeats() {
    for code: Int64 in [96, 34] {
      var edges = RemoteKeyEdges()
      XCTAssertFalse(edges.consume(code, down: true, repeated: false, now: 0))
      edges.arm([code], now: 0.01, heldVoice: code)
      edges.arm([], now: 0.02, heldVoice: code)
      XCTAssertFalse(edges.consume(36, down: true, repeated: true, now: 0.4))
      XCTAssertTrue(edges.consume(code, down: true, repeated: true, now: 0.5))
      edges.arm([], now: 1)
      XCTAssertFalse(edges.consume(code, down: true, repeated: true, now: 1.01))
      // The original key-down passed through, so its key-up must too.
      XCTAssertFalse(edges.consume(code, down: false, repeated: false, now: 1.02))
    }
  }

  func testVoiceReleaseAndFreshKeyboardPressClearRepeatFallback() {
    var edges = RemoteKeyEdges()
    edges.arm([34], now: 0, heldVoice: 34)
    edges.arm([], now: 0.05)
    XCTAssertFalse(edges.consume(34, down: true, repeated: false, now: 0.06))
    edges.arm([96], now: 1, heldVoice: 96)
    XCTAssertFalse(edges.consume(96, down: true, repeated: false, now: 1.4))
    XCTAssertFalse(edges.consume(96, down: true, repeated: true, now: 1.7))
  }

  func testVoiceDrainCoversQueuedAudioAndStaysBounded() {
    XCTAssertEqual(VoiceOutput.drainTimeout(samples: 0), 0.32, accuracy: 0.001)
    XCTAssertEqual(VoiceOutput.drainTimeout(samples: 8000), 0.62, accuracy: 0.001)
    XCTAssertEqual(VoiceOutput.drainTimeout(samples: 16000), 0.62, accuracy: 0.001)
  }

  func testVoiceShortcutWaitsForSelectedInputSource() {
    let activation = VoiceActivation(target: "wetype", deadline: 1.35)
    XCTAssertEqual(activation.decision(current: "abc", now: 1.055), .wait)
    XCTAssertEqual(activation.decision(current: nil, now: 1.08), .wait)
    XCTAssertEqual(activation.decision(current: "wetype", now: 1.12), .send)
    XCTAssertEqual(activation.decision(current: "abc", now: 1.35), .expired)
    let manual = VoiceActivation(target: nil, deadline: 1.35)
    XCTAssertEqual(manual.decision(current: "abc", now: 1.055), .send)
  }

  func testRemoteFilterLeavesUnrelatedKeysAlone() {
    var edges = RemoteKeyEdges()
    XCTAssertFalse(edges.consume(96, down: true, repeated: false, now: 0))
    edges.arm([34], now: 1)
    XCTAssertFalse(edges.consume(34, down: true, repeated: false, now: 1.5))
    edges.arm([34], now: 2)
    XCTAssertTrue(edges.consume(34, down: true, repeated: false, now: 2.01))
    // A missing release cannot suppress a new physical press.
    XCTAssertFalse(edges.consume(34, down: true, repeated: false, now: 3))
    XCTAssertFalse(edges.consume(34, down: false, repeated: false, now: 3.1))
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
    var g = RemoteGestures(focus: { .local(1) })
    let p = RemotePreferences()
    XCTAssertTrue(d.configure([11, 1, 0, 2, 3, 0, 120]))
    for i in 0..<100 {
      let t = Double(i) * 100
      XCTAssertEqual(g.update([.voice], at: t, app: "", prefs: p).map(\.action), [.dictate])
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
  func testBackDeletesOnceInSharedModeAndRespectsOverrides() throws {
    let app = "com.apple.TextEdit"
    var p = RemotePreferences()
    let report = try XCTUnwrap(RemoteKey.report(1, [1, 0xf1, 0, 0, 0, 0, 0]))
    let keys = report.filter { p.bindings.handlesShared($0, app: app) }
    XCTAssertEqual(keys, [.back])
    XCTAssertFalse(p.bindings.handlesShared(.left, app: app))
    var gesture = RemoteGestures(focus: { .local(1) })
    let backspace = KeyPlan(.key(Combo(51, 0)), twice: .system(.clearInput))
    XCTAssertTrue(gesture.update(keys, at: 0, app: app, prefs: p).isEmpty)
    XCTAssertTrue(gesture.update(keys, at: 2000, app: app, prefs: p).isEmpty)
    XCTAssertTrue(gesture.update([], at: 2100, app: app, prefs: p).isEmpty)
    XCTAssertTrue(gesture.advance(2349, p).isEmpty)
    XCTAssertEqual(gesture.advance(2350, p).map(\.action), [backspace.tap])
    XCTAssertNil(gesture.next)

    let escape = KeyPlan(.key(Combo(53, 0)))
    p.change(.back, app: "", plan: escape)
    p.change(.back, app: app, plan: KeyPlan())
    XCTAssertTrue(p.mapping(.back, app: app).disabled)
    p.change(.back, app: app, plan: nil)
    XCTAssertEqual(p.mapping(.back, app: app), escape)
    p.change(.back, app: "", plan: nil)
    XCTAssertEqual(p.mapping(.back, app: app), backspace)
  }
  func testDoubleBackClearsOnceAndWorksOnOtherKeys() throws {
    var p = RemotePreferences()
    let clear = RemoteAction.system(.clearInput)
    XCTAssertFalse(clear.repeatable)
    for key in RemoteKey.allCases {
      if key != .back { p.change(key, app: "", plan: RemoteKey.back.defaults) }
      var g = RemoteGestures(focus: { .local(1) })
      XCTAssertTrue(g.update([key], at: 0, app: "", prefs: p).isEmpty)
      XCTAssertTrue(g.update([], at: 30, app: "", prefs: p).isEmpty)
      XCTAssertEqual(g.update([key], at: 110, app: "", prefs: p).map(\.action), [clear])
      XCTAssertTrue(g.update([], at: 160, app: "", prefs: p).isEmpty)
      XCTAssertTrue(g.advance(999, p).isEmpty)
      XCTAssertNil(g.next)
    }
    XCTAssertTrue(p.valid)
    let saved = try JSONDecoder().decode(RemotePreferences.self, from: JSONEncoder().encode(p))
    XCTAssertEqual(saved.mapping(.menu, app: "").twice, clear)
  }
  func testSwitchingAppsCancelsDelayedTextActions() {
    var g = RemoteGestures(focus: { .local(1) })
    let p = RemotePreferences()
    _ = g.update([.back], at: 0, app: "A", prefs: p)
    _ = g.update([], at: 30, app: "A", prefs: p)
    g.cancelTargetedGestures()
    XCTAssertNil(g.next)
    XCTAssertTrue(g.update([.back], at: 60, app: "B", prefs: p).isEmpty)
    g.cancelTargetedGestures()
    XCTAssertTrue(g.update([], at: 80, app: "C", prefs: p).isEmpty)
    XCTAssertNil(g.next)
  }
  func testClearReplacesAllTextIncludingEmojiWithoutChangingReadOnlyEditors() async {
    await MainActor.run {
      _ = NSApplication.shared
      let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
      let text = "今天🌤️\n第二行，测试 123"
      editor.string = text
      editor.setSelectedRange(NSRange(location: 1, length: 1))
      editor.isEditable = false
      XCTAssertFalse(EditableText.clearEditor(editor))
      XCTAssertEqual(editor.string, text)
      editor.isEditable = true
      XCTAssertTrue(EditableText.clearEditor(editor))
      XCTAssertTrue(editor.string.isEmpty)
    }
  }
  func testClearRequiresEditableText() {
    XCTAssertTrue(
      EditableText.accepts(role: kAXTextAreaRole, subrole: nil, enabled: true, writable: true))
    XCTAssertFalse(
      EditableText.accepts(
        role: kAXTextFieldRole, subrole: kAXSecureTextFieldSubrole, enabled: true, writable: true))
    XCTAssertFalse(
      EditableText.accepts(role: kAXListRole, subrole: nil, enabled: true, writable: true))
    XCTAssertFalse(
      EditableText.accepts(role: kAXTextAreaRole, subrole: nil, enabled: true, writable: false))
    XCTAssertFalse(
      EditableText.accepts(role: kAXTextFieldRole, subrole: nil, enabled: false, writable: true))
  }
  func testRepeatsAndRelease() {
    var g = RemoteGestures(focus: { .local(1) })
    let p = RemotePreferences()
    XCTAssertEqual(g.update([.up], at: 0, app: "", prefs: p).map(\.action), [.key(Combo(126, 0))])
    XCTAssertTrue(g.advance(349, p).isEmpty)
    XCTAssertEqual(g.advance(350, p).map(\.action), [.key(Combo(126, 0))])
    XCTAssertEqual(g.next, 430)
    XCTAssertTrue(g.update([], at: 429, app: "", prefs: p).isEmpty)
    XCTAssertNil(g.next)
    for i in 1...1000 {
      let t = Double(i) * 500
      XCTAssertEqual(g.update([.louder], at: t, app: "", prefs: p).map(\.action), [.system(.louder)])
      XCTAssertTrue(g.update([], at: t + 45, app: "", prefs: p).isEmpty)
      XCTAssertNil(g.next)
    }
  }
  func testDoubleAndLongPress() {
    var p = RemotePreferences()
    var g = RemoteGestures(focus: { .local(1) })
    p.global[RemoteKey.ok.rawValue] = KeyPlan(
      .system(.play), twice: .system(.next), hold: .system(.mute))
    func event(_ down: Bool, _ t: Double) -> [RemoteAction] {
      g.update(down ? [.ok] : [], at: t, app: "", prefs: p).map(\.action)
    }
    XCTAssertTrue(event(true, 0).isEmpty)
    XCTAssertTrue(event(false, 60).isEmpty)
    XCTAssertEqual(event(true, 180), [.system(.next)])
    XCTAssertTrue(event(false, 200).isEmpty)
    XCTAssertNil(g.next)
    XCTAssertTrue(event(true, 300).isEmpty)
    XCTAssertEqual(g.advance(750, p).map(\.action), [.system(.mute)])
    XCTAssertTrue(event(false, 800).isEmpty)
    XCTAssertTrue(event(true, 900).isEmpty)
    XCTAssertTrue(event(false, 950).isEmpty)
    XCTAssertEqual(g.advance(1200, p).map(\.action), [.system(.play)])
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
    XCTAssertTrue(p.restorable)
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

extension RemoteTests {
  func testFocusIsRecheckedAtRemoteDispatch() throws {
    let close = RemoteAction.key(Combo(13, Combo.cmd))
    var prefs = RemotePreferences()
    prefs.change(.ok, app: "A", plan: KeyPlan(hold: close))
    var g = RemoteGestures(focus: { .local(4) })
    _ = g.update([.ok], at: 0, app: "A", prefs: prefs)
    let pending = try XCTUnwrap(g.advance(800, prefs).first)
    XCTAssertNil(pending.resolve { .local(5) })
    XCTAssertNil(pending.resolve { nil })
    XCTAssertEqual(pending.resolve { .local(4) }, close)
    let volume = try XCTUnwrap(g.update([.louder], at: 1000, app: "A", prefs: prefs).first)
    XCTAssertEqual(volume.resolve { nil }, .system(.louder))
  }

  func testDelayedRemoteActionsStayWithOriginalWindow() {
    var destination: RemoteGestures.Focus? = .local(1)
    let close = RemoteAction.key(Combo(13, Combo.cmd))
    var prefs = RemotePreferences()
    prefs.change(.back, app: "A", plan: KeyPlan(close, twice: .key(Combo(3, Combo.cmd))))
    prefs.change(.ok, app: "A", plan: KeyPlan(hold: close))
    var g = RemoteGestures(focus: { destination })
    _ = g.update([.back], at: 0, app: "A", prefs: prefs)
    _ = g.update([], at: 10, app: "A", prefs: prefs)
    g.cancelTargetedGestures()
    XCTAssertTrue(g.advance(500, prefs).isEmpty)
    _ = g.update([.ok], at: 600, app: "A", prefs: prefs)
    destination = .local(2)
    XCTAssertTrue(g.advance(1200, prefs).isEmpty)
    XCTAssertTrue(g.update([], at: 1210, app: "A", prefs: prefs).isEmpty)
    _ = g.update([.back], at: 1300, app: "A", prefs: prefs)
    _ = g.update([], at: 1310, app: "A", prefs: prefs)
    destination = .local(3)
    XCTAssertTrue(g.update([.back], at: 1320, app: "A", prefs: prefs).isEmpty)
    _ = g.update([], at: 1330, app: "A", prefs: prefs)
    XCTAssertEqual(g.advance(1700, prefs).map(\.action), [close])
    _ = g.update([.up], at: 1800, app: "A", prefs: prefs)
    destination = nil
    XCTAssertTrue(g.advance(2300, prefs).isEmpty)
    XCTAssertNil(g.next)
    _ = g.update([.louder], at: 2400, app: "A", prefs: prefs)
    g.cancelTargetedGestures()
    XCTAssertEqual(g.advance(2900, prefs).map(\.action), [.system(.louder)])
  }
}

extension RemoteTests {
  func testUsageIsOptInAndDoesNotRecordAcrossDisable() throws {
    let suite = "DeskPilot-private-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let folder = FileManager.default.temporaryDirectory.appending(path: suite)
    let url = folder.appending(path: "remote.db")
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: folder)
    }
    let usage = RemoteUsage(defaults, url: url)
    XCTAssertFalse(RemotePreferences().recordUsage)
    usage.press([.ok])
    usage.voice(samples: 1, started: Date())
    usage.flush()
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    usage.setRecording(true)
    usage.press([.ok])
    usage.setRecording(false)
    usage.press([.ok])
    usage.voice(samples: 1, started: Date())
    usage.setRecording(true)
    usage.press([.voice])
    usage.flush()
    let saved = usage.totals(.all, at: Date())
    XCTAssertEqual(saved.count, 2)
    XCTAssertEqual(saved.samples, 0)
    let memory = RemoteUsage(nil, url: folder.appending(path: "preview.db"))
    memory.setRecording(true)
    memory.press([.voice])
    memory.flush()
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "preview.db").path))
  }
}
