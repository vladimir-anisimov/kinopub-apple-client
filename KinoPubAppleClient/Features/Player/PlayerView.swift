//
//  PlayerView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 3.08.2023.
//

import Foundation
import SwiftUI
import KinoPubPlayer
import AVKit
import KinoPubUI
import KinoPubLogging

struct PlayerView: View {
  
  @StateObject private var playerManager: PlayerManager
  /// Our row comes and goes with the system's bar (iOS says when; a Mac's is timed alike).
  @State private var controlsVisible = true
  /// Bumped on every interaction: restarts the auto-hide countdown.
  @State private var controlsActivity = 0
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(NavigationState.self) var navigationState: NavigationState
  /// The «Episodes» panel is open (the video is paused under it).
  @State private var showsEpisodes = false
  /// Playing when the panel opened: closing it without a pick resumes.
  @State private var wasPlayingBeforeEpisodes = false
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  /// The player's width and the status bar's height: where the video goes while the episodes sheet is open.
  @State private var screenWidth: CGFloat = 0
  @State private var topInset: CGFloat = 0
  /// Phone: the rotate button forced this orientation; physical rotation takes over again once the phone is held
  /// that way (or turned back), as in YouTube.
#if os(iOS)
  @State private var forcedOrientation: UIInterfaceOrientationMask?
#endif
  @Environment(\.chromeMetrics) private var metrics
  
  init(manager: @autoclosure @escaping () -> PlayerManager) {
    _playerManager = StateObject(wrappedValue: manager())
  }
  
  var body: some View {
    ZStack(alignment: .top) {
      // Only the video bleeds under the system bars; controls respect the safe area (notch, home indicator, rounded corners).
      // Upright with the episodes sheet open, the video moves to the top edge so the sheet never covers it.
      videoPlayer
        .frame(height: phoneSheetOpen ? EpisodesSheetLayout.videoHeight(width: screenWidth) : nil)
        .padding(.top, phoneSheetOpen ? topInset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
      if metrics.showsPlayerOverlays {
      Group {
        // No own back button: AVKit's native close button (top left) already closes the player.
        playerControls
      }
      // Using our controls counts as activity too (taps on them do not reach the video view).
      .simultaneousGesture(TapGesture().onEnded { controlsInteraction() })
      // Hidden controls must not take touches meant for the native controls underneath.
      // A phone's episodes list covers the corner of the controls: they step aside while it is open.
      .opacity(hidesControls || phoneEpisodesOpen ? 0 : 1)
      .allowsHitTesting(!hidesControls && !phoneEpisodesOpen)
      .accessibilityHidden(hidesControls || phoneEpisodesOpen)
      .animation(.easeInOut(duration: 0.25), value: hidesControls)
      }
      statusOverlay
      if metrics.showsPlayerOverlays {
        // A TV has none of these: the transport bar and its prompts cover them (docs/specs/tvos.md §1.5).
        bottomOverlays
        gestureHUDOverlay
        episodesPanelOverlay
      }
    }
    .onGeometryChange(for: CGSize.self) { CGSize(width: $0.size.width, height: $0.safeAreaInsets.top) } action: {
      screenWidth = $0.width
      topInset = $0.height
    }
    .animation(.spring(duration: 0.35), value: showsEpisodes)
    .animation(.spring(duration: 0.35), value: playerManager.resumeOffer)
    .overlay(alignment: .topLeading) { ResumeOfferMarker(offer: playerManager.resumeOffer) }
    .onChange(of: voiceOverEnabled, initial: true) {
      playerManager.resumeOfferWindow = voiceOverEnabled ? ResumeOfferPolicy.voiceOverWindow : ResumeOfferPolicy.window
    }
    .animation(.spring(duration: 0.35), value: playerManager.nextEpisodeOffer == nil)
    .animation(.spring(duration: 0.35), value: showsEndCard)
    .animation(.easeInOut(duration: 0.2), value: playerManager.gestureHUD)
    .onReceive(NotificationCenter.default.publisher(for: .networkRestored)) { _ in
      playerManager.handleNetworkRestored()
    }
    .onReceive(NotificationCenter.default.publisher(for: .networkLost)) { _ in
      playerManager.handleNetworkLost()
    }
    .onChange(of: playerManager.isPlaying) { _, isPlaying in
#if os(iOS)
      // Paused or ended playback lets the screen lock as usual.
      UIApplication.shared.isIdleTimerDisabled = isPlaying
#endif
      if isPlaying {
        controlsActivity += 1
      } else if !PlayerVideoSurface.reportsControls {
        controlsVisible = true
      }
    }
#if os(iOS)
    .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
      releaseForcedOrientationIfHeld()
    }
#endif
    .task(id: controlsActivity) {
      guard !PlayerVideoSurface.reportsControls else { return }
      // About the native controls' own delay; paused playback keeps everything visible.
      try? await Task.sleep(for: .seconds(4))
      guard !Task.isCancelled, playerManager.isPlaying else { return }
      controlsVisible = false
    }
    .playerWindowChrome(manager: playerManager)
#if os(iOS)
    .toolbarVisibility(.hidden, for: .navigationBar)
    .toolbarVisibility(.hidden, for: .tabBar)
    .onAppear(perform: {
      UIApplication.shared.isIdleTimerDisabled = playerManager.isPlaying
      // Phone: the rest of the app is portrait only; the player opens as the phone is held and then rotates
      // freely (episodes come as a sheet in portrait). iPad (and Mac) windows always rotate freely.
      if isPhone {
        AppDelegate.orientationLock = .allButUpsideDown
        requestOrientation(.allButUpsideDown)
      }
    })
    .onDisappear(perform: {
      UIApplication.shared.isIdleTimerDisabled = false
      if isPhone {
        AppDelegate.orientationLock = AppDelegate.screensOrientations
        requestOrientation(AppDelegate.screensOrientations)
      }
    })
#endif
  }

