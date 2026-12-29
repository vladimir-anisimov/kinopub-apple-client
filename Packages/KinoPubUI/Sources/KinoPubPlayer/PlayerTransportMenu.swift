//
//  PlayerTransportMenu.swift
//  KinoPubPlayer
//
//  What the player offers in its menus and prompts, as plain data (docs/specs/tvos.md §1.5). The Apple TV transport
//  bar draws it with UIMenu / UIAction, one level deep (AVKit does not nest menus there); other players may adopt it.
//  Titles are semantic, so the rules are tested without a locale.
//

import Foundation

/// A dub or the original of the current stream.
public struct PlayerAudioTrack: Identifiable, Equatable, Sendable {
  /// Index in the stream's selection group.
  public let id: Int
  /// «LostFilm · Многоголосый».
  public let title: String
  /// «Русский»: the heading it stands under.
  public let language: String

  public init(id: Int, title: String, language: String) {
    self.id = id
    self.title = title
    self.language = language
  }
}

/// Subtitles of the current stream.
public struct PlayerSubtitleTrack: Identifiable, Equatable, Sendable {
  /// Index in the stream's selection group.
  public let id: Int
  /// The language and what sets the track apart, «Русский · для слабослышащих»; numbered when nothing does.
  public let title: String
  /// Which one of its language it is, from 1. Streams number their tracks anew in every episode; this stays.
  public let ordinal: Int
  /// In a language the person reads: listed first.
  public let isPreferred: Bool

  public init(id: Int, title: String, ordinal: Int, isPreferred: Bool) {
    self.id = id
    self.title = title
    self.ordinal = ordinal
    self.isPreferred = isPreferred
  }

  /// `preferred` holds language names, the most wanted first; the rest follow by name.
  public static func list(_ options: [(id: Int, language: String, detail: String?)], preferred: [String]) -> [PlayerSubtitleTrack] {
    var counts: [String: Int] = [:]
    var named: [String: Int] = [:]
    let tracks = options.map { option -> (rank: Int, language: String, track: PlayerSubtitleTrack) in
      let ordinal = counts[option.language, default: 0] + 1
      counts[option.language] = ordinal
      let name = option.detail.map { option.language + " · " + $0 } ?? option.language
      let number = named[name, default: 0] + 1
      named[name] = number
      let rank = preferred.firstIndex(of: option.language)
      return (rank ?? preferred.count, option.language,
              PlayerSubtitleTrack(id: option.id, title: number > 1 ? "\(name) \(number)" : name,
                                  ordinal: ordinal, isPreferred: rank != nil))
    }
    return tracks.sorted { a, b in
      if a.rank != b.rank { return a.rank < b.rank }
      if a.language != b.language { return a.language.localizedStandardCompare(b.language) == .orderedAscending }
      return a.track.ordinal < b.track.ordinal
    }.map(\.track)
  }
}

/// The player's state the menus are built from; equal states give equal menus, so the transport bar is not rebuilt.
public struct PlayerMenuInput: Equatable, Sendable {
  public var qualities: [String]
  public var selectedQuality: String?
  public var audioTracks: [PlayerAudioTrack]
  public var selectedAudio: Int?
  public var subtitleTracks: [PlayerSubtitleTrack]
  /// nil: off.
  public var selectedSubtitle: Int?

  public init(qualities: [String] = [], selectedQuality: String? = nil,
              audioTracks: [PlayerAudioTrack] = [], selectedAudio: Int? = nil,
              subtitleTracks: [PlayerSubtitleTrack] = [], selectedSubtitle: Int? = nil) {
    self.qualities = qualities
    self.selectedQuality = selectedQuality
    self.audioTracks = audioTracks
    self.selectedAudio = selectedAudio
    self.subtitleTracks = subtitleTracks
    self.selectedSubtitle = selectedSubtitle
  }
}

public enum PlayerMenuAction: Hashable, Sendable {
  /// nil: automatic.
  case quality(String?)
  case audio(Int)
  /// nil: off.
  case subtitle(Int?)
}

public enum PlayerMenuTitle: Hashable, Sendable {
  case quality, qualityAuto, qualityLabel(String)
  case audio, audioTrack(String)
  case subtitles, subtitlesOff, subtitleTrack(String)
}

