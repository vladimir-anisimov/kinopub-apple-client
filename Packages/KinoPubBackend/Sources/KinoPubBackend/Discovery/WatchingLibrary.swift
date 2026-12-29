import Foundation

/// A started title of «Библиотека» › «Я смотрю».
public struct WatchingTitle: Codable, Hashable, Identifiable, Sendable {
  public let id: Int
  public let title: String
  public let type: String
  public let posters: Posters?
  /// Episodes not watched yet, as the server counts them; nil for a movie.
  public let left: Int?
  public let watched: Int?
  public let total: Int?
  /// When it was watched; nil outside the recent history.
  public internal(set) var lastSeen: Int?

  public init(id: Int, title: String, type: String, posters: Posters?, left: Int? = nil, watched: Int? = nil, total: Int? = nil,
              lastSeen: Int? = nil) {
    self.id = id; self.title = title; self.type = type; self.posters = posters
    self.left = left; self.watched = watched; self.total = total; self.lastSeen = lastSeen
  }

  /// Only what a poster card draws; the title page loads the rest by id.
  public var card: MediaItem {
    MediaItem(id: id, type: type, subtype: "", title: title, year: 0, cast: "", director: "", genres: [], countries: [],
              voice: nil, duration: Duration(average: 0, total: 0), langs: 0, quality: 0, plot: "",
              imdb: nil, imdbRating: nil, imdbVotes: nil, kinopoisk: nil, kinopoiskRating: nil, kinopoiskVotes: nil,
              rating: 0, ratingVotes: 0, ratingPercentage: 0, views: 0, comments: 0,
              posters: posters ?? Posters(small: "", medium: "", big: "", wide: nil),
              trailer: nil, finished: false, advert: false, poorQuality: false, createdAt: 0, updatedAt: 0,
              inWatchlist: nil, subscribed: nil, ac3: nil, bookmarks: nil, seasons: nil, videos: nil, skeleton: false)
  }
}

/// What the user watches: started and followed shows, unfinished movies. The latest watched first.
public struct WatchingLibrary: Codable, Hashable, Sendable {
  public var series: [WatchingTitle]
  public var movies: [WatchingTitle]

  public init(series: [WatchingTitle], movies: [WatchingTitle]) {
    self.series = series
    self.movies = movies
  }

  /// Shows and movies in one list, the latest watched first.
  public var all: [WatchingTitle] { Self.sorted(series + movies) }

  /// Started shows, the finished ones too. The server lists every show ever opened, if only for a few seconds: one episode has to
  /// be finished, or five minutes of one watched lately. `followed` ones («Буду смотреть») need nothing.
  public static func series(_ serials: [WatchingSerial], followed: [WatchingSerial] = [], history: [HistoryEntry]) -> [WatchingTitle] {
    let known = latest(history)
    let started = serials.filter { $0.watched > 0 || (known[$0.id]?.time ?? 0) >= startedAfter }
    let titles = (started + followed).map {
      WatchingTitle(id: $0.id, title: $0.title, type: $0.type ?? known[$0.id]?.item.type ?? "serial",
                    posters: $0.posters ?? known[$0.id]?.item.posters, left: $0.new, watched: $0.watched, total: $0.total)
    }
    return sorted(titles, by: known)
  }

  public static func movies(_ movies: [WatchingMovie], history: [HistoryEntry]) -> [WatchingTitle] {
    let known = latest(history)
    let titles = movies.map {
      WatchingTitle(id: $0.id, title: $0.title, type: $0.type ?? "movie", posters: $0.posters ?? known[$0.id]?.item.posters)
    }
    return sorted(titles, by: known)
  }

  /// Titles for Home's banner: started and not finished; those in `order` (the latest watched first) lead.
  public func banner(order: [Int], limit: Int) -> [WatchingTitle] {
    let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
    return (series.filter { ($0.left ?? 0) > 0 && ($0.watched != 0 || $0.lastSeen != nil) } + movies).enumerated().sorted {
      let first = place[$0.element.id] ?? .max, second = place[$1.element.id] ?? .max
      return first == second ? $0.offset < $1.offset : first < second
    }.prefix(limit).map(\.element)
  }

  private static let startedAfter: Double = 5 * 60

  /// The newest row of every title (rows are per episode, the newest first).
  private static func latest(_ history: [HistoryEntry]) -> [Int: HistoryEntry] {
    Dictionary(history.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  private static func sorted(_ titles: [WatchingTitle], by known: [Int: HistoryEntry]) -> [WatchingTitle] {
    sorted(titles.map { title in
      var title = title
      title.lastSeen = known[title.id]?.lastSeen
      return title
    })
  }

  /// By when it was watched; titles outside the recent history follow in the server's order. No duplicates.
  private static func sorted(_ titles: [WatchingTitle]) -> [WatchingTitle] {
    var seen: Set<Int> = []
    return titles.filter { seen.insert($0.id).inserted }.enumerated().sorted {
      let first = $0.element.lastSeen ?? 0, second = $1.element.lastSeen ?? 0
      return first == second ? $0.offset < $1.offset : first > second
    }.map(\.element)
  }
}
