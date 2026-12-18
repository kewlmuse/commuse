import SwiftUI

@main
struct CommunityApp: App {
    @StateObject private var store = CommunityStore()
    @StateObject private var forumStore = ForumStore()
    @State private var selectedTab = 0
    init() { WebViewModel.warmUp() }
    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                ContentView(selectedTab: $selectedTab)
                    .tabItem { Label("커뮤니티", systemImage: "person.3.fill") }
                    .tag(0)
                FavoriteForumsView()
                    .tabItem { Label("즐겨찾기", systemImage: "star.fill") }
                    .tag(1)
                HistoryView()
                    .tabItem { Label("기록", systemImage: "clock.arrow.circlepath") }
                    .tag(2)
                SettingsView()
                    .tabItem { Label("설정", systemImage: "gearshape") }
                    .tag(3)
            }
            .environmentObject(store)
            .environmentObject(forumStore)
            .copyToast()
        }
    }
}
