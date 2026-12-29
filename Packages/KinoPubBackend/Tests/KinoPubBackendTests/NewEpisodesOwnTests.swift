import XCTest
@testable import KinoPubBackend

final class NewEpisodesOwnTests: XCTestCase {

  func testOnlyShowsReallyWatchedAreOwn() {
    XCTAssertFalse(NewEpisodesResolver.isOwn(watched: 0, inHistory: true))
    XCTAssertTrue(NewEpisodesResolver.isOwn(watched: 1, inHistory: true))
    XCTAssertFalse(NewEpisodesResolver.isOwn(watched: 1, inHistory: false))
    XCTAssertTrue(NewEpisodesResolver.isOwn(watched: 3, inHistory: false))
  }

  func testNewsCameAfterTheLastViewOrLately() {
    let now = Date(timeIntervalSince1970: 100 * 24 * 3600)
    let day = 24 * 3600
    XCTAssertTrue(NewEpisodesResolver.hasNews(updatedAt: 50 * day, lastSeen: 49 * day, now: now))
    XCTAssertFalse(NewEpisodesResolver.hasNews(updatedAt: 99 * day, lastSeen: 99 * day + 1, now: now))
    XCTAssertTrue(NewEpisodesResolver.hasNews(updatedAt: 90 * day, lastSeen: nil, now: now))
    XCTAssertFalse(NewEpisodesResolver.hasNews(updatedAt: 60 * day, lastSeen: nil, now: now))
    XCTAssertFalse(NewEpisodesResolver.hasNews(updatedAt: nil, lastSeen: nil, now: now))
  }
}
