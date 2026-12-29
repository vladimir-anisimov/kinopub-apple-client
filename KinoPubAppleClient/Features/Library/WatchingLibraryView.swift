//
//  WatchingLibraryView.swift
//  KinoPubAppleClient
//
//  «Библиотека» › «Я смотрю», as in the owner's mockup: big posters two across with how many episodes are left in the
//  corner, «Все | Сериалы | Кино» floating over their end.
//

import SwiftUI
import KinoPubUI
import KinoPubBackend
import KinoPubLogging
import OSLog

@MainActor
@Observable
final class WatchingLibraryModel {

  static let snapshotName = "library.watching"

  /// nil until something is known.
  private(set) var library: WatchingLibrary?
  private(set) var failed = false

  private let snapshot = SnapshotCache<WatchingLibrary>(name: snapshotName, maxAge: 7 * 24 * 3600)
  private var loadedKey: ReloadKey?
  private var loadedAt: Date?
  /// Home and the library ask at the same time: one load for both, in its own task, so leaving one does not stop it.
  private var running: (key: ReloadKey, task: Task<Void, Never>)?
  /// Bumped by every load: an older answer is dropped.
  private var generation = 0

  /// What makes the list out of date at once.
  struct ReloadKey: Hashable {
    let playerDismissals: Int
    let signIns: Int
  }

  /// Coming back to the tab later than this asks the server again.
  private static let freshFor: TimeInterval = 60

  init() {
    library = snapshot.load(accountKey: RecoAccountEpoch.current())?.value
  }

  /// Nothing is known yet, and it may still come.
  var isPending: Bool { library == nil && !failed }

  func load(content: VideoContentService, actions: UserActionsService, key: ReloadKey) async {
    if let running, running.key == key { return await running.task.value }
    let task = Task { await loadIfNeeded(content: content, actions: actions, key: key) }
    running = (key, task)
    await task.value
    if running?.key == key { running = nil }
  }

  /// false: nothing new was learned (the shown list stays).
  @discardableResult
  func reload(content: VideoContentService, actions: UserActionsService, fresh: Bool = false) async -> Bool {
    generation += 1
    let current = generation
    failed = false
    async let serials = try? actions.fetchWatchingSerials()
    async let followed = try? actions.fetchFollowedSerials()
    async let movies = try? actions.fetchWatchingMovies()
    // Only for the order: the list is right without it.
    async let history = try? SharedHistory.fetch(content: content, fresh: fresh)
    let (shows, liked, films, rows) = await (serials, followed ?? [], movies, history ?? [])
    guard current == generation, !Task.isCancelled else { return false }
    guard shows != nil || films != nil else {
      Logger.app.error("Watching library load failed")
      failed = library == nil
      return false
    }
    // One of the two failed: what was known of it stays.
    let updated = WatchingLibrary(
      series: shows.map { WatchingLibrary.series($0, followed: liked, history: rows) } ?? library?.series ?? [],
      movies: films.map { WatchingLibrary.movies($0, history: rows) } ?? library?.movies ?? [])
    library = updated
    snapshot.save(updated, accountKey: RecoAccountEpoch.current())
    return shows != nil && films != nil
  }

  /// «Не смотрю»: the server has forgotten the title.
  func remove(_ id: Int) {
    withAnimation(.snappy) {
      library?.series.removeAll { $0.id == id }
      library?.movies.removeAll { $0.id == id }
    }
    // An answer on its way still has it.
    generation += 1
    if let library { snapshot.save(library, accountKey: RecoAccountEpoch.current()) }
  }

  private func loadIfNeeded(content: VideoContentService, actions: UserActionsService, key: ReloadKey) async {
    if key == loadedKey, let loadedAt, Date.now.timeIntervalSince(loadedAt) < Self.freshFor { return }
    // Another account may have signed in: nothing of the previous one stays.
    if let loadedKey, loadedKey.signIns != key.signIns { library = nil }
    // The server takes a moment to count what the player has just reported.
    if let loadedKey, loadedKey.playerDismissals != key.playerDismissals {
      try? await Task.sleep(for: .seconds(2))
    }
    if await reload(content: content, actions: actions) {
      loadedKey = key
      loadedAt = .now
    }
  }
}

struct WatchingLibraryView: View {
  let model: WatchingLibraryModel

