//
//  PlayerVideoSurface.swift
//  KinoPubAppleClient
//
//  The video and the system controls around it, per platform (docs/specs/tvos.md §3): iOS AVKit with our gestures,
//  the Apple TV transport bar with its menus, the Mac's AVPlayerView. The player screen shows this and stays free of
//  `#if`.
//

import SwiftUI

struct PlayerVideoSurface: View {
  @ObservedObject var manager: PlayerManager
  /// Any tap on the video (iOS); the pointer moving over it (Mac), as AVPlayerView shows its own bar then.
  var onInteraction: () -> Void
  /// The system's controls came or went (iOS): ours go with them.
  var onControlsVisible: (Bool) -> Void = { _ in }
  /// A swipe down on the video closes the player (iOS).
  var onSwipeDown: () -> Void
  /// «Страница сериала» from the episodes list (TV; iOS has its own panel over the video).
  var onOpenShow: () -> Void

  /// The surface says when the system's controls are on screen; elsewhere our row keeps its own time.
  static var reportsControls: Bool {
#if os(iOS)
    true
#else
    false
#endif
  }

  var body: some View {
#if os(iOS)
    // AVPlayerViewController (not SwiftUI's VideoPlayer) for native controls plus speed menu and Picture in Picture.
    NativePlayerView(manager: manager, onInteraction: onInteraction, onControlsVisible: onControlsVisible,
                     onSwipeDown: onSwipeDown)
#elseif os(tvOS)
    TVAVPlayerView(manager: manager, onOpenShow: onOpenShow)
#else
    // Without this our buttons hid after the first seconds and never came back: AVPlayerView keeps its clicks.
    MacAVPlayerView(player: manager.player, onPointerActivity: onInteraction)
#endif
  }
}

/// Where the system's playback bar is: our row stands right above it and ends where it ends. Measured on the views of
/// AVPlayerViewController (iPhone 18 Pro, iPad Pro 11) and of AVPlayerView's inline bar.
struct PlayerRowLayout {
  /// From the safe area (from the window's edge on a Mac) to the row.
  let bottom: CGFloat
  let edge: CGFloat
  /// The bar's own limit: a Mac's stays in the middle of a wide window.
  let maxWidth: CGFloat
  let height: CGFloat
  let segment: CGFloat
  let glyph: Font

  static func current(isPhone: Bool, isPortrait: Bool) -> PlayerRowLayout {
#if os(macOS)
    PlayerRowLayout(bottom: 50, edge: 6, maxWidth: 750, height: 36, segment: 40, glyph: .system(size: 16, weight: .medium))
#else
    // The bar is 44 pt high; a phone on its side keeps it 4 pt over the safe area. 8 pt to the row, as between its buttons.
    PlayerRowLayout(bottom: isPhone && !isPortrait ? 56 : 52, edge: isPhone && !isPortrait ? 0 : 20,
                    maxWidth: .infinity, height: 44, segment: isPhone ? 42 : 48,
                    glyph: .system(size: 20, weight: .medium))
#endif
  }
}
