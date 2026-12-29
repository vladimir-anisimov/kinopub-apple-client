import XCTest
@testable import KinoPubBackend

final class WatchingLibraryTests: XCTestCase {

  private func serial(_ id: Int, watched: Int = 1, new: Int = 1) -> WatchingSerial {
    WatchingSerial(id: id, title: "\(id)", total: watched + new, watched: watched, new: new)
  }

  private func row(_ id: Int, lastSeen: Int, poster: String = "p", time: Double? = nil) -> HistoryEntry {
    HistoryEntry(time: time, counter: nil, lastSeen: lastSeen,
                 item: .init(id: id, title: nil, type: nil, year: nil,
                             posters: Posters(small: poster, medium: poster, big: poster, wide: nil)),
                 media: nil)
  }

  func testOnlyStartedShowsFinishedOnesToo() {
    let serials = [serial(1, new: 8), serial(2, new: 0), serial(3, watched: 0)]
    let result = WatchingLibrary.series(serials, history: [])
    XCTAssertEqual(result.map(\.id), [1, 2])
    XCTAssertEqual(result.first?.left, 8)
    XCTAssertEqual(result.last?.left, 0)
  }

  func testFollowedShowsNeedNotBeStarted() {
    let result = WatchingLibrary.series([serial(1), serial(2, watched: 0)], followed: [serial(1), serial(3, watched: 0, new: 9)], history: [])
    XCTAssertEqual(result.map(\.id), [1, 3])
    XCTAssertEqual(WatchingLibrary(series: result, movies: []).banner(order: [], limit: 8).map(\.id), [1])
  }

  func testAFirstEpisodeCountsAfterFiveMinutes() {
    let history = [row(1, lastSeen: 2, time: 20), row(2, lastSeen: 1, time: 900)]
    XCTAssertEqual(WatchingLibrary.series([serial(1, watched: 0), serial(2, watched: 0)], history: history).map(\.id), [2])
  }

  func testBannerHasOnlyUnfinishedTitlesTheLatestFirst() {
    func title(_ id: Int, left: Int?) -> WatchingTitle { WatchingTitle(id: id, title: "", type: "", posters: nil, left: left) }
    let library = WatchingLibrary(series: [title(1, left: 2), title(2, left: 0), title(3, left: 1), title(4, left: 1)],
                                  movies: [title(5, left: nil), title(6, left: nil)])
    XCTAssertEqual(library.banner(order: [2, 5, 3], limit: 8).map(\.id), [5, 3, 1, 4, 6])
    XCTAssertEqual(library.banner(order: [], limit: 2).map(\.id), [1, 3])
  }

  func testLatestWatchedFirstThenServerOrder() {
    let history = [row(3, lastSeen: 30), row(2, lastSeen: 20), row(3, lastSeen: 10)]
    XCTAssertEqual(WatchingLibrary.series([serial(9), serial(2), serial(3), serial(8), serial(2)], history: history).map(\.id),
                   [3, 2, 9, 8])
  }

  func testAllMixesShowsAndMoviesByWhenTheyWereWatched() {
    let history = [row(2, lastSeen: 30), row(1, lastSeen: 20)]
    let movies = [WatchingMovie(id: 2, title: "", type: nil, subtype: nil, posters: nil),
                  WatchingMovie(id: 4, title: "", type: nil, subtype: nil, posters: nil)]
    let library = WatchingLibrary(series: WatchingLibrary.series([serial(1), serial(3)], history: history),
                                  movies: WatchingLibrary.movies(movies, history: history))
    XCTAssertEqual(library.all.map(\.id), [2, 1, 3, 4])
  }

  func testPosterComesFromTheHistoryWhenTheListHasNone() {
    XCTAssertEqual(WatchingLibrary.series([serial(1)], history: [row(1, lastSeen: 1, poster: "h")]).first?.posters?.medium, "h")
  }

  func testMoviesHaveNoCount() {
    let movies = [WatchingMovie(id: 1, title: "a", type: nil, subtype: nil, posters: nil),
                  WatchingMovie(id: 2, title: "b", type: nil, subtype: nil, posters: nil)]
    let result = WatchingLibrary.movies(movies, history: [row(2, lastSeen: 5)])
    XCTAssertEqual(result.map(\.id), [2, 1])
    XCTAssertNil(result.first?.left)
  }

  func testOddPostersDoNotLoseTheList() throws {
    let json = #"{"items":[{"id":1,"title":"a","total":3,"watched":1,"new":2,"posters":{"small":"s"}},"#
      + #"{"id":2,"title":"b","total":3,"watched":1,"new":2,"type":"serial","posters":{"small":"s","medium":"m","big":"b"}},"#
      + #"{"id":3,"title":"c","total":3,"watched":1,"new":2}]}"#
    let items = try JSONDecoder().decode(WatchingSerialsResponse.self, from: Data(json.utf8)).items
    XCTAssertEqual(items.map(\.id), [1, 2, 3])
    XCTAssertNil(items[0].posters)
    XCTAssertEqual(items[1].posters?.medium, "m")
  }
}
