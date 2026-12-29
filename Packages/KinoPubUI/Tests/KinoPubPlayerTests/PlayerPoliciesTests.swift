import XCTest
@testable import KinoPubPlayer

final class PlayerGestureTests: XCTestCase {
  func testZones() {
    XCTAssertEqual(PlayerGestureLayout.zone(x: 10, width: 300), .back)
    XCTAssertEqual(PlayerGestureLayout.zone(x: 150, width: 300), .center)
    XCTAssertEqual(PlayerGestureLayout.zone(x: 290, width: 300), .forward)
    XCTAssertEqual(PlayerGestureLayout.zone(x: 1, width: 0), .center)
  }

  func testAccumulatorBuildsUpAndResets() {
    var acc = SeekAccumulator()
    let t = Date(timeIntervalSince1970: 100)
    XCTAssertEqual(acc.register(.forward, now: t), 10)
    XCTAssertEqual(acc.register(.forward, now: t.addingTimeInterval(0.5)), 20)
    XCTAssertEqual(acc.register(.back, now: t.addingTimeInterval(0.8)), -10)
    XCTAssertEqual(acc.register(.back, now: t.addingTimeInterval(3)), -10)
    XCTAssertEqual(acc.register(.center, now: t.addingTimeInterval(3.1)), 0)
  }

  func testSeekClamp() {
    XCTAssertEqual(SeekClamp.target(5, delta: -10, duration: 100), 0)
    XCTAssertEqual(SeekClamp.target(95, delta: 10, duration: 100), 100)
    XCTAssertEqual(SeekClamp.target(50, delta: 10, duration: nil), 60)
  }
}
