//
//  NewEpisodesShelf.swift
//  KinoPubAppleClient
//

import SwiftUI
import KinoPubUI
import KinoPubBackend
import KinoPubLogging
import OSLog

/// One show with unwatched episodes after the one the user stopped at.
struct NewEpisodesEntry: Identifiable, Hashable, Codable {
  let item: MediaItem
  let summary: NewEpisodesSummary
  var id: Int { item.id }
}

/// Shows the user really watches that got episodes since (`NewEpisodesResolver.isOwn` / `hasNews`).
/// Kept light for a flaky backend: bounded candidates, three requests at a time, nothing retried.
@MainActor
@Observable
final class NewEpisodesModel {

  private(set) var entries: [NewEpisodesEntry] = []
  private var loadedToken: ContinueReloadKey?
  /// The latest pull-to-refresh token whose load has finished (or was cancelled).
  private(set) var finishedRefresh = 0

  private let snapshot = SnapshotCache<[NewEpisodesEntry]>(name: "newEpisodes.own", maxAge: 3 * 24 * 3600)

  init() {
    if let saved = snapshot.load(accountKey: RecoAccountEpoch.current()) { entries = saved.value }
  }

  /// «Не смотрю»: the server has forgotten the show.
  func remove(_ id: Int) {
    withAnimation(.snappy) { entries.removeAll { $0.id == id } }
    snapshot.save(entries, accountKey: RecoAccountEpoch.current())
  }

  private static let maxCandidates = 16
  private static let maxFolders = 3
  private static let concurrency = 3

  func load(content: VideoContentService, actions: UserActionsService, token: ContinueReloadKey, force: Bool = false) async {
    guard force || loadedToken != token else { return }
    // Pull to refresh waits for this.
    defer { finishedRefresh = max(finishedRefresh, token.refresh) }
    // After the player closed, "Continue watching" refetches the history a moment later: wait for that one. Otherwise
    // the history is shared with it, so there is nothing to wait for.
    let afterPlayer = loadedToken != nil && token.playerDismissals != loadedToken?.playerDismissals
    if afterPlayer { try? await Task.sleep(for: .seconds(2)) }
    guard !Task.isCancelled else { return }

    // Optional and slow: background priority (takes turns, quiet while the server struggles).
    let found: [NewEpisodesEntry]? = await RequestPriority.runInBackground { () -> [NewEpisodesEntry]? in
      var candidates: [Int: (item: MediaItem?, lastSeen: Int?)] = [:]
      var order: [Int] = []
      func add(_ id: Int, item: MediaItem?, lastSeen: Int?) {
        if candidates[id] == nil { order.append(id); candidates[id] = (item, lastSeen) }
        else if candidates[id]?.item == nil, let item { candidates[id] = (item, candidates[id]?.lastSeen) }
      }

      var seenAt: [Int: Int] = [:]
      // A sick server fails every request: then nothing is known and the saved shelf must stay as it is (an empty
      // answer would wipe it and its snapshot).
      var reachedServer = false
      let history = try? await SharedHistory.fetch(content: content, fresh: force)
      if history != nil { reachedServer = true }
      var rows = history ?? []
      if let history, let more = try? await SharedHistory.fetchSecondPage(content: content, firstPage: history) { rows += more }
      // Rows are per episode, the newest first.
      for entry in rows where entry.isSeries && seenAt[entry.item.id] == nil { seenAt[entry.item.id] = entry.lastSeen }
      // The server already knows which started shows have unwatched episodes: one request, and shows outside the
      // history are found too.
      if let serials = try? await actions.fetchWatchingSerials() {
        reachedServer = true
        // It lists every show ever opened, if only for a few seconds: the user's own ones, the latest watched first.
        let own = serials.filter {
          $0.new > 0 && NewEpisodesResolver.isOwn(watched: $0.watched, inHistory: seenAt[$0.id] != nil)
        }
        for serial in own.sorted(by: { seenAt[$0.id] ?? 0 > seenAt[$1.id] ?? 0 }) {
          add(serial.id, item: nil, lastSeen: seenAt[serial.id])
        }
      } else {
        // Older server / request failed: history, then the newest bookmark folders.
        for (id, lastSeen) in seenAt.sorted(by: { $0.value > $1.value }) { add(id, item: nil, lastSeen: lastSeen) }
        if let folders = try? await content.fetchBookmarks().items {
          for folder in folders.sorted(by: { $0.updated > $1.updated }).prefix(Self.maxFolders) {
            guard let items = try? await content.fetchBookmarkItems(id: "\(folder.id)").items else { continue }
            for item in items where MediaType(rawValue: item.type)?.kind == .series { add(item.id, item: item, lastSeen: seenAt[item.id]) }
          }
        }
      }
      guard !Task.isCancelled, reachedServer else { return nil }

      let ids = order.prefix(Self.maxCandidates)
      var result: [NewEpisodesEntry] = []
      await withTaskGroup(of: NewEpisodesEntry?.self) { group in
        var pending = ids[...]
        func startNext() {
          guard let id = pending.popFirst() else { return }
          let seed = candidates[id]
          group.addTask {
            guard let watch = try? await actions.fetchWatchMark(id: id, video: nil, season: nil),
                  var summary = NewEpisodesResolver.summary(showId: id, watch: watch) else { return nil }
            let item: MediaItem
            if let known = seed?.item { item = known }
            else if let loaded = await ContinueDetailsCache.shared.details(for: id, content: content) { item = loaded }
            else { return nil }
            guard NewEpisodesResolver.hasNews(updatedAt: item.updatedAt, lastSeen: seed?.lastSeen, now: .now) else { return nil }
            summary.isFresh = NewEpisodesResolver.isFresh(updatedAt: item.updatedAt, lastSeen: seed?.lastSeen)
            return NewEpisodesEntry(item: item, summary: summary)
          }
        }
        for _ in 0..<Self.concurrency { startNext() }
        for await entry in group {
          if let entry { result.append(entry) }
          startNext()
        }
      }
      return Task.isCancelled ? nil : result
    }
    guard let result = found else { return }
    // Fresh updates first, then by how many episodes are waiting.
    entries = result.sorted {
      if $0.summary.isFresh != $1.summary.isFresh { return $0.summary.isFresh }
      return $0.summary.unwatched > $1.summary.unwatched
    }
    loadedToken = token
    snapshot.save(entries, accountKey: RecoAccountEpoch.current())
    Logger.app.info("New episodes: \(result.count, privacy: .public) shows")
  }
}

