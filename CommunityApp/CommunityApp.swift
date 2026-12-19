import SwiftUI

@main
struct CommunityApp: App {
    @StateObject private var store = CommunityStore()
    @StateObject private var forumStore = ForumStore()
    @State private var selectedTab = 0
    @AppStorage(TabBarSettings.hiddenTabsKey)
    private var hiddenTabsRaw = ""
    @AppStorage(LanguageSettings.key)
    private var language = "system"
    @AppStorage(ThemeStore.selectedKey)
    private var themeID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customThemesJSON = "[]"
    // Observed so global text-widget edits in a half sheet
    // re-render the list behind it live.
    @AppStorage(GlobalTextStyleSettings.key)
    private var globalTextStylesJSON = "{}"
    @AppStorage(GlobalListStyleSettings.key)
    private var globalListStyleJSON = "{}"
    @AppStorage(GlobalTextOrderSettings.key)
    private var globalTextOrderJSON = "[]"
    @State private var themePreviewTick = 0
    private var theme: AppTheme {
        _ = themePreviewTick
        return ThemeStore.current(selectedID: themeID,
                           customJSON: customThemesJSON,
                           globalJSON: globalTextStylesJSON,
                           listStyleJSON: globalListStyleJSON,
                           textOrderJSON: globalTextOrderJSON)
    }
    init() { WebViewModel.warmUp() }
    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                if TabBarSettings.isVisible(0, hiddenTabsRaw) {
                    ContentView(selectedTab: $selectedTab)
                        .tabItem { Label("커뮤니티", systemImage: "person.3.fill") }
                        .tag(0)
                }
                if TabBarSettings.isVisible(1, hiddenTabsRaw) {
                    FavoriteForumsView()
                        .tabItem { Label("즐겨찾기", systemImage: "star.fill") }
                        .tag(1)
                }
                if TabBarSettings.isVisible(2, hiddenTabsRaw) {
                    HistoryView()
                        .tabItem { Label("기록", systemImage: "clock.arrow.circlepath") }
                        .tag(2)
                }
                // Settings always stays so hidden tabs can
                // be brought back.
                SettingsView()
                    .tabItem { Label("설정", systemImage: "gearshape") }
                    .tag(3)
            }
            .onChange(of: hiddenTabsRaw) { _, raw in
                // If the selected tab was just hidden, move
                // to the first visible one (Settings at worst).
                if !TabBarSettings.isVisible(selectedTab, raw) {
                    selectedTab = TabBarSettings
                        .firstVisibleTab(raw)
                }
            }
            .onAppear {
                if !TabBarSettings.isVisible(selectedTab,
                                             hiddenTabsRaw) {
                    selectedTab = TabBarSettings
                        .firstVisibleTab(hiddenTabsRaw)
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: .themePreviewOverrideChanged)) { _ in
                themePreviewTick += 1
            }
            .tint(theme.accent)
            .preferredColorScheme(theme.scheme)
            .environment(\.appTheme, theme)
            .environment(\.locale,
                         LanguageSettings.locale(for: language))
            .environmentObject(store)
            .environmentObject(forumStore)
            .copyToast()
        }
    }
}