  @Environment(\.appContext) private var appContext
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.screenInset) private var screenInset
  @Environment(NavigationState.self) private var navigationState
  @Environment(AuthState.self) private var authState
  @Environment(NetworkMonitor.self) private var network
  @State private var kind: Kind = .all

  private enum Kind: Hashable, CaseIterable {
    case all, series, movies
    var title: LocalizedStringKey {
      switch self {
      case .all: "Continue_Filter_All"
      case .series: "Continue_Filter_Series"
      case .movies: "Library_Watching_Movies"
      }
    }
    var emptyTitle: LocalizedStringKey {
      switch self {
      case .all: "Library_Watching_Empty_All"
      case .series: "Library_Watching_Empty_Series"
      case .movies: "Library_Watching_Empty_Movies"
      }
    }
  }

  private var titles: [WatchingTitle] {
    guard let library = model.library else { return [] }
    return switch kind {
    case .all: library.all
    case .series: library.series
    case .movies: library.movies
    }
  }

  private var key: WatchingLibraryModel.ReloadKey {
    .init(playerDismissals: navigationState.playerDismissals, signIns: authState.signInCount)
  }

  var body: some View {
    Group {
      if model.failed {
        ErrorStateView(message: network.isOnline ? "Error_Server" : "Error_Offline") { Task { await reload() } }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView { content }
          // Another list starts from its top.
          .id(kind)
          .overlay(alignment: .bottomTrailing) { kindSwitch }
      }
    }
    .background { PageBackground() }
    .pageRefreshable { await reload() }
    .task(id: key) { await model.load(content: appContext.contentService, actions: appContext.actionsService, key: key) }
    .onReceive(NotificationCenter.default.publisher(for: .networkRestored)) { _ in Task { await reload() } }
  }

  /// «Все | Сериалы | Кино» over the end of the list: the same switch as the library's own at the top.
  private var kindSwitch: some View {
    SegmentSwitch(values: Kind.allCases, selected: $kind, identifierPrefix: "watching.filter", title: \.title)
      .padding(.trailing, 16)
      .padding(.bottom, 10)
  }

  @ViewBuilder
  private var content: some View {
    if model.library != nil, titles.isEmpty {
      MessageStateView(systemImage: "eye", title: kind.emptyTitle, message: "Library_Watching_Empty_Hint",
                       primary: .init("Bookmarks_OpenDiscover", systemImage: "safari",
                                      identifier: "watching.empty.discover") { navigationState.selectedTab = .search },
                       identifier: "watching.empty")
        .frame(minHeight: 420)
    } else {
      LazyVGrid(columns: columns, spacing: 22) {
        if model.library == nil {
          ForEach(0..<6, id: \.self) { _ in WatchingCard(title: nil) }
        } else {
          ForEach(titles) { title in
            NavigationLink(value: AppRoute.detailsById(title.id)) {
              WatchingCard(title: title)
            }
            .cardButtonStyle()
            .opensTitle(title.id)
            .accessibilityIdentifier("watching.poster")
          }
        }
      }
      .padding(.horizontal, sizeClass == .compact ? 12 : screenInset)
      .padding(.top, 6)
      // The last names clear the switch.
      .padding(.bottom, 76)
    }
  }

  private var columns: [GridItem] {
    sizeClass == .compact
      ? Array(repeating: GridItem(.flexible(), spacing: 30, alignment: .top), count: 2)
      : [GridItem(.adaptive(minimum: 170), spacing: 30, alignment: .top)]
  }

  private func reload() async {
    // Its own task: SwiftUI cancels a refresh action when the page redraws.
    await Task { await model.reload(content: appContext.contentService, actions: appContext.actionsService, fresh: true) }.value
  }
}

/// A poster with how many episodes are left on a dark square in its corner, the name centred under it. nil: a skeleton.
private struct WatchingCard: View {
  let title: WatchingTitle?
  @Environment(\.posterContextActions) private var posterActions

  var body: some View {
    let item = title?.card
    VStack(spacing: 8) {
      poster(item)
      // Two lines are kept for every name, so the rows stay even.
      Text(verbatim: item?.localizedTitle ?? " ")
        .font(.system(size: 15))
        .foregroundStyle(Color.KinoPub.text)
        .multilineTextAlignment(.center)
        .lineLimit(2, reservesSpace: true)
        .frame(maxWidth: .infinity)
    }
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label(item))
    .accessibilityHidden(item == nil)
    .modifier(Menu(menu: item.map(menu)))
  }

  private struct Menu: ViewModifier {
    let menu: TitleMenu?
    func body(content: Content) -> some View {
      if let menu { content.titleActions(menu) } else { content }
    }
  }

  private func poster(_ item: MediaItem?) -> some View {
    Color.KinoPub.skeleton
      .aspectRatio(2.0 / 3.0, contentMode: .fit)
      .overlay {
        if let item {
          CachedImage(url: URL(string: item.posters.big.isEmpty ? item.posters.medium : item.posters.big)) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill()
            case .failure: Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary)
            default: Color.clear
            }
          }
        }
      }
      .overlay(alignment: .topTrailing) {
        if let left = title?.left, left > 0 {
          Text(verbatim: "\(left)")
            .font(.system(size: 15, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 30, minHeight: 30)
            .background(Color(white: 0.13).opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(10)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
  }

  private func label(_ item: MediaItem?) -> Text {
    guard let item else { return Text(verbatim: "") }
    guard let left = title?.left, left > 0 else { return Text(verbatim: item.localizedTitle) }
    return Text(verbatim: item.localizedTitle + ", " + String(localized: "Library_Watching_Left \(left)"))
  }

  /// The poster's own menu, but the page opens by id: the card knows only the name and the poster.
  private func menu(_ item: MediaItem) -> TitleMenu {
    let standard = posterActions.menu(for: item)
    var subject = standard.subject
    subject.item = nil
    subject.isStarted = true
    return TitleMenu(subject: subject, idPrefix: "watching", addToBookmarks: standard.addToBookmarks, shareURL: standard.shareURL,
                     stopsWatching: true)
  }
}
