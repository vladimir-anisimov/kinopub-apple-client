import XCTest
@testable import KinoPubUI

/// Records what the menu entries asked for.
@MainActor
final class SpyNavigator: TitleNavigator {
  enum Event: Equatable { case open(Int), choose(Int), stop(Int) }
  private(set) var events: [Event] = []
  func openPage(_ subject: TitleSubject) { events.append(.open(subject.id)) }
  func chooseEpisode(_ subject: TitleSubject) { events.append(.choose(subject.id)) }
  func stopWatching(_ subject: TitleSubject) { events.append(.stop(subject.id)) }
}

@MainActor
final class TitleActionsTests: XCTestCase {
  private let spy = SpyNavigator()
  private lazy var navigation = TitleNavigation(spy)

  private let series = TitleSubject(id: 7, isSeries: true, title: "Наследники")
  private let movie = TitleSubject(id: 9, isSeries: false, title: "Дюна")

  private func ids(_ menu: TitleMenu) -> [String] { TitleActions.make(menu, navigation: navigation).map(\.id) }

  func testSeriesOffersOpenPageAndChooseEpisode() {
    XCTAssertEqual(ids(TitleMenu(subject: series, idPrefix: "x")), ["openPage", "chooseEpisode"])
  }

  func testMovieOffersOnlyOpenPage() {
    XCTAssertEqual(ids(TitleMenu(subject: movie, idPrefix: "x")), ["openPage"])
  }

  func testExtrasComeAfterTheCommonEntries() {
    let menu = TitleMenu(subject: series, idPrefix: "continueWatching",
                         stopsWatching: true, extras: [.custom("hideShelf", "NewEpisodes_HideShelf", "eye") {}])
    XCTAssertEqual(ids(menu), ["openPage", "chooseEpisode", "stopWatching", "hideShelf"])
    let hide = TitleActions.make(menu, navigation: navigation)[2]
    XCTAssertEqual(TitleActions.identifier(menu, hide), "continueWatching.stopWatching")
    if case .button(let run) = hide.kind { run() }
    XCTAssertEqual(spy.events, [.stop(7)])
  }

  func testPosterMenuAddsBookmarksAndShareOnlyWhenGiven() {
    let url = URL(string: "https://example.invalid/item/7")!
    XCTAssertEqual(ids(TitleMenu(subject: series, idPrefix: "poster", addToBookmarks: {}, shareURL: url)),
                   ["openPage", "chooseEpisode", "addToBookmarks", "share"])
    XCTAssertEqual(ids(TitleMenu(subject: movie, idPrefix: "poster", shareURL: url)), ["openPage", "share"])
  }

  func testSeriesIsDecidedByType() {
    for type in ["serial", "docuserial", "tvshow"] { XCTAssertTrue(TitleSubject.isSeries(type: type), type) }
    for type in ["movie", "documovie", "concert", "3D"] { XCTAssertFalse(TitleSubject.isSeries(type: type), type) }
    XCTAssertFalse(TitleSubject.isSeries(type: nil))
  }

  func testEntriesNavigateThroughTheInstalledNavigation() {
    for action in TitleActions.make(TitleMenu(subject: series, idPrefix: "x"), navigation: navigation) {
      if case .button(let run) = action.kind { run() }
    }
    XCTAssertEqual(spy.events, [.open(7), .choose(7)])
  }

  func testNavigationIsEqualForTheSameNavigatorOnly() {
    XCTAssertEqual(TitleNavigation(spy), TitleNavigation(spy))
    XCTAssertNotEqual(TitleNavigation(spy), TitleNavigation(SpyNavigator()))
    XCTAssertEqual(TitleNavigation.unset, TitleNavigation.unset)
    XCTAssertNotEqual(TitleNavigation(spy), TitleNavigation.unset)
  }

  func testUnsetNavigationDoesNothing() {
    for action in TitleActions.make(TitleMenu(subject: series, idPrefix: "x"), navigation: .unset) {
      if case .button(let run) = action.kind { run() }
    }
    XCTAssertEqual(spy.events, [])
  }
}
