//
//  MainHeroView.swift
//  KinoPubAppleClient
//
//  Home's hero (docs/specs/tvos.md §1.2): the unfinished titles of «Я смотрю» (`WatchingLibraryModel`), each a full-screen banner over its art, the latest
//  first (on a TV in focus on launch). One button goes on watching (a long press opens the title's menu), the other
//  opens the title's page, as a tap on the art does. A swipe, or moving past the buttons with the remote, turns to the
//  next banner. Nothing to continue: «Сейчас смотрят» with «Смотреть».
//

import SwiftUI
import KinoPubUI
import KinoPubBackend

struct MainHeroView: View {
  let continueModel: ContinueWatchingModel
  /// Reports the art on screen, so the page behind takes its colours.
  @Binding var artURL: URL?
  @Environment(\.appContext) private var appContext
  @Environment(NavigationState.self) private var navigationState
  @Environment(AuthState.self) private var authState
  @Environment(WatchingLibraryModel.self) private var watching: WatchingLibraryModel?
  @Environment(\.screenInset) private var screenInset
  @Environment(\.chromeMetrics) private var metrics
  @Environment(\.pageGeometry) private var page
  /// The title being opened.
  @State private var openingId: Int?
  /// «Сейчас смотрят» from the snapshot the shelf below keeps: the hero when nothing is being watched.
  @State private var hot = ShelfLoader<[MediaItem]>(snapshot: .init(name: "discover.\(MediaShortcut.hot.rawValue)",
                                                                     maxAge: 7 * 24 * 3600),
                                                     freshFor: 6 * 3600)

  /// The feed's top padding plus the safe area above the hero (on an iPhone the feed itself starts at the very top).
  private var rise: CGFloat { metrics.isFocusDriven ? 180 : 0 }
  private var height: CGFloat { metrics.bannerHeight(on: page) }
  private static let limit = 8

  /// One page of the hero: a title being watched, or one of «Сейчас смотрят».
  private enum Subject: Identifiable {
    /// `left`: episodes not watched yet, of a series.
    case resume(ContinueItem, left: Int?)
    /// Watched too long ago for the history to say where it stopped.
    case watching(WatchingTitle)
    case hot(MediaItem)

    var id: Int {
      switch self {
      case .resume(let item, _): item.id
      case .watching(let title): title.id
      case .hot(let item): item.id
      }
    }
  }

