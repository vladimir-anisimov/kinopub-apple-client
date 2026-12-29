//
//  TitleNavigation+App.swift
//  KinoPubAppleClient
//

import KinoPubUI

/// «Открыть страницу» / «Выбрать серию» / «Не смотрю» of every card (`TitleActions`): pushed onto the selected tab's stack.
extension NavigationState: TitleNavigator {
  func openPage(_ subject: TitleSubject) { push(subject.item.map { .details($0) } ?? .detailsById(subject.id)) }
  func chooseEpisode(_ subject: TitleSubject) { push(.episodes(subject.id)) }
  func stopWatching(_ subject: TitleSubject) { stoppingWatching = subject }

  /// Each window's own state, so each window keeps its own (equal across re-renders) navigation.
  var titleNavigation: TitleNavigation { TitleNavigation(self) }
}
