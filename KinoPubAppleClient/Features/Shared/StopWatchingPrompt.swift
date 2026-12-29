//
//  StopWatchingPrompt.swift
//  KinoPubAppleClient
//
//  «Не смотрю», the same from every card and the title page: asks, clears the title on the server and tells the screens.
//

import SwiftUI
import KinoPubBackend
import KinoPubUI

extension Notification.Name {
  /// The title (`object`: its id) was taken out of what is being watched, on the server.
  static let stoppedWatching = Notification.Name("stoppedWatching")
  /// A title was added to what is being watched from its page.
  static let startedWatching = Notification.Name("startedWatching")
}

extension View {
  func stopWatchingPrompt() -> some View { modifier(StopWatchingPrompt()) }

  func onStoppedWatching(_ remove: @escaping (Int) -> Void) -> some View {
    onReceive(NotificationCenter.default.publisher(for: .stoppedWatching).receive(on: DispatchQueue.main)) { note in
      if let id = note.object as? Int { remove(id) }
    }
  }
}

private struct StopWatchingPrompt: ViewModifier {
  @Environment(\.appContext) private var appContext
  @Environment(NavigationState.self) private var navigationState
  @Environment(ErrorHandler.self) private var errorHandler

  func body(content: Content) -> some View {
    content.alert("Watching_Stop_Title \(navigationState.stoppingWatching?.title ?? "")",
                  isPresented: Binding(get: { navigationState.stoppingWatching != nil },
                                       set: { if !$0 { navigationState.stoppingWatching = nil } }),
                  presenting: navigationState.stoppingWatching) { subject in
      Button("Watching_Stop", role: .destructive) { stop(subject) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Watching_Stop_Message")
    }
  }

  private func stop(_ subject: TitleSubject) {
    Task {
      do {
        try await appContext.actionsService.stopWatching(id: subject.id, isSeries: subject.isSeries)
        await SharedHistory.forget()
        ContinueDetailsCache.shared.remove(subject.id)
        WatchStatusStore.shared.record(id: subject.id, fact: TitleWatchFact(watchedEpisodes: 0, totalEpisodes: 0, watched: false))
        NotificationCenter.default.post(name: .stoppedWatching, object: subject.id)
      } catch {
        errorHandler.setError(error)
      }
    }
  }
}
