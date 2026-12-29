//
//  PlayerManager+Features.swift
//  KinoPubAppleClient
//
//  Gestures and the next-episode countdown.
//

import Foundation
import SwiftUI
import Combine
import KinoPubBackend
import KinoPubKit
import KinoPubUI
import AVFoundation
import KinoPubPlayer
import KinoPubLogging
import OSLog

extension PlayerManager {
  // MARK: - Gestures

  /// Double tap on the left / right third.
  func doubleTapSeek(zone: SeekZone) {
    let shift = seekAccumulator.register(zone, now: Date())
    guard shift != 0 else { return }
    let delta: TimeInterval = zone == .back ? -10 : 10
    let position = player.currentTime().seconds
    guard position.isFinite else { return }
    resumeOffer = nil
    performSeek(to: SeekClamp.target(position, delta: delta, duration: currentDuration))
    gestureHUD = .seek(seconds: Int(shift))
  }

  func updateNextEpisodeOffer(position: TimeInterval) {
    guard watchMode == .media,
          let next = upNext,
          let duration = currentDuration ?? (playItem as? Episode).map({ TimeInterval($0.duration) }) else {
      setNextEpisodeOffer(nil)
      return
    }
    if nextOfferDismissed {
      guard countdown.shouldRearm(currentTime: position, duration: duration) else {
        setNextEpisodeOffer(nil)
        return
      }
      nextOfferDismissed = false
    }
    guard let remaining = countdown.remaining(currentTime: position, duration: duration) else {
      setNextEpisodeOffer(nil)
      return
    }
    setNextEpisodeOffer(NextEpisodeOffer(title: next.title,
                                         season: next.season,
                                         episode: next.episode,
                                         secondsLeft: Int(remaining.rounded(.up)),
                                         progress: countdown.progress(remaining: remaining)))
  }

  func setNextEpisodeOffer(_ offer: NextEpisodeOffer?) {
    if offer != nextEpisodeOffer { nextEpisodeOffer = offer }
  }
}
