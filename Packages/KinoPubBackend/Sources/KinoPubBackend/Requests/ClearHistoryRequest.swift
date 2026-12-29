//
//  ClearHistoryRequest.swift
//  KinoPubBackend
//

import Foundation

/// `POST /v1/history/clear-for-item?id=`: forgets that the title was ever watched, all its episodes included. There is no
/// way back (https://kinoapi.com/api_history.html).
public struct ClearHistoryRequest: Endpoint {
  private let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/v1/history/clear-for-item" }
  public var method: String { "POST" }
  public var parameters: [String: Any]? { ["id": "\(id)"] }
  public var headers: [String: String]? { nil }
  public var forceSendAsGetParams: Bool { true }
}
