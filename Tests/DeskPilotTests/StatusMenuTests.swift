import AppKit
import XCTest

@testable import DeskPilot

final class StatusMenuTests: XCTestCase {
  func testPrimaryAndSecondaryClicks() async {
    await MainActor.run {
      XCTAssertFalse(Pilot.isContextClick(.leftMouseUp, flags: []))
      XCTAssertFalse(Pilot.isContextClick(.leftMouseUp, flags: .command))
      XCTAssertTrue(Pilot.isContextClick(.rightMouseUp, flags: []))
      XCTAssertTrue(Pilot.isContextClick(.leftMouseUp, flags: .control))
    }
  }

  func testMenuActions() async throws {
    try await MainActor.run {
      let app = NSApplication.shared
      let pilot = Pilot()
      let menu = pilot.statusMenu()
      XCTAssertEqual(menu.items.map(\.title), ["重启 DeskPilot", "退出 DeskPilot"])
      let restart = try XCTUnwrap(menu.item(at: 0))
      let quit = try XCTUnwrap(menu.item(at: 1))
      XCTAssertTrue(restart.target === pilot)
      XCTAssertEqual(restart.action, #selector(Pilot.restartDeskPilot))
      XCTAssertTrue(quit.target === app)
      XCTAssertEqual(quit.action, #selector(NSApplication.terminate(_:)))
    }
  }

  func testRestartWaitsForExitAndPreservesBundlePath() throws {
    let old = Process()
    old.executableURL = URL(fileURLWithPath: "/bin/sleep")
    old.arguments = ["10"]
    try old.run()
    defer { if old.isRunning { old.terminate() } }
    let path = "/tmp/Desk Pilot's $HOME.app"
    let helper = Pilot.relaunchProcess(
      waitingFor: old.processIdentifier, bundle: URL(fileURLWithPath: path))
    var arguments = try XCTUnwrap(helper.arguments)
    XCTAssertEqual(Array(arguments.suffix(2)), ["/usr/bin/open", path])
    // Exercise the actual waiting logic without launching an app in the test runner.
    arguments[arguments.count - 2] = "/bin/echo"
    helper.arguments = arguments
    let pipe = Pipe()
    helper.standardOutput = pipe
    try helper.run()
    defer { if helper.isRunning { helper.terminate() } }
    Thread.sleep(forTimeInterval: 0.2)
    XCTAssertTrue(helper.isRunning)
    old.terminate()
    old.waitUntilExit()
    helper.waitUntilExit()
    XCTAssertEqual(helper.terminationStatus, 0)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    XCTAssertEqual(String(decoding: data, as: UTF8.self), path + "\n")
  }
}