struct NewEpisodesShelf: View {
  @Environment(\.screenInset) private var screenInset
  @Environment(\.chromeMetrics) private var metrics

  /// Owned by Home, which also hands it to the «Все» screen.
  var model: NewEpisodesModel
  @Environment(NavigationState.self) private var navigationState: NavigationState
  @Environment(\.horizontalSizeClass) private var sizeClass
  let content: VideoContentService
  let actions: UserActionsService
  var reloadToken: Int = 0
  /// Shows already offered by "Continue watching" are not repeated here.
  var hiddenIds: Set<Int> = []

  private var key: ContinueReloadKey {
    ContinueReloadKey(refresh: reloadToken, playerDismissals: navigationState.playerDismissals)
  }

  private var visible: [NewEpisodesEntry] { model.entries.filter { !hiddenIds.contains($0.id) || $0.summary.isFresh } }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Color.clear.frame(height: 0)
        .task(id: key) { await model.load(content: content, actions: actions, token: key) }
      if !visible.isEmpty {
        ShelfHeader(title: "NewEpisodes_Title", seeAll: .newEpisodes, seeAllIdentifier: "main.newEpisodes.all",
                    count: visible.count,
                    cardsWidth: CGFloat(visible.count) * (metrics.posterWidth + metrics.cardSpacing))
        ScrollView(.horizontal) {
          LazyHStack(alignment: .top, spacing: metrics.cardSpacing) {
            ForEach(visible) { entry in
              NavigationLink(value: AppRoute.details(entry.item)) {
                NewEpisodesCard(entry: entry, extras: [
                  .custom("hideShelf", "NewEpisodes_HideShelf", "rectangle.stack.badge.minus") { hideShelf() },
                ])
                .frame(width: metrics.posterWidth)
                .reportsShelfFocus()
              }
                .cardButtonStyle()
                .opensTitle(entry.id)
            }
          }
          .padding(.horizontal, screenInset)
          .padding(.top, metrics.cardFocusRoom)
        }
        .scrollIndicators(.never)
        .shelfScrollClip()
        .newEpisodesMarks()
        .accessibilityIdentifier("main.newEpisodes")
        .padding(.bottom, 12)
      }
    }
    .shelfArea()
    .onStoppedWatching { model.remove($0) }
  }

  /// Turns the whole shelf off (a Profile switch brings it back).
  private func hideShelf() {
    withAnimation { UserDefaults.standard.set(false, forKey: AppFeatureFlags.showNewEpisodesKey) }
  }
}

/// A show's poster with «+3» and which episode is next.
private struct NewEpisodesCard: View {
  let entry: NewEpisodesEntry
  let extras: [TitleAction]