public struct PlayerMenuItem: Equatable, Sendable, Identifiable {
  public var id: PlayerMenuAction { action }
  public let title: PlayerMenuTitle
  public let isChecked: Bool
  public let action: PlayerMenuAction
  /// The heading it stands under; items of one heading follow each other.
  public var section: PlayerMenuSection?
}

public enum PlayerMenuSection: Hashable, Sendable {
  case language(String)
  case otherLanguages
}

/// One menu of the player's row; it holds items only.
public struct PlayerMenuGroup: Equatable, Sendable {
  public enum Kind: Hashable, Sendable { case audio, quality, subtitles }
  public let kind: Kind
  public let title: PlayerMenuTitle
  public let items: [PlayerMenuItem]
}

public enum PlayerTransportMenu {
  /// In the order they stand in the row: the audio first.
  public static func groups(for input: PlayerMenuInput) -> [PlayerMenuGroup] {
    var groups: [PlayerMenuGroup] = []
    if input.audioTracks.count > 1 {
      // Languages in the stream's order; one language needs no heading.
      var languages: [String] = []
      for track in input.audioTracks where !languages.contains(track.language) { languages.append(track.language) }
      let items = languages.flatMap { language in
        input.audioTracks.filter { $0.language == language }.map { track in
          var item = item(.audioTrack(track.title), checked: input.selectedAudio == track.id, .audio(track.id))
          item.section = languages.count > 1 ? .language(language) : nil
          return item
        }
      }
      groups.append(PlayerMenuGroup(kind: .audio, title: .audio, items: items))
    }
    if !input.qualities.isEmpty {
      let items = [item(.qualityAuto, checked: input.selectedQuality == nil, .quality(nil))]
        + input.qualities.map { item(.qualityLabel($0), checked: input.selectedQuality == $0, .quality($0)) }
      groups.append(PlayerMenuGroup(kind: .quality, title: .quality, items: items))
    }
    if !input.subtitleTracks.isEmpty {
      let hasPreferred = input.subtitleTracks.contains(where: \.isPreferred)
      let items = [item(.subtitlesOff, checked: input.selectedSubtitle == nil, .subtitle(nil))]
        + input.subtitleTracks.map { track in
          var item = item(.subtitleTrack(track.title), checked: input.selectedSubtitle == track.id, .subtitle(track.id))
          item.section = hasPreferred && !track.isPreferred ? .otherLanguages : nil
          return item
        }
      groups.append(PlayerMenuGroup(kind: .subtitles, title: .subtitles, items: items))
    }
    return groups
  }

  private static func item(_ title: PlayerMenuTitle, checked: Bool, _ action: PlayerMenuAction) -> PlayerMenuItem {
    PlayerMenuItem(title: title, isChecked: checked, action: action)
  }
}

/// The player's state behind its one-off prompts.
public struct PlayerPromptInput: Equatable, Sendable {
  /// «Продолжить с X» of a start from the beginning.
  public var resumeOffer: TimeInterval?
  public var hasNextOffer: Bool
  public var playbackEnded: Bool
  public var hasNextEpisode: Bool
  public var isPictureInPictureActive: Bool

  public init(hasNextOffer: Bool = false, playbackEnded: Bool = false,
              hasNextEpisode: Bool = false, isPictureInPictureActive: Bool = false, resumeOffer: TimeInterval? = nil) {
    self.resumeOffer = resumeOffer
    self.hasNextOffer = hasNextOffer
    self.playbackEnded = playbackEnded
    self.hasNextEpisode = hasNextEpisode
    self.isPictureInPictureActive = isPictureInPictureActive
  }
}

/// At most one prompt at a time: the end card, then the next-episode offer, then «Продолжить с X».
public enum PlayerPrompt: Equatable, Sendable {
  case endCard(canPlayNext: Bool)
  case nextEpisode
  case resumeOffer(TimeInterval)
}

public enum PlayerPrompts {
  public static func current(_ input: PlayerPromptInput) -> PlayerPrompt? {
    if input.playbackEnded, !input.isPictureInPictureActive { return .endCard(canPlayNext: input.hasNextEpisode) }
    if input.hasNextOffer { return .nextEpisode }
    if let offer = input.resumeOffer, !input.isPictureInPictureActive { return .resumeOffer(offer) }
    return nil
  }
}