  /// VoiceOver users keep the controls: they cannot see them come back on a tap.
  private var hidesControls: Bool {
    !controlsVisible && !voiceOverEnabled
  }

  /// Any touch on the video: show our controls together with the native ones and restart the countdown.
  private func controlsInteraction() {
    // The system's bar decides where it can be followed: ours alone over the video looked lost.
    guard !PlayerVideoSurface.reportsControls else { return }
    controlsVisible = true
    controlsActivity += 1
  }

#if os(iOS)
  /// A phone screen (an iPhone, a foldable folded): portrait lock, the rotate button, the episodes sheet. An
  /// unfolded foldable takes the iPad path.
  private var isPhone: Bool { AppDelegate.isPhoneScreen() }
#else
  private var isPhone: Bool { false }
#endif

#if os(iOS)

  /// Asks the window scene to rotate to (or release) the given orientations.
  private func requestOrientation(_ mask: UIInterfaceOrientationMask) {
    guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    // The player is a full screen cover: the presented controllers decide too, not only the root.
    var controller = scene.keyWindow?.rootViewController
    while let current = controller {
      current.setNeedsUpdateOfSupportedInterfaceOrientations()
      controller = current.presentedViewController
    }
  }
#endif

  var videoPlayer: some View {
    PlayerVideoSurface(manager: playerManager, onInteraction: { controlsInteraction() },
                       onControlsVisible: { controlsVisible = $0 }, onSwipeDown: { dismiss() },
                       onOpenShow: { openShowPage() })
      .accessibilityIdentifier("player.container")
      .onAppear(perform: {
        playerManager.start()
      })
  }
  
