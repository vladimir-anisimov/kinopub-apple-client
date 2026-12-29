//
//  PlayerNowPlaying.swift
//  KinoPubAppleClient
//
//  The lock screen, Control Center and the headphones' buttons. AVKit would do it only with the title over its own bar.
//

#if os(iOS)
import AVFoundation
import KinoPubPlayer
import MediaPlayer

final class PlayerNowPlaying {
  private let session: MPNowPlayingSession

  /// The position and the rate follow the player; the words are the item's `nowPlayingInfo`.
  init(manager: PlayerManager) {
    session = MPNowPlayingSession(players: [manager.player])
    session.automaticallyPublishesNowPlayingInfo = true
    let commands = session.remoteCommandCenter
    commands.skipBackwardCommand.preferredIntervals = [10]
    commands.skipForwardCommand.preferredIntervals = [10]
    let player = manager.player
    add(commands.playCommand) { _ in player.play() }
    add(commands.pauseCommand) { _ in player.pause() }
    add(commands.togglePlayPauseCommand) { _ in player.timeControlStatus == .paused ? player.play() : player.pause() }
    add(commands.skipBackwardCommand) { [weak manager] _ in manager?.doubleTapSeek(zone: .back) }
    add(commands.skipForwardCommand) { [weak manager] _ in manager?.doubleTapSeek(zone: .forward) }
    add(commands.changePlaybackPositionCommand) { [weak manager] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return }
      manager?.performSeek(to: event.positionTime)
    }
    session.becomeActiveIfPossible()
  }

  private func add(_ command: MPRemoteCommand, _ run: @escaping (MPRemoteCommandEvent) -> Void) {
    command.isEnabled = true
    command.addTarget { event in
      DispatchQueue.main.async { run(event) }
      return .success
    }
  }
}
#endif