  private var pages: [Subject] {
    if watching?.isPending == true { return [] }
    if let library = watching?.library {
      let started = continueModel.allTitles
      let known = Dictionary(started.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      let titles = library.banner(order: started.map(\.id), limit: Self.limit)
      if !titles.isEmpty {
        return titles.map { title in known[title.id].map { .resume($0, left: title.left) } ?? .watching(title) }
      }
    }
    if !continueModel.items.isEmpty { return continueModel.items.prefix(Self.limit).map { .resume($0, left: nil) } }
    // Not while the titles being watched may still come: the banners would change under the remote.
    guard !continueModel.isFirstLoadPending else { return [] }
    let hot = hot.value ?? []
    let wide = hot.filter { $0.posters.wide?.isEmpty == false }
    return (wide.isEmpty ? hot.prefix(1) : wide.prefix(Self.limit)).map { .hot($0) }
  }

  var body: some View {
    let pages = pages
    VStack(spacing: 0) {
      if !pages.isEmpty {
        HeroPager(pages: pages, height: height, rise: rise, takesFocus: true,
                  art: art, onTurn: { artURL = art($0)?.url }) { banner($0, focus: $1) }
          .onChange(of: pages.first?.id, initial: true) { artURL = pages.first.flatMap(art)?.url }
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier("main.hero")
      } else if isPending {
        skeleton
      }
    }
    .animation(.easeOut(duration: 0.25), value: isPending)
    // No banner to wait for: the start screen goes at once.
    .onChange(of: isPending, initial: true) { _, isPending in
      if !metrics.isFocusDriven, !isPending, self.pages.isEmpty { navigationState.isStarting = false }
    }
    .task(id: watchingKey) {
      await watching?.load(content: appContext.contentService, actions: appContext.actionsService, key: watchingKey)
    }
    // A pull to refresh: «Продолжить» has just brought the fresh history.
    .onChange(of: continueModel.finishedRefresh) {
      Task { await watching?.reload(content: appContext.contentService, actions: appContext.actionsService) }
    }
    .task(id: continueModel.items.isEmpty) {
      // The shelf below loads the same list, so normally this comes from its snapshot.
      guard continueModel.items.isEmpty, hot.value == nil else { return }
      let content = appContext.contentService
      await hot.load(label: "hero.hot") {
        async let movies = try? await content.fetchShelf(shortcut: .hot, type: .movie).items
        async let series = try? await content.fetchShelf(shortcut: .hot, type: .serial).items
        let lists = [await movies, await series]
        guard lists.contains(where: { $0 != nil }) else { throw URLError(.cannotConnectToHost) }
        return ShelfMerge.interleave(lists.map { $0 ?? [] }, id: \.id, limit: 20)
      }
    }
  }

  private var watchingKey: WatchingLibraryModel.ReloadKey {
    .init(playerDismissals: navigationState.playerDismissals, signIns: authState.signInCount)
  }

  /// Nothing to show yet, and either list may still bring something: the hero's skeleton holds its place.
  private var isPending: Bool {
    pages.isEmpty && (watching?.isPending == true || continueModel.isFirstLoadPending || (hot.value == nil && !hot.failed))
  }

  /// The hero's shape while it loads: blank art under the same fades, bars for the title and caption, and two blank
  /// buttons. Nothing in it is focusable (the focus stays in the tab bar until the real hero takes it).
  private var skeleton: some View {
    ZStack(alignment: .bottom) {
      Color.KinoPub.skeleton
        .frame(height: height + rise)
        .frame(maxWidth: .infinity)
        .modifier(HeroArtFades())
      VStack(alignment: metrics.heroIsCentered ? .center : .leading, spacing: metrics.heroSpacing / 2) {
        SkeletonBar(width: metrics.homeHeroTitleSize * 7.4, height: metrics.homeHeroTitleSize * 0.8)
        SkeletonBar(width: metrics.homeHeroTitleSize * 5, height: metrics.heroTextSize)
        HStack(spacing: metrics.isFocusDriven ? 24 : 10) {
          SkeletonBar(width: metrics.heroPillHeight * 4.5, height: metrics.heroPillHeight)
          SkeletonBar(width: metrics.heroPillHeight * (metrics.isFocusDriven ? 3.3 : 1), height: metrics.heroPillHeight)
        }
        .padding(.top, 12)
      }
      .padding(.horizontal, screenInset)
      .padding(.bottom, metrics.isFocusDriven ? 32 : metrics.heroBottomInset)
      .frame(maxWidth: .infinity, alignment: metrics.heroIsCentered ? .center : .leading)
    }
    .frame(height: height, alignment: .bottom)
    .frame(maxWidth: .infinity)
    .loadingPlaceholder(title: "Hero_ContinueWatching", identifier: "main.hero.loading")
    .transition(.opacity)
  }

  private func art(_ subject: Subject) -> PageArt? {
    switch subject {
    case .resume(let item, _):
      PageArt(item.entry.item.posters) ?? PageArt(item.heroArtURL?.absoluteString)
    case .watching(let title):
      PageArt(title.posters)
    case .hot(let item):
      PageArt(item)
    }
  }

  private func banner(_ subject: Subject, focus: FocusState<HeroTarget<Int>?>.Binding) -> some View {
    let page = pageRoute(subject)
    return ZStack {
      if !metrics.isFocusDriven {
        NavigationLink(value: page ?? titleRoute(subject)) {
          Color.clear.contentShape(Rectangle()).artworkLift(cornerRadius: 0)
        }
        .cardButtonStyle()
        .opensTitle(subject.id)
        .accessibilityHidden(true)
      }
      VStack(alignment: metrics.heroIsCentered ? .center : .leading, spacing: metrics.heroSpacing) {
        text(subject)
          .allowsHitTesting(false)
        HStack(spacing: metrics.isFocusDriven ? 24 : 10) {
          mainButton(subject, isLast: page == nil)
            .focused(focus, equals: HeroTarget(page: subject.id))
          if let page {
            NavigationLink(value: page) {
              lastPill(BannerPill(title: Text(isSeries(subject) ? "Hero_AboutSeries" : "Hero_AboutMovie"),
                                  systemImage: metrics.isFocusDriven ? nil : "info", isRound: !metrics.isFocusDriven,
                                  isMain: false))
            }
            .focused(focus, equals: HeroTarget(page: subject.id, isSecond: true))
            .accessibilityIdentifier("main.hero.about")
          }
        }
      }
      .padding(metrics.heroIsCentered ? .horizontal : .leading, screenInset)
      .padding(.bottom, metrics.heroBottomInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: metrics.heroIsCentered ? .bottom : .bottomLeading)
    }
  }

  @ViewBuilder
  private func mainButton(_ subject: Subject, isLast: Bool) -> some View {
    let pill = BannerPill(title: pillTitle(subject), systemImage: "play.fill", isBusy: openingId == subject.id)
    switch subject {
    case .resume(let item, _):
      Button { play(item) } label: { if isLast { lastPill(pill) } else { pill } }
        .accessibilityLabel(Text(verbatim: "\(item.displayTitle), \(primarySpoken(item))"))
        .accessibilityIdentifier("main.hero.continue")
        .titleActions(item.titleMenu)
    case .watching(let title):
      Button { play(title) } label: { if isLast { lastPill(pill) } else { pill } }
        .accessibilityLabel(Text(verbatim: "\(title.card.localizedTitle), \(String(localized: "Hero_Continue"))"))
        .accessibilityIdentifier("main.hero.continue")
        .titleActions(TitleMenu(subject: TitleSubject(id: title.id, isSeries: title.left != nil,
                                                      title: title.card.localizedTitle, isStarted: true),
                                idPrefix: "watching", stopsWatching: true))
    case .hot(let item):
      Button { watch(item) } label: { if isLast { lastPill(pill) } else { pill } }
        .accessibilityIdentifier("main.hero.watch")
        .posterContextMenu(for: item)
    }
  }

  /// The last button reaches the edge of the page, so the next banner is right beside it for the remote.
  @ViewBuilder
  private func lastPill(_ pill: BannerPill) -> some View {
    if metrics.isFocusDriven {
      pill
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    } else {
      pill
    }
  }

  /// Where the second button leads; nil when the main one already opens the page (a series from «Сейчас смотрят»).
  private func pageRoute(_ subject: Subject) -> AppRoute? {
    switch subject {
    case .resume(let item, _): .detailsById(item.id)
    case .watching(let title): .detailsById(title.id)
    case .hot(let item): Self.movieTypes.contains(item.type) ? .details(item) : nil
    }
  }

  private func titleRoute(_ subject: Subject) -> AppRoute {
    switch subject {
    case .resume(let item, _): .detailsById(item.id)
    case .watching(let title): .detailsById(title.id)
    case .hot(let item): .details(item)
    }
  }

  private func isSeries(_ subject: Subject) -> Bool {
    switch subject {
    case .resume(let item, _): item.entry.isSeries
    case .watching(let title): title.left != nil
    case .hot(let item): !Self.movieTypes.contains(item.type)
    }
  }

  private func text(_ subject: Subject) -> some View {
    VStack(alignment: metrics.heroIsCentered ? .center : .leading, spacing: metrics.isFocusDriven ? 12 : 8) {
      // A title being watched needs no label: the button says «Продолжить», and so does the row right below.
      if case .hot = subject {
        Text("Shelf_Hot")
          .font(.callout.weight(.semibold))
          .foregroundStyle(.white.opacity(0.7))
      } else if let left = left(subject), left > 0 {
        Text("Library_Watching_Left \(left)")
          .font(.callout.weight(.semibold))
          .foregroundStyle(.white.opacity(0.7))
          .accessibilityIdentifier("main.hero.left")
      }
      Text(verbatim: title(subject))
        .font(.system(size: metrics.homeHeroTitleSize, weight: .heavy))
        .foregroundStyle(.white)
        .lineLimit(metrics.isFocusDriven ? 1 : 3)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(metrics.heroIsCentered ? .center : .leading)
        .shadow(color: .black.opacity(metrics.isFocusDriven ? 0 : 0.35), radius: 12, y: 2)
      if let caption = caption(subject) {
        caption
          .font(.system(size: metrics.heroTextSize, weight: .medium))
          .foregroundStyle(.white.opacity(0.85))
          .lineLimit(1)
      }
      if case .resume(let item, _) = subject, let progress = item.progress, progress > 0 {
        let height: CGFloat = metrics.isFocusDriven ? 6 : 4
        ProgressLine(progress: progress, height: height)
          .frame(width: metrics.isFocusDriven ? 520 : 200, height: height)
          .clipShape(Capsule())
          .padding(.top, metrics.isFocusDriven ? 0 : 4)
      }
    }
    .frame(maxWidth: metrics.heroTextWidth, alignment: metrics.heroIsCentered ? .center : .leading)
  }

  private func left(_ subject: Subject) -> Int? {
    switch subject {
    case .resume(_, let left): left
    case .watching(let title): title.left
    case .hot: nil
    }
  }

  private func pillTitle(_ subject: Subject) -> Text {
    switch subject {
    case .resume(let item, _): Text(verbatim: primaryTitle(item))
    case .watching: Text("Hero_Continue")
    case .hot: Text("Hero_Watch")
    }
  }

  private func title(_ subject: Subject) -> String {
    switch subject {
    case .resume(let item, _): item.displayTitle
    case .watching(let title): title.card.localizedTitle
    case .hot(let item): item.localizedTitle
    }
  }

  /// «С2 · Э4 · осталось 24 мин» for a title being watched; «2019 · сериал» for one from «Сейчас смотрят».
  private func caption(_ subject: Subject) -> Text? {
    switch subject {
    case .resume(let item, _):
      return Text(verbatim: item.caption())
    case .watching:
      return nil
    case .hot(let item):
      let kind = MediaType(rawValue: item.type).map { Text($0.singularTitle) }
      switch (item.year > 0, kind) {
      case (true, let kind?): return Text("\(String(item.year)) · \(kind)")
      case (true, nil): return Text(verbatim: String(item.year))
      case (false, let kind?): return kind
      case (false, nil): return nil
      }
    }
  }

  private func primaryTitle(_ item: ContinueItem) -> String {
    guard let label = item.episodeLabel else { return String(localized: "Hero_Continue") }
    return String(localized: "MediaItem_Resume \(label)")
  }

  /// VoiceOver: the episode spelled out («Продолжить: сезон 2, серия 4»).
  private func primarySpoken(_ item: ContinueItem) -> String {
    guard let episode = item.episode else { return String(localized: "Hero_Continue") }
    return String(localized: "MediaItem_ResumeLong \(EpisodeLabel.inline(season: episode.season, episode: episode.episode))")
  }

  private func play(_ item: ContinueItem) {
    guard openingId == nil else { return }
    openingId = item.id
    Task {
      await navigationState.play(item, content: appContext.contentService)
      openingId = nil
    }
  }

  /// The episode after the last watched one (the server knows it); a series without one opens its page.
  private func play(_ title: WatchingTitle) {
    guard openingId == nil else { return }
    openingId = title.id
    Task {
      defer { openingId = nil }
      guard title.left != nil else {
        return await navigationState.play(id: title.id, episode: nil, content: appContext.contentService)
      }
      if let watch = try? await appContext.actionsService.fetchWatchMark(id: title.id, video: nil, season: nil),
         let next = NewEpisodesResolver.summary(showId: title.id, watch: watch)?.next {
        await navigationState.play(id: title.id, episode: EpisodeKey(season: next.season, episode: next.episode),
                                   content: appContext.contentService)
      } else {
        navigationState.mainRoutes.append(.detailsById(title.id))
      }
    }
  }

  /// A movie starts at once; a series opens its page to pick the episode (and so does a movie whose details fail).
  private func watch(_ item: MediaItem) {
    guard openingId == nil else { return }
    guard Self.movieTypes.contains(item.type) else {
      navigationState.mainRoutes.append(.details(item))
      return
    }
    openingId = item.id
    Task {
      defer { openingId = nil }
      if let loaded = await ContinueDetailsCache.shared.details(for: item.id, content: appContext.contentService) {
        navigationState.player = PlayerPresentation(item: loaded, watchMode: .media)
      } else {
        navigationState.mainRoutes.append(.details(item))
      }
    }
  }

  private static let movieTypes: Set<String> = ["movie", "documovie", "3D", "concert"]
}
