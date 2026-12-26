import XCTest
@testable import DeskPilot

final class GPUProcessTests: XCTestCase {
  typealias Sample = GPUProcessSample

  func testCreatorAndQueueTime() throws {
    let client = try XCTUnwrap(Sample.Client(entry: 7, creator: "pid 17, App Helper, GPU"))
    XCTAssertEqual(client.name, "App Helper, GPU")
    XCTAssertEqual(client.pid, 17)
    for invalid in ["17, App", "pid 0, test", "pid 12, ", "pid 22222222222, app", "pid 4"] {
      XCTAssertNil(Sample.Client(entry: 7, creator: invalid))
    }
    XCTAssertEqual(Sample.accumulated([["accumulatedGPUTime": NSNumber(value: 30)],
                                      ["accumulatedGPUTime": NSNumber(value: 12)], ["API": 1]]), 42)
    XCTAssertNil(Sample.accumulated([["accumulatedGPUTime": -1], ["API": 2]]))
    XCTAssertNil(Sample.accumulated([["accumulatedGPUTime": UInt64.max], ["accumulatedGPUTime": UInt64(1)]]))
  }

  func testDeltasByClientThenProcess() throws {
    let first = try XCTUnwrap(Sample.Client(entry: 1, creator: "pid 1, App"))
    let next = try XCTUnwrap(Sample.Client(entry: 2, creator: "pid 1, App"))
    let closed = try XCTUnwrap(Sample.Client(entry: 3, creator: "pid 1, App"))
    let new = try XCTUnwrap(Sample.Client(entry: 4, creator: "pid 1, App"))
    let other = try XCTUnwrap(Sample.Client(entry: 5, creator: "pid 2, App"))
    let before = Sample(uptime: 1, nanoseconds: [first: 0, next: 5, closed: 8_000_000_000, other: 10])
    let after = Sample(uptime: 3, nanoseconds: [
      first: 200_000_000, next: 300_000_005, new: 9_000_000_000, other: 100_000_010])
    let rows = try XCTUnwrap(after.ranking(since: before))
    XCTAssertEqual(rows.map(\.id), [1, 2])
    XCTAssertEqual(rows.map(\.value), [25, 5])
  }

  func testUnsupportedIdleResetAndReusedIDs() throws {
    let client = try XCTUnwrap(Sample.Client(entry: 6, creator: "pid 24, A"))
    let reused = try XCTUnwrap(Sample.Client(entry: 6, creator: "pid 24, B"))
    let before = Sample(uptime: 10, nanoseconds: [client: 500])
    XCTAssertNil(before.ranking(since: before))
    XCTAssertNil(Sample(uptime: 11, nanoseconds: [:]).ranking(since: before))
    for counters: [Sample.Client: UInt64] in [[client: 500], [client: 40], [reused: 600]] {
      XCTAssertTrue(try XCTUnwrap(Sample(uptime: 11, nanoseconds: counters).ranking(since: before)).isEmpty)
    }
  }

  func testTenHighestWithStableTies() throws {
    var counters: [Sample.Client: UInt64] = [:]
    for id in 1...15 {
      let client = try XCTUnwrap(Sample.Client(entry: UInt64(id), creator: "pid \(id), Renderer"))
      counters[client] = id == 15 ? 2_000_000 : 1_000_000
    }
    let prior = Sample(uptime: 1, nanoseconds: counters.mapValues { _ in 0 })
    let rows = try XCTUnwrap(Sample(uptime: 2, nanoseconds: counters).ranking(since: prior))
    XCTAssertEqual(rows.map(\.id), [15] + Array(1...9))
  }

  func testGPUCacheExpiresAndClearsOnDismiss() {
    let feed = StatusController()
    defer { feed.stop() }
    feed.setDashboardVisible(true)
    let sample = [RankedProcess(id: 42, name: "Renderer", value: 10)]
    feed.recentGPU.store(sample, now: 10)
    XCTAssertEqual(feed.recentGPU.latest(now: 12)?.first?.id, 42)
    XCTAssertNil(feed.recentGPU.latest(now: 16))
    feed.recentGPU.store(sample)
    feed.setDashboardVisible(false)
    XCTAssertNil(feed.recentGPU.latest())
  }
}
