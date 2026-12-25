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
    /// Theme being tried on the running app; non-nil shows
    /// the floating 미리보기 종료 button over every tab.
    @State private var previewingTheme: AppTheme?
    /// Package (bundle / pack / preset) being previewed
    /// on the running app, like previewingTheme.
    @State private var previewingPackage: ImportPackage?
    @State private var previewOptionIndex = 0
    /// Import summary presented when the preview ends.
    @State private var summaryTheme: AppTheme?
    @State private var summaryPackage: ImportPackage?
    private var theme: AppTheme {
        _ = themePreviewTick
        return ThemeStore.current(selectedID: themeID,
                           customJSON: customThemesJSON,
                           globalJSON: globalTextStylesJSON,
                           listStyleJSON: globalListStyleJSON,
                           textOrderJSON: globalTextOrderJSON)
    }
    init() {
        CustomFontStore.registerAll()
        WebViewModel.warmUp()
    }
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
            .onReceive(NotificationCenter.default.publisher(
                for: .themePreviewBegan)) { note in
                if let theme = note.object as? AppTheme {
                    summaryTheme = nil
                    summaryPackage = nil
                    previewingPackage = nil
                    previewingTheme = theme
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: .packPreviewBegan)) { note in
                if let package = note.object as? ImportPackage {
                    summaryTheme = nil
                    summaryPackage = nil
                    previewingTheme = nil
                    previewingPackage = package
                    previewOptionIndex = note.userInfo?[
                        "optionIndex"] as? Int ?? 0
                    // A preset preview filters the community
                    // list; show that tab so it is visible.
                    selectedTab = 0
                }
            }
            // Floating above the whole app (every tab and
            // pushed screen) instead of a toolbar slot only
            // the root list has. The bottom padding clears
            // the tab bar and the post view's bottom bar.
            .overlay(alignment: .bottom) {
                if previewingTheme != nil
                    || previewingPackage != nil {
                    HStack(spacing: 10) {
                        // Several presets / skins in one
                        // package: switch the preview
                        // without ending it.
                        if let package = previewingPackage,
                           package.previewOptions.count > 1 {
                            Menu {
                                ForEach(Array(package
                                    .previewOptions.enumerated()),
                                        id: \.offset) {
                                    index, option in
                                    Button {
                                        previewOptionIndex = index
                                        ThemeStore.setPreviewOption(
                                            package,
                                            optionIndex: index)
                                    } label: {
                                        if index
                                            == previewOptionIndex {
                                            Label(LocalizedStringKey(
                                                option.label),
                                                systemImage:
                                                    "checkmark")
                                        } else {
                                            Text(LocalizedStringKey(
                                                option.label))
                                        }
                                    }
                                }
                            } label: {
                                Label(LocalizedStringKey(
                                    package.previewOptions[
                                        min(previewOptionIndex,
                                            package.previewOptions
                                                .count - 1)].label),
                                      systemImage:
                                        "chevron.up.chevron.down")
                                    .font(.body.weight(.semibold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .background(.regularMaterial,
                                                in: Capsule())
                                    .overlay(Capsule()
                                        .strokeBorder(Color.primary
                                            .opacity(0.15)))
                                    .shadow(color: .black
                                        .opacity(0.25),
                                            radius: 10, y: 4)
                            }
                        }
                        Button {
                            endThemePreview()
                        } label: {
                            Label("미리보기 종료",
                                  systemImage: "xmark")
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(.regularMaterial,
                                            in: Capsule())
                                .overlay(Capsule().strokeBorder(
                                    Color.primary.opacity(0.15)))
                                .shadow(color: .black.opacity(0.25),
                                        radius: 10, y: 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 68)
                }
            }
            .sheet(item: $summaryTheme) { theme in
                ThemeImportView(theme: theme) {
                    ThemeStore.beginPreview(theme)
                }
            }
            .sheet(item: $summaryPackage) { package in
                PackImportView(package: package) { index in
                    previewOptionIndex = index
                    ThemeStore.beginPackPreview(
                        package, optionIndex: index)
                }
            }
            .themedChrome()
            .tint(theme.linkColor ?? theme.accent)
            .preferredColorScheme(theme.scheme)
            .environment(\.appTheme, theme)
            .environment(\.locale,
                         LanguageSettings.locale(for: language))
            .environmentObject(store)
            .environmentObject(forumStore)
            .copyToast()
        }
    }

    private func endThemePreview() {
        let theme = previewingTheme
        let package = previewingPackage
        previewingTheme = nil
        previewingPackage = nil
        ThemeStore.endPreview()
        summaryTheme = theme
        // A saved preset's preview just ends; an import
        // preview ends in its summary.
        summaryPackage = (package?.showsSummary ?? false)
            ? package : nil
    }
}
