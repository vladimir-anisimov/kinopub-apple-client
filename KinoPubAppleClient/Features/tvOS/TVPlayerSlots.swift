//
//  TVPlayerSlots.swift
//  KinoPubAppleClient
//
//  The title player's own items in the Apple TV transport bar (docs/specs/tvos.md §1.5): the shared
//  PlayerTransportMenu / PlayerPrompts drawn as UIMenu / UIAction, one level deep as AVKit wants. No logic of its
//  own: what to offer comes from KinoPubPlayer, what to do from PlayerManager.
//

#if os(tvOS)
import AVKit
import SwiftUI
import KinoPubUI
import KinoPubPlayer

@MainActor
final class TVPlayerSlots {
  var onOpenShow: () -> Void = {}
  private weak var manager: PlayerManager?
  private weak var controller: AVPlayerViewController?
  /// What is on screen: reassigning closes an open menu, so the bar is rebuilt only when this changes.
  private var shownGroups: [PlayerMenuGroup]?
  private var shownNext = false
  private var shownPrompt: PlayerPrompt??
  /// Whether the info card offers the next episode.
  private var infoOffersNext: Bool?

  func install(on controller: AVPlayerViewController, manager: PlayerManager) {
    self.controller = controller
    self.manager = manager
    manager.loadInfo()
    if manager.showId != nil { controller.customInfoViewControllers = [episodesTab(manager)] }
    let defaults = UserDefaults.standard
    controller.allowsPictureInPicturePlayback = defaults.bool(forKey: PlayerButtonFlags.pictureInPictureKey)
    controller.speeds = []
    update(controller, manager: manager)
  }

  func update(_ controller: AVPlayerViewController, manager: PlayerManager) {
    let groups = PlayerTransportMenu.groups(for: Self.input(from: manager))
    if groups != shownGroups || manager.hasNextEpisode != shownNext {
      shownGroups = groups
      shownNext = manager.hasNextEpisode
      controller.transportBarCustomMenuItems = (shownNext ? [nextItem()] : []) + groups.map(menu)
        + (manager.showId == nil ? [] : [episodesItem()])
    }
    if infoOffersNext != manager.hasNextEpisode {
      infoOffersNext = manager.hasNextEpisode
      controller.infoViewActions = infoActions(offersNext: manager.hasNextEpisode)
    }
    let prompt = PlayerPrompts.current(PlayerPromptInput(hasNextOffer: manager.nextEpisodeOffer != nil,
                                                         playbackEnded: manager.playbackEnded,
                                                         hasNextEpisode: manager.hasNextEpisode,
                                                         resumeOffer: manager.resumeOffer))
    if shownPrompt == nil || shownPrompt! != prompt {
      shownPrompt = .some(prompt)
      controller.contextualActions = prompt.map(actions) ?? []
    }
  }

  static func input(from manager: PlayerManager) -> PlayerMenuInput {
    PlayerMenuInput(qualities: manager.qualities,
                    selectedQuality: manager.selectedQuality,
                    audioTracks: manager.audioOptions,
                    selectedAudio: manager.selectedAudio,
                    subtitleTracks: manager.subtitleOptions,
                    selectedSubtitle: manager.selectedSubtitle)
  }

  // MARK: - Under the video

  /// The buttons of the system's info card; it needs none of its own («From Beginning» otherwise).
  private func infoActions(offersNext: Bool) -> [UIAction] {
    guard offersNext else { return [] }
    return [UIAction(title: String(localized: "Player_NextEpisode"), image: Self.infoSymbol("forward.end.fill")) { [weak self] _ in
      self?.manager?.skipToNextEpisode()
    }]
  }

