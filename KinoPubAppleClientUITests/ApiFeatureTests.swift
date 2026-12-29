//
//  ApiFeatureTests.swift
//  KinoPubAppleClientUITests
//
//  TV tab, "Буду смотреть" and readable audio labels. Always read-only: `launchApp` passes `-readOnlyAccount YES`.
//

import XCTest

@MainActor
final class ApiFeatureTests: KinoPubUITestCase {

  private func openSeriesPage(in app: XCUIApplication, query: String = "Парки и зона") throws {
    openTab("Поиск", in: app)
    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: uiTimeout))
    field.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
    field.typeText(query)
    let result = app.buttons.matching(identifier: "search.result").firstMatch
    guard result.waitForExistence(timeout: networkTimeout) else { throw XCTSkip("Поиск не ответил (бэкенд?)") }
    result.tap()
  }

  // MARK: Watchlist

  /// The «···» menu offers exactly one of «Не смотрю» / «Буду смотреть». Nothing is picked.
  func testTitlePageOffersWatchingOrNot() throws {
    let app = launchApp()
    try openSeriesPage(in: app)
    let more = app.buttons["title.more"].firstMatch
    guard more.waitForExistence(timeout: networkTimeout), waitUntil(timeout: networkTimeout, { more.isEnabled }) else {
      throw XCTSkip("Нет кнопки «···» (бэкенд?)")
    }
    more.tap()
    let start = app.buttons["Буду смотреть"].firstMatch, stop = app.buttons["Не смотрю"].firstMatch
    XCTAssertTrue(waitUntil(timeout: uiTimeout) { start.exists || stop.exists }, "Нет «Не смотрю» / «Буду смотреть»")
    XCTAssertNotEqual(start.exists, stop.exists)
    attachScreenshot("title-watchlist", of: app)
  }

  // MARK: Audio labels

  func testDownloadSheetShowsReadableAudioLabels() throws {
    let app = launchApp()
    try openSeriesPage(in: app)
    let download = app.buttons["title.download"].firstMatch
    guard download.waitForExistence(timeout: networkTimeout), waitUntil(timeout: networkTimeout, { download.isEnabled }) else {
      throw XCTSkip("Страница тайтла не загрузилась")
    }
    download.tap()
    let rows = app.buttons.matching(identifier: "download.audioRow")
    guard rows.firstMatch.waitForExistence(timeout: networkTimeout) else {
      tapNeutralArea(in: app)
      throw XCTSkip("Лист загрузки не показал дорожки (поток не открылся?)")
    }
    attachScreenshot("download-audio-labels", of: app)
    let labels = (0..<rows.count).map { rows.element(boundBy: $0).label }
    XCTAssertTrue(labels.contains { $0.contains(" · ") || $0.contains("(") }, "Подписи дорожек не расшифрованы: \(labels)")
    tapNeutralArea(in: app)
  }
}