  /// Spinner while buffering and a retry prompt if recovery failed.
  @ViewBuilder
  var statusOverlay: some View {
    if playerManager.playbackFailed {
      VStack(spacing: 14) {
        Image(systemName: "wifi.exclamationmark").font(.largeTitle)
        Text("Player_Error").font(.headline)
        // White, as every primary action: green is only for ✓ and toggles.
        Button { playerManager.retryPlayback() } label: {
          Label("Player_Retry", systemImage: "arrow.clockwise").font(.headline).foregroundStyle(Color.black)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.white)
        .controlSize(.large)
      }
      .padding(28)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if playerManager.isBuffering {
      ProgressView()
        .controlSize(.large)
        .tint(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
  }

  /// One row right above the system's playback bar, the same everywhere: the title, ⏮ ⏭, then a capsule with
  /// everything else. A phone held upright has the title over the row. The top belongs to the system (✕, PiP, AirPlay).
  var playerControls: some View {
    GlassEffectContainer(spacing: 8) {
      VStack(alignment: .trailing, spacing: 8) {
        if isPhonePortrait { titleBlock }
        HStack(alignment: .bottom, spacing: 8) {
          if !isPhonePortrait { titleBlock } else { Spacer(minLength: 0) }
          if !isPhone { previousEpisodeButton }
          nextEpisodeButton
          if hasSegments {
            HStack(spacing: 0) {
              ForEach(menus, id: \.kind) { menu($0) }
              episodesButton
#if os(iOS)
              rotateButton
#endif
            }
            .padding(.horizontal, isPhone ? 0 : 4)
            .glassEffect(.clear.interactive(), in: .capsule)
          }
        }
      }
      .frame(maxWidth: row.maxWidth, maxHeight: .infinity, alignment: .bottomTrailing)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, row.edge)
      .padding(.bottom, row.bottom)
    }
  }

  /// What is playing; takes the width the buttons leave.
  private var titleBlock: some View {
    let lines = playerManager.titleLines
    return VStack(alignment: .leading, spacing: 1) {
      if let title = lines.title { Text(verbatim: title).font(.system(size: 20, weight: .bold)) }
      if let subtitle = lines.subtitle {
        Text(verbatim: subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
      }
    }
    .lineLimit(1)
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, minHeight: isPhonePortrait ? 0 : row.height, alignment: .leading)
    // Touches between the buttons are the video's.
    .allowsHitTesting(false)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("player.title")
  }

  private var row: PlayerRowLayout { .current(isPhone: isPhone, isPortrait: isPhonePortrait) }

  /// A movie with one quality and one audio track needs no capsule (a phone has the rotate button).
  private var hasSegments: Bool { isPhone || playerManager.showId != nil || !menus.isEmpty }

  /// A segment of the capsule.
  private func segment(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(row.glyph)
      .frame(width: row.segment, height: row.height)
      .contentShape(Rectangle())
  }

  /// A round button beside the capsule.
  private func circle(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(row.glyph)
      .frame(width: row.height, height: row.height)
      .contentShape(Circle())
      .glassEffect(.clear.interactive(), in: .circle)
  }

  /// «Предыдущая серия»: shown only when there is one (it is the rarer action).
  @ViewBuilder
  var previousEpisodeButton: some View {
    if playerManager.showId != nil, let previous = playerManager.previousEpisode {
      Button { playerManager.skipToPreviousEpisode() } label: { circle("backward.end.fill") }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(Text("Player_PreviousEpisode"))
        .accessibilityValue(Text(verbatim: "S\(previous.seasonNumber ?? 1)E\(previous.number)"))
        .accessibilityIdentifier("player.previous")
        .help(Text("Player_PreviousEpisode"))
    }
  }

  /// «Следующая серия»: only when there is one, and not while the countdown or end card already offers it.
  @ViewBuilder
  var nextEpisodeButton: some View {
    if playerManager.showId != nil, playerManager.hasNextEpisode, playerManager.nextEpisodeOffer == nil, !showsEndCard {
      Button { playerManager.skipToNextEpisode() } label: { circle("forward.end.fill") }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(Text("Player_NextEpisode"))
        .accessibilityIdentifier("player.next")
        .help(Text("Player_NextEpisode"))
    }
  }

  /// «Серии»: series only; opens the panel at the right edge and pauses the video under it.
  @ViewBuilder
  var episodesButton: some View {
    if playerManager.showId != nil {
      Button { openEpisodes() } label: { segment("list.bullet") }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(Text("Player_Episodes"))
        .accessibilityIdentifier("player.episodes.open")
        .help(Text("Player_Episodes"))
    }
  }

  private func openEpisodes() {
    Journal.log("player", "episodes open portrait=\(isPhonePortrait)")
    wasPlayingBeforeEpisodes = playerManager.isPlaying
    playerManager.player.pause()
    showsEpisodes = true
  }

  private func closeEpisodes(resume: Bool) {
    showsEpisodes = false
    if resume, wasPlayingBeforeEpisodes { playerManager.player.play() }
    controlsInteraction()
  }

  private var phoneEpisodesOpen: Bool {
#if os(iOS)
    showsEpisodes && isPhone
#else
    false
#endif
  }

  /// The upright episodes sheet is open: the video sits at the top.
  private var phoneSheetOpen: Bool { showsEpisodes && isPhonePortrait }

  /// Phone held upright (the player is the one screen of a phone that rotates).
  private var isPhonePortrait: Bool {
#if os(iOS)
    isPhone && verticalSizeClass == .regular
#else
    false
#endif
  }

#if os(iOS)
  /// Phone: turns the video to landscape and back even with the rotation lock on (YouTube's button).
  @ViewBuilder
  private var rotateButton: some View {
    if isPhone {
      Button { toggleRotation() } label: {
        segment(isPhonePortrait ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      .accessibilityLabel(Text("Player_Rotate"))
      .accessibilityIdentifier("player.rotate")
    }
  }

  private func toggleRotation() {
    Journal.log("player", "rotate from portrait=\(isPhonePortrait)")
    let target: UIInterfaceOrientationMask = isPhonePortrait ? .landscapeRight : .portrait
    forcedOrientation = target
    AppDelegate.orientationLock = target
    requestOrientation(target)
    controlsInteraction()
  }

  /// The phone is now physically held the way the button turned it: rotating freely again is safe.
  private func releaseForcedOrientationIfHeld() {
    guard let forced = forcedOrientation else { return }
    let device = UIDevice.current.orientation
    let held = forced == .portrait ? device == .portrait : device.isLandscape
    guard held else { return }
    forcedOrientation = nil
    AppDelegate.orientationLock = .allButUpsideDown
    requestOrientation(.allButUpsideDown)
  }
#endif

  /// The panel plus a tap-catcher over the video that closes it (landscape and iPad; an upright phone uses a sheet).
  @ViewBuilder
  var episodesPanelOverlay: some View {
    if showsEpisodes, isPhonePortrait {
      // Phone upright: a sheet over the lower 57 %, the video stays visible above it; a tap on the video or a swipe
      // down closes it.
      GeometryReader { proxy in
        VStack(spacing: 0) {
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture { closeEpisodes(resume: true) }
            .accessibilityHidden(true)
          PlayerEpisodesPanel(manager: playerManager,
                              onClose: { closeEpisodes(resume: false) },
                              onOpenShow: { openShowPage() },
                              compact: true, asSheet: true)
          .frame(height: EpisodesSheetLayout.sheetHeight(height: proxy.size.height, width: proxy.size.width))
          .swipeToClose(.bottom) { closeEpisodes(resume: true) }
        }
      }
      .ignoresSafeArea(edges: .bottom)
      .motionTransition(.move(edge: .bottom).combined(with: .opacity))
    } else if showsEpisodes {
      GeometryReader { proxy in
        HStack(spacing: 0) {
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture { closeEpisodes(resume: true) }
            .accessibilityHidden(true)
          PlayerEpisodesPanel(manager: playerManager,
                              onClose: { closeEpisodes(resume: false) },
                              onOpenShow: { openShowPage() },
                              compact: isPhone)
            .frame(width: min(370, proxy.size.width * 0.9))
            .padding(12)
            .padding(.top, 20)   // clear of the status bar
            .swipeToClose(.trailing) { closeEpisodes(resume: true) }
        }
        .background(Color.black.opacity(0.25))
      }
      .ignoresSafeArea(edges: [.top, .bottom])
      .motionTransition(.move(edge: .trailing).combined(with: .opacity))
    }
  }

  /// Closes the player (the position is stored on the way out) and opens the show at its episodes. A Mac player
  /// window watches its own navigation for this push and hands the show to the main window.
  private func openShowPage() {
    guard let show = playerManager.showId else { return }
    showsEpisodes = false
    navigationState.player = nil
    navigationState.push(.episodes(show))
  }

  /// «Озвучка», «Качество», «Субтитры»: the same menus as in the Apple TV's bar; AVKit's own button is off
  /// (`OwnMenusAsset`).
  private var menus: [PlayerMenuGroup] {
    PlayerTransportMenu.groups(for: PlayerMenuInput(qualities: playerManager.qualities,
                                                    selectedQuality: playerManager.selectedQuality,
                                                    audioTracks: playerManager.audioOptions,
                                                    selectedAudio: playerManager.selectedAudio,
                                                    subtitleTracks: playerManager.subtitleOptions,
                                                    selectedSubtitle: playerManager.selectedSubtitle))
  }

  /// Every item, under its language when there are several.
  private func menu(_ group: PlayerMenuGroup) -> some View {
    let (title, symbol, identifier): (LocalizedStringKey, String, String) = switch group.kind {
    case .audio: ("Player_Settings_Audio", "waveform", "player.audio")
    case .quality: ("Player_Settings_Quality", "sparkles.tv", "player.quality")
    case .subtitles: ("Player_Settings_Subtitles", "captions.bubble", "player.subtitles")
    }
    var sections: [PlayerMenuSection?] = []
    for item in group.items where !sections.contains(item.section) { sections.append(item.section) }
    return Menu {
      ForEach(sections, id: \.self) { section in
        Section {
          ForEach(group.items.filter { $0.section == section }) { item in
            Toggle(isOn: Binding(get: { item.isChecked }, set: { _ in select(item.action) })) {
              Text(verbatim: Self.name(item.title))
            }
          }
        } header: {
          switch section {
          case .language(let name)?: Text(verbatim: name)
          case .otherLanguages?: Text("Player_Subtitles_OtherLanguages")
          case nil: EmptyView()
          }
        }
      }
    } label: { segment(symbol) }
      .menuStyle(.button)
      .buttonStyle(.plain)
      // Only our glyph: a Mac drew its popup bezel and a chevron beside it.
      .menuIndicator(.hidden)
      // The menu opens upwards and would turn its list over; the order is the Apple TV's.
      .menuOrder(.fixed)
      .foregroundStyle(.white)
      .accessibilityLabel(Text(title))
      .accessibilityValue(Text(verbatim: group.items.first(where: \.isChecked).map { Self.name($0.title) } ?? ""))
      .accessibilityIdentifier(identifier)
      .help(Text(title))
  }

  private func select(_ action: PlayerMenuAction) {
    switch action {
    case .quality(let quality): playerManager.selectQuality(quality)
    case .audio(let index): playerManager.selectAudio(index)
    case .subtitle(let index): playerManager.selectSubtitle(index)
    }
  }

  private static func name(_ title: PlayerMenuTitle) -> String {
    switch title {
    case .audioTrack(let name), .subtitleTrack(let name), .qualityLabel(let name): name
    case .qualityAuto: String(localized: "Quality_Auto")
    default: String(localized: "Player_Settings_Off")
    }
  }

  /// The item ended with nothing to continue with (the "next episode" card, if any, takes precedence).
  private var showsEndCard: Bool {
    playerManager.playbackEnded && playerManager.nextEpisodeOffer == nil && !playerManager.isPictureInPictureActive
  }

  /// «Продолжить с X», the "next episode" card and end card, above the native transport bar. Only they take touches.
  var bottomOverlays: some View {
    VStack(alignment: cardsAtTop ? .center : .trailing, spacing: 12) {
      if !cardsAtTop { Spacer(minLength: 0) }
      if showsEndCard {
        PlayerEndCard(isEpisode: playerManager.isPlayingEpisode,
                      onNextEpisode: playerManager.hasNextEpisode ? { playerManager.playNextEpisodeFromEndCard() } : nil,
                      onReplay: { playerManager.replay() },
                      onClose: { dismiss() })
          .motionTransition(.move(edge: .trailing).combined(with: .opacity))
      } else if let offer = playerManager.nextEpisodeOffer {
        PlayerNextEpisodeCard(offer: offer, compact: cardsAtTop,
                              onWatchNow: { playerManager.watchNextEpisodeNow() },
                              onCancel: { playerManager.dismissNextEpisodeOffer() })
          .motionTransition(.move(edge: .trailing).combined(with: .opacity))
      } else if let offer = playerManager.resumeOffer, !playerManager.isPictureInPictureActive {
        PlayerResumeOfferCard(position: offer,
                              onResume: { playerManager.acceptResumeOffer() },
                              onDismiss: { playerManager.dismissResumeOffer() })
          .motionTransition(.move(edge: .trailing).combined(with: .opacity))
      }
    }
    .frame(maxWidth: cardsAtTop ? 340 : row.maxWidth, maxHeight: .infinity,
           alignment: cardsAtTop ? .top : .bottomTrailing)
    .frame(maxWidth: .infinity)
    .padding(.horizontal, cardsAtTop ? 0 : row.edge)
    // On the line of AVKit's top row (✕, volume).
    .padding(.top, cardsAtTop ? 24 : 0)
    // Over the controls row (kept in place while the row is hidden, so cards do not jump).
    .padding(.bottom, cardsAtTop ? 0 : row.bottom + row.height + (isPhonePortrait ? 60 : 12))
  }

  /// A phone on its side has no room for the cards between AVKit's ⟲ ▶ ⟳ and its bottom block: they go to the top
  /// middle, between AVKit's ✕ / PiP / AirPlay and its volume button.
  private var cardsAtTop: Bool { isPhone && !isPhonePortrait }

  /// Feedback of the double tap gestures; never takes touches and fades after a moment.
  @ViewBuilder
  var gestureHUDOverlay: some View {
    if let hud = playerManager.gestureHUD {
      let isBack: Bool = { if case .seek(let seconds) = hud { return seconds < 0 } else { return false } }()
      HStack {
        if !isBack { Spacer() }
        Group {
          switch hud {
          case .seek(let seconds):
            Label("Player_SeekBack \(abs(seconds))", systemImage: seconds < 0 ? "gobackward" : "goforward")
          }
        }
        .font(.title3.weight(.semibold))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .accessibilityIdentifier("player.hud")
        if isBack { Spacer() }
      }
      .padding(.horizontal, 60)
      .frame(maxHeight: .infinity)
      .allowsHitTesting(false)
      .transition(.opacity)
      .task(id: hud) {
        try? await Task.sleep(for: .milliseconds(700))
        if playerManager.gestureHUD == hud { playerManager.gestureHUD = nil }
      }
    }
  }

}
