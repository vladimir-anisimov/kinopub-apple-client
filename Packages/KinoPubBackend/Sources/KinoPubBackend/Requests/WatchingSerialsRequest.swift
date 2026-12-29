//
//  WatchingSerialsRequest.swift
//  KinoPubBackend
//

import Foundation

/// `GET /v1/watching/serials`: the shows the user has started, each with how many episodes are new / unwatched.
/// `subscribed`: only the followed ones («Буду смотреть»), started or not.
public struct WatchingSerialsRequest: Endpoint {
  private let subscribed: Bool
  public init(subscribed: Bool = false) { self.subscribed = subscribed }
  public var path: String { "/v1/watching/serials" }
  public var method: String { "GET" }
  public var parameters: [String: Any]? { subscribed ? ["subscribed": "1"] : nil }
  public var headers: [String: String]? { nil }
  public var forceSendAsGetParams: Bool { false }
}

/// One entry of `/v1/watching/serials` (verified on the live API).
public struct WatchingSerial: Decodable, Hashable, Sendable {
  public let id: Int
  public let title: String
  public let total: Int
  public let watched: Int
  /// Episodes that are new or not finished.
  public let new: Int
  public let type: String?
  public let posters: Posters?

  public init(id: Int, title: String, total: Int, watched: Int, new: Int, type: String? = nil, posters: Posters? = nil) {
    self.id = id; self.title = title; self.total = total; self.watched = watched; self.new = new
    self.type = type; self.posters = posters
  }

  /// The type and the posters are extras: an odd one must not lose the whole list.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(Int.self, forKey: .id)
    title = try values.decode(String.self, forKey: .title)
    total = try values.decode(Int.self, forKey: .total)
    watched = try values.decode(Int.self, forKey: .watched)
    new = try values.decode(Int.self, forKey: .new)
    type = try? values.decodeIfPresent(String.self, forKey: .type)
    posters = try? values.decodeIfPresent(Posters.self, forKey: .posters)
  }

  private enum CodingKeys: String, CodingKey { case id, title, total, watched, new, type, posters }
}

public struct WatchingSerialsResponse: Decodable {
  public let items: [WatchingSerial]
}
