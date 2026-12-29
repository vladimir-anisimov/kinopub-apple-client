import XCTest
@testable import KinoPubBackend

/// Records every request so tests can assert that nothing reached the network.
private final class RecordingSession: URLSessionProtocol, @unchecked Sendable {
  private(set) var requests: [URLRequest] = []
  func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    requests.append(request)
    let url = request.url ?? URL(string: "https://example.com")!
    return (Data("{\"status\":200}".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }
}

final class WriteGuardTests: XCTestCase {

  func testBlockedActionsNeverTouchTheNetwork() async throws {
    let session = RecordingSession()
    let client = APIClient(baseUrl: "https://example.com", session: session)
    let actions = UserActionsServiceImpl(apiClient: client, isWriteBlocked: { true })
    let content = VideoContentServiceImpl(apiClient: client, isWriteBlocked: { true })

    try await actions.markWatch(id: 1, time: 10, video: 1, season: nil)
    try await actions.toggleWatching(id: 1, video: 1, season: nil)
    let toggled = try await content.toggleBookmark(item: 1, folder: 2)

    XCTAssertNil(toggled)
    XCTAssertTrue(session.requests.isEmpty, "Blocked writes reached the network: \(session.requests)")
  }

  func testUnblockedActionsSendRequests() async throws {
    let session = RecordingSession()
    let client = APIClient(baseUrl: "https://example.com", session: session)
    let actions = UserActionsServiceImpl(apiClient: client)

    try await actions.markWatch(id: 1, time: 10, video: 1, season: nil)

    XCTAssertEqual(session.requests.count, 1)
  }

  func testDeviceIsNamedWithAFormAndNotWhenBlocked() async throws {
    let session = RecordingSession()
    let client = APIClient(baseUrl: "https://example.com", session: session)
    try await UserActionsServiceImpl(apiClient: client, isWriteBlocked: { true })
      .notifyDevice(title: "Apple TV", hardware: "AppleTV14,1", software: "tvOS 27.3")
    XCTAssertTrue(session.requests.isEmpty)

    try await UserActionsServiceImpl(apiClient: client).notifyDevice(title: "Apple TV", hardware: "AppleTV14,1", software: "tvOS 27.3")
    let request = try XCTUnwrap(session.requests.first)
    XCTAssertEqual(request.url?.path, "/v1/device/notify")
    XCTAssertEqual(request.httpMethod, "POST")
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    for part in ["title=Apple", "hardware=AppleTV14", "software=tvOS"] { XCTAssertTrue(body.contains(part), body) }
  }

  func testBlockedWatchlistToggleNeverTouchesTheNetwork() async throws {
    let session = RecordingSession()
    let actions = UserActionsServiceImpl(apiClient: APIClient(baseUrl: "https://example.com", session: session), isWriteBlocked: { true })
    let result = try await actions.toggleWatchlist(id: 5)
    XCTAssertNil(result)
    XCTAssertTrue(session.requests.isEmpty)
  }

  /// «Не смотрю»: the show is unfollowed only when it is followed, then its history is cleared.
  func testStopWatchingUnfollowsOnlyAFollowedShow() async throws {
    final class Session: URLSessionProtocol, @unchecked Sendable {
      var requests: [URLRequest] = []
      func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let isList = request.url?.path == "/v1/watching/serials"
        let isClear = request.url?.path == "/v1/history/clear-for-item"
        let body = isList ? #"{"items":[{"id":5,"title":"a","total":3,"watched":0,"new":3}]}"# : isClear ? "" : #"{"status":200,"watching":false}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
      }
    }
    func paths(id: Int, isSeries: Bool) async throws -> [String] {
      let session = Session()
      try await UserActionsServiceImpl(apiClient: APIClient(baseUrl: "https://example.com", session: session)).stopWatching(id: id, isSeries: isSeries)
      let last = try XCTUnwrap(session.requests.last)
      XCTAssertEqual(last.httpMethod, "POST")
      XCTAssertEqual(last.url?.query, "id=\(id)")
      return session.requests.compactMap { $0.url?.path }
    }
    let followed = try await paths(id: 5, isSeries: true)
    XCTAssertEqual(followed, ["/v1/watching/serials", "/v1/watching/togglewatchlist", "/v1/history/clear-for-item"])
    let notFollowed = try await paths(id: 6, isSeries: true)
    XCTAssertEqual(notFollowed, ["/v1/watching/serials", "/v1/history/clear-for-item"])
    let movie = try await paths(id: 7, isSeries: false)
    XCTAssertEqual(movie, ["/v1/history/clear-for-item"])
  }

  func testBlockedClearNeverTouchesTheNetwork() async throws {
    let session = RecordingSession()
    let actions = UserActionsServiceImpl(apiClient: APIClient(baseUrl: "https://example.com", session: session), isWriteBlocked: { true })
    try await actions.clearHistory(id: 5)
    XCTAssertTrue(session.requests.isEmpty)
  }

  func testWatchlistToggleSendsOneGetAndReturnsNewState() async throws {
    final class Session: URLSessionProtocol, @unchecked Sendable {
      var requests: [URLRequest] = []
      func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        return (Data("{\"status\":200,\"watching\":true}".utf8),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
      }
    }
    let session = Session()
    let actions = UserActionsServiceImpl(apiClient: APIClient(baseUrl: "https://example.com", session: session))
    let result = try await actions.toggleWatchlist(id: 5)
    XCTAssertEqual(result, true)
    XCTAssertEqual(session.requests.count, 1)
    XCTAssertEqual(session.requests.first?.url?.path, "/v1/watching/togglewatchlist")
    XCTAssertTrue(session.requests.first?.url?.query?.contains("id=5") ?? false)
  }
}