  /// The card stretches a symbol to the height of its button: drawn on a larger clear square it stays the size of the
  /// words beside it, and both symbols take the same room.
  private static func infoSymbol(_ name: String) -> UIImage? {
    let configuration = UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
    guard let symbol = UIImage(systemName: name, withConfiguration: configuration) else { return nil }
    let side: CGFloat = 40
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
      symbol.draw(at: CGPoint(x: (side - symbol.size.width) / 2, y: (side - symbol.size.height) / 2))
    }.withRenderingMode(.alwaysTemplate)
  }

  private func episodesTab(_ manager: PlayerManager) -> UIViewController {
    let tab = PlayerEpisodesTab(manager: manager) { [weak self] in self?.closeInfo() }
    let hosting = UIHostingController(rootView: tab)
    hosting.title = String(localized: "Player_Episodes")
    hosting.view.backgroundColor = .clear
    hosting.preferredContentSize = CGSize(width: 0, height: PlayerEpisodesTab.height)
    return hosting
  }

  /// AVKit has no call to close the panel: the controls go for a moment and take it with them.
  private func closeInfo() {
    controller?.showsPlaybackControls = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.controller?.showsPlaybackControls = true }
  }

  // MARK: - Drawing

  private func nextItem() -> UIAction {
    UIAction(title: String(localized: "Player_NextEpisode"), image: UIImage(systemName: "forward.end.fill")) { [weak self] _ in
      self?.manager?.skipToNextEpisode()  // mid-episode it keeps the position, not "watched"
    }
  }

  private func episodesItem() -> UIAction {
    UIAction(title: String(localized: "Player_Episodes"), image: UIImage(systemName: "list.bullet")) { [weak self] _ in
      self?.showEpisodes()
    }
  }

  private func menu(_ group: PlayerMenuGroup) -> UIMenuElement {
    let menu = UIMenu(title: Self.title(group.title), image: UIImage(systemName: Self.symbol(group.kind)),
                      children: sections(of: group.items))
    // The bar's icon says which track is on without opening the menu.
    if group.kind == .audio || group.kind == .subtitles { menu.subtitle = group.items.first(where: \.isChecked).map { Self.title($0.title) } }
    return menu
  }

  /// Items under their headings (languages), in place: AVKit shows inline menus as sections.
  private func sections(of items: [PlayerMenuItem]) -> [UIMenuElement] {
    var names: [PlayerMenuSection?] = []
    for item in items where !names.contains(item.section) { names.append(item.section) }
    guard names.contains(where: { $0 != nil }) else { return items.map(action) }
    return names.map { name in
      UIMenu(title: name.map(Self.title) ?? "", options: .displayInline, children: items.filter { $0.section == name }.map(action))
    }
  }

  private func action(_ item: PlayerMenuItem) -> UIAction {
    UIAction(title: Self.title(item.title),
             state: item.isChecked ? .on : .off) { [weak self] _ in
      self?.perform(item.action)
    }
  }

  private func actions(_ prompt: PlayerPrompt) -> [UIAction] {
    switch prompt {
    case .resumeOffer(let position):
      let clock = MediaItemDescriptionCard.clock(position)
      return [UIAction(title: String(localized: "Player_ResumeFrom \(clock)"),
                       identifier: UIAction.Identifier("player.resumeOffer")) { [weak self] _ in
        self?.manager?.acceptResumeOffer()
      }]
    case .nextEpisode:
      return [UIAction(title: String(localized: "Player_NextEpisode")) { [weak self] _ in
        self?.manager?.watchNextEpisodeNow()
      }]
    case .endCard(let canPlayNext):
      var list = [UIAction(title: String(localized: "Player_WatchAgain")) { [weak self] _ in self?.manager?.replay() }]
      if canPlayNext {
        list.append(UIAction(title: String(localized: "Player_NextEpisode")) { [weak self] _ in
          self?.manager?.playNextEpisodeFromEndCard()
        })
      }
      return list
    }
  }

  private func perform(_ action: PlayerMenuAction) {
    guard let manager else { return }
    switch action {
    case .quality(let quality): manager.selectQuality(quality)
    case .audio(let index): manager.selectAudio(index)
    case .subtitle(let index): manager.selectSubtitle(index)
    }
  }

  /// The episodes list over the video (the shared panel). Not full screen: that would take the player off screen
  /// and pause it.
  private func showEpisodes() {
    guard let manager, let controller else { return }
    manager.loadEpisodesForPanel()
    weak var host: UIViewController?
    let close: () -> Void = { host?.dismiss(animated: true) }
    // The one-line header: Back closes the panel (no «Готово»), «Страница сериала» sits beside the title.
    let panel = PlayerEpisodesPanel(manager: manager, onClose: close,
                                    onOpenShow: { [weak self] in close(); self?.onOpenShow() }, compact: true)
      .frame(width: 760)
      .padding(60)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    let hosting = UIHostingController(rootView: panel)
    hosting.view.backgroundColor = UIColor.black.withAlphaComponent(0.55)
    hosting.modalPresentationStyle = .overFullScreen
    host = hosting
    // After the transport menu has gone, from whatever is on top (the player is embedded, not presented).
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
      var top = controller.view.window?.rootViewController ?? controller
      while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
      top.present(hosting, animated: true)
    }
  }

  // MARK: - Words

  static func title(_ section: PlayerMenuSection) -> String {
    switch section {
    case .language(let name): name
    case .otherLanguages: String(localized: "Player_Subtitles_OtherLanguages")
    }
  }

  static func title(_ title: PlayerMenuTitle) -> String {
    switch title {
    case .quality: String(localized: "Player_Settings_Quality")
    case .qualityAuto: String(localized: "Quality_Auto")
    case .qualityLabel(let label): label
    case .audio: String(localized: "Player_Settings_Audio")
    case .audioTrack(let title): title
    case .subtitles: String(localized: "Player_Settings_Subtitles")
    case .subtitlesOff: String(localized: "Player_Settings_Off")
    case .subtitleTrack(let title): title
    }
  }

  private static func symbol(_ kind: PlayerMenuGroup.Kind) -> String {
    switch kind {
    // Not the waveform: the system's own sound button beside it has that.
    case .audio: "person.wave.2"
    case .subtitles: "captions.bubble"
    case .quality: "sparkles.tv"
    }
  }
}
#endif