  var body: some View {
    // The card's own menu («Не смотрю», hide the shelf), not the poster's.
    ContentItemView(mediaItem: entry.item, showsKind: false, showsMenu: false, showsQuality: false,
                    caption: Text(NewEpisodesCaption.text(entry))
                      .fontWeight(.semibold)
                      .foregroundStyle(entry.summary.isFresh ? Color.KinoPub.text : Color.KinoPub.subtitle),
                    cornerBadge: Text("+\(entry.summary.unwatched)"))
      .showsArtInFocus(entry.item)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: "\(entry.item.localizedTitle), +\(entry.summary.unwatched), "
        + EpisodeLabel.full(season: entry.summary.next.season, episode: entry.summary.next.episode)))
      .accessibilityValue(Text.cardValue(nil, ratings: TitleRatings(entry.item)))
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier("main.newEpisodes.card")
      .titleActions(entry.titleMenu(extras: extras))
  }
}

enum NewEpisodesCaption {
  /// "Далее: С3 · Э8" (white when the show was updated after the last view): the card says which episode is next,
  /// the «+N» badge that there are new ones.
  static func text(_ entry: NewEpisodesEntry) -> String {
    String(localized: "NewEpisodes_NextLine \(EpisodeLabel.short(season: entry.summary.next.season, episode: entry.summary.next.episode))")
  }
}

/// «All ›» of «New episodes»: every show with episodes waiting. Uses Home's model (already loaded), else loads its own.
struct NewEpisodesListView: View {
  @Environment(NewEpisodesModel.self) private var shared: NewEpisodesModel?
  @Environment(\.appContext) private var appContext
  @Environment(NavigationState.self) private var navigationState: NavigationState
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.screenInset) private var screenInset
  @Environment(\.chromeMetrics) private var metrics
  @State private var own = NewEpisodesModel()
  @State private var loading = false

  private var model: NewEpisodesModel { shared ?? own }

  var body: some View {
    WallPage(title: Text("NewEpisodes_Title"), firstArt: URL(string: model.entries.first?.item.posters.medium ?? ""),
             art: PageArt.first(of: model.entries.map(\.item)), hasArt: loading || !model.entries.isEmpty) {
      EmptyView()
    } content: {
      if model.entries.isEmpty {
        Group {
          if loading {
            ProgressView().controlSize(.large).padding(.top, 120)
          } else {
            ContentUnavailableView("NewEpisodes_Empty_Title", systemImage: "sparkles.tv",
                                   description: Text("NewEpisodes_Empty_Hint"))
              .padding(.top, 80)
          }
        }
        .frame(maxWidth: .infinity)
      } else {
        LazyVGrid(columns: PosterGrid.columns(sizeClass, metrics: metrics), spacing: PosterGrid.rowSpacing(sizeClass, metrics: metrics)) {
          ForEach(model.entries) { entry in
            NavigationLink(value: AppRoute.details(entry.item)) {
              NewEpisodesCard(entry: entry, extras: [])
            }
            .cardButtonStyle()
            .opensTitle(entry.id)
          }
        }
        .padding(.horizontal, screenInset)
        .padding(.top, metrics.cardFocusRoom)
      }
    }
    .newEpisodesMarks()
    .navigationTitle("NewEpisodes_Title")
    .inlineLargeTitle()
    .accessibilityIdentifier("newEpisodesList")
    .task {
      // Opened without Home's model, or before it finished: load (the shared history makes it cheap).
      guard model.entries.isEmpty else { return }
      loading = true
      await model.load(content: appContext.contentService, actions: appContext.actionsService,
                       token: ContinueReloadKey(refresh: -1, playerDismissals: navigationState.playerDismissals))
      loading = false
    }
  }
}

extension View {
  /// A show with new episodes is not "watched", whatever an older mark says: keep only progress, "N of M" and ↓
  /// (and the "+N" badge keeps the top right corner).
  func newEpisodesMarks() -> some View { modifier(NewEpisodesMarks()) }
}

private struct NewEpisodesMarks: ViewModifier {
  @Environment(\.watchStatus) private var watchStatus
  func body(content: Content) -> some View {
    content.environment(\.watchStatus, watchStatus.hidingWatched())
  }
}

extension NewEpisodesEntry {
  /// Shared title actions (always a series here) plus the shelf's own entries.
  func titleMenu(extras: [TitleAction] = []) -> TitleMenu {
    TitleMenu(subject: TitleSubject(id: item.id, isSeries: true, title: item.localizedTitle),
              idPrefix: "newEpisodes", stopsWatching: true, extras: extras)
  }
}
