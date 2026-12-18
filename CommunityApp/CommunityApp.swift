import SwiftUI

@main
struct CommunityApp: App {
    @StateObject private var store = CommunityStore()
    @StateObject private var forumStore = ForumStore()
    init() { WebViewModel.warmUp() }
    var body: some Scene {
        WindowGroup {
            TabView {
                ContentView()
                    .tabItem { Label("커뮤니티", systemImage: "person.3.fill") }
                FavoriteForumsView()
                    .tabItem { Label("즐겨찾기", systemImage: "star.fill") }
                HistoryView()
                    .tabItem { Label("기록", systemImage: "clock.arrow.circlepath") }
            }
            .environmentObject(store)
            .environmentObject(forumStore)
        }
    }
}
