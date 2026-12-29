//
//  NativePlayerView.swift
//  KinoPubAppleClient
//

import SwiftUI
import AVKit
import KinoPubUI
import KinoPubPlayer

#if os(iOS)
/// Native AVKit player: system transport controls, audio / subtitle menus and
/// Picture in Picture (also started automatically when the app goes to the background while playing).
struct NativePlayerView: UIViewControllerRepresentable {

  @ObservedObject var manager: PlayerManager
  /// Any tap on the video (the native controls still get it too).
  var onInteraction: () -> Void
  var onControlsVisible: (Bool) -> Void = { _ in }
  /// A swipe down on the video closes the player.
  var onSwipeDown: () -> Void = {}

  func makeCoordinator() -> Coordinator {
    Coordinator(manager: manager)
  }

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let controller = AVPlayerViewController()
    controller.player = manager.player
    controller.delegate = context.coordinator
    controller.showsPlaybackControls = true
    controller.allowsPictureInPicturePlayback = true
    controller.canStartPictureInPictureAutomaticallyFromInline = true
    controller.updatesNowPlayingInfoCenter = false  // `PlayerNowPlaying`
    // Its «…» stood under our row on a paused video.
    controller.allowsVideoFrameAnalysis = false
    // No speed button.
    controller.speeds = []
    // Observes taps without taking them from AVKit, so our overlay can appear together with the native controls.
    let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
    tap.cancelsTouchesInView = false
    tap.delaysTouchesBegan = false
    tap.delaysTouchesEnded = false
    tap.delegate = context.coordinator
    controller.view.addGestureRecognizer(tap)
    // Double tap on the side thirds seeks 10 s; the middle stays with AVKit.
    let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
    doubleTap.numberOfTapsRequired = 2
    doubleTap.delegate = context.coordinator
    controller.view.addGestureRecognizer(doubleTap)
    // Swipe down closes (there are no other vertical gestures; the scrubber and AVKit's controls drag sideways).
    let swipe = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeDown))
    swipe.direction = .down
    swipe.delegate = context.coordinator
    controller.view.addGestureRecognizer(swipe)
    context.coordinator.onSwipeDown = onSwipeDown
    // VoiceOver users cannot double tap the sides: offer the same seeks as custom actions.
    controller.view.accessibilityCustomActions = [
      UIAccessibilityCustomAction(name: String(localized: "Player_Seek10Back")) { [weak manager] _ in
        manager?.doubleTapSeek(zone: .back); return true
      },
      UIAccessibilityCustomAction(name: String(localized: "Player_Seek10Forward")) { [weak manager] _ in
        manager?.doubleTapSeek(zone: .forward); return true
      }
    ]
    context.coordinator.onInteraction = onInteraction
    context.coordinator.onControlsVisible = onControlsVisible
    context.coordinator.followControls(of: controller)
    return controller
  }

  func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
    // Reassigning the same player would reset the controls and an active Picture in Picture session.
    if controller.player !== manager.player {
      controller.player = manager.player
    }
    context.coordinator.onInteraction = onInteraction
    context.coordinator.onSwipeDown = onSwipeDown
    context.coordinator.onControlsVisible = onControlsVisible
  }

  static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
    coordinator.stopFollowing()
  }

  final class Coordinator: NSObject, AVPlayerViewControllerDelegate, UIGestureRecognizerDelegate {
    private weak var manager: PlayerManager?
    var onInteraction: (() -> Void)?
    var onSwipeDown: (() -> Void)?
    var onControlsVisible: ((Bool) -> Void)?
    private var controlsTimer: Timer?
    private var controlsVisible: Bool?

    init(manager: PlayerManager) {
      self.manager = manager
    }

    /// AVKit on iOS has no callback for its controls, but it hides the status bar exactly while they are hidden.
    func followControls(of controller: AVPlayerViewController) {
      let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self, weak controller] timer in
        MainActor.assumeIsolated {
          guard let self, let controller else { return timer.invalidate() }
          let visible = !controller.prefersStatusBarHidden
          guard visible != self.controlsVisible else { return }
          self.controlsVisible = visible
          self.onControlsVisible?(visible)
        }
      }
      controlsTimer = timer
      // In every mode: the controls come and go while something is being dragged too.
      RunLoop.main.add(timer, forMode: .common)
    }

    func stopFollowing() {
      controlsTimer?.invalidate()
      controlsTimer = nil
    }

    // The player stays embedded in its screen, so there is nothing to dismiss or rebuild around Picture in Picture.
    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ playerViewController: AVPlayerViewController) -> Bool {
      false
    }

    func playerViewController(_ playerViewController: AVPlayerViewController,
                              restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
      completionHandler(true)
    }

    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
      manager?.isPictureInPictureActive = true
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
      manager?.isPictureInPictureActive = false
    }

    @objc func handleSwipeDown() {
      onSwipeDown?()
    }

    @objc func handleTap() {
      onInteraction?()
    }

    @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
      guard let view = recognizer.view else { return }
      let zone = PlayerGestureLayout.zone(x: recognizer.location(in: view).x, width: view.bounds.width)
      manager?.doubleTapSeek(zone: zone)
      onInteraction?()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let tap = gestureRecognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2,
            let view = gestureRecognizer.view else { return true }
      return PlayerGestureLayout.zone(x: tap.location(in: view).x, width: view.bounds.width) != .center
    }

    /// Other double taps (AVKit's zoom) wait for ours, so a side double tap seeks instead of zooming.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
      (gestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
        && (otherGestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
      let ours = (gestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
      let theirs = (otherGestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
      return !(ours && theirs)
    }
  }
}
#endif
