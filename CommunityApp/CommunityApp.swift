import SwiftUI
import Compression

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
    @Environment(\.colorScheme) private var colorScheme
    /// A second import arriving while a preview/summary
    /// is up: held until the user confirms replacing it.
    @State private var pendingReplacement: PendingPreview?
    /// Root-level import surfaces, used only when the
    /// Community tab (the usual import host) is hidden.
    @State private var rootImportConfig: SiteConfig?
    @State private var rootSharedURL: URL?
    @State private var rootImportError: String?

    private struct PendingPreview {
        var theme: AppTheme?
        var package: ImportPackage?
        var optionIndex: Int
        var previousTheme: AppTheme?
        var previousPackage: ImportPackage?
        var previousOptionIndex: Int
        var previousSummaryTheme: AppTheme?
        var previousSummaryPackage: ImportPackage?
    }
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
                    receivePreview(theme: theme, package: nil,
                                   optionIndex: 0)
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: .packPreviewBegan)) { note in
                if let package = note.object as? ImportPackage {
                    receivePreview(
                        theme: nil, package: package,
                        optionIndex: note.userInfo?[
                            "optionIndex"] as? Int ?? 0)
                }
            }
            .onOpenURL { url in
                // ContentView hosts imports when its tab is
                // visible; when the user hid that tab, route
                // here so links/files never silently vanish.
                if !TabBarSettings.isVisible(0, hiddenTabsRaw) {
                    handleRootImportURL(url)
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
                                    .background(previewControlBackground,
                                                in: Capsule())
                                    .foregroundStyle(
                                        previewControlForeground)
                                    .overlay(Capsule()
                                        .strokeBorder(Color.gray
                                            .opacity(0.5)))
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
                                .background(previewControlBackground,
                                            in: Capsule())
                                .foregroundStyle(
                                    previewControlForeground)
                                .overlay(Capsule().strokeBorder(
                                    Color.gray.opacity(0.5)))
                                .shadow(color: .black.opacity(0.25),
                                        radius: 10, y: 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 68)
                    // The exit must stay readable even if
                    // the previewed theme caps Dynamic Type.
                    .dynamicTypeSize(.large...DynamicTypeSize.accessibility2)
                }
            }
            .sheet(item: $summaryTheme) { theme in
                ThemeImportView(theme: theme) {
                    ThemeStore.beginPreview(theme)
                }
            }
            .sheet(item: $summaryPackage) { package in
                PackImportView(package: package,
                               previewOptionIndex: previewOptionIndex) { index in
                    previewOptionIndex = index
                    ThemeStore.beginPackPreview(
                        package, optionIndex: index)
                }
            }
            .sheet(item: $rootImportConfig) { config in
                SiteConfigImportView(config: config)
                    .environmentObject(store)
            }
            .sheet(item: Binding(
                get: { rootSharedURL.map(RootSharedLink.init) },
                set: { rootSharedURL = $0?.url })) { link in
                NavigationStack {
                    CommunityWebView(
                        title: link.url.host ?? "",
                        urlString: link.url.absoluteString,
                        readerMode: rootReaderMode(link.url),
                        recordHistory: rootReaderMode(link.url),
                        readerHideSelectors: rootHideSelectors(link.url))
                }
            }
            .alert("설정을 가져오지 못했습니다", isPresented: Binding(
                get: { rootImportError != nil },
                set: { if !$0 { rootImportError = nil } })) {
                Button("확인", role: .cancel) {
                    rootImportError = nil
                }
            } message: {
                Text(LocalizedStringKey(rootImportError ?? ""))
            }
            .confirmationDialog(
                "미리보기를 교체할까요?",
                isPresented: Binding(
                    get: { pendingReplacement != nil },
                    set: { if !$0 { cancelReplacement() } }),
                titleVisibility: .visible) {
                Button("새 미리보기로 교체") {
                    acceptReplacement()
                }
                Button("현재 미리보기 유지", role: .cancel) {
                    cancelReplacement()
                }
            } message: {
                Text("지금 보고 있는 미리보기나 가져오기 요약을 버리고 새 항목을 미리봅니다.")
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


    /// Fixed system colors for the floating preview
    /// controls: a broken imported theme (identical
    /// text/background, hidden chrome) must not be able
    /// to hide its own exit.
    private var previewControlBackground: Color {
        colorScheme == .dark ? .black : .white
    }
    private var previewControlForeground: Color {
        colorScheme == .dark ? .white : .black
    }

    private func receivePreview(theme: AppTheme?,
                                package: ImportPackage?,
                                optionIndex: Int) {
        let isRePreview = (theme != nil
                           && theme?.id == summaryTheme?.id)
            || (package != nil
                && package?.id == summaryPackage?.id)
        let busy = previewingTheme != nil
            || previewingPackage != nil
            || summaryTheme != nil || summaryPackage != nil
        if busy && !isRePreview && pendingReplacement == nil {
            pendingReplacement = PendingPreview(
                theme: theme, package: package,
                optionIndex: optionIndex,
                previousTheme: previewingTheme,
                previousPackage: previewingPackage,
                previousOptionIndex: previewOptionIndex,
                previousSummaryTheme: summaryTheme,
                previousSummaryPackage: summaryPackage)
            return
        }
        applyPreview(theme: theme, package: package,
                     optionIndex: optionIndex)
    }

    private func applyPreview(theme: AppTheme?,
                              package: ImportPackage?,
                              optionIndex: Int) {
        summaryTheme = nil
        summaryPackage = nil
        previewingTheme = theme
        previewingPackage = package
        previewOptionIndex = optionIndex
        if package != nil {
            // A preset preview filters the community list;
            // show it when visible, else stay on a visible
            // tab instead of selecting a hidden one.
            selectedTab = TabBarSettings.isVisible(
                0, hiddenTabsRaw)
                ? 0 : TabBarSettings.firstVisibleTab(hiddenTabsRaw)
        }
    }

    private func acceptReplacement() {
        guard let pending = pendingReplacement else { return }
        pendingReplacement = nil
        applyPreview(theme: pending.theme,
                     package: pending.package,
                     optionIndex: pending.optionIndex)
    }

    private func cancelReplacement() {
        guard let pending = pendingReplacement else { return }
        pendingReplacement = nil
        // beginPreview already switched the override;
        // restore whatever the user chose to keep.
        if let theme = pending.previousTheme {
            ThemeStore.restorePreview(theme)
            previewingTheme = theme
            previewingPackage = nil
        } else if let package = pending.previousPackage {
            ThemeStore.restorePackPreview(
                package,
                optionIndex: pending.previousOptionIndex)
            previewingPackage = package
            previewingTheme = nil
            previewOptionIndex = pending.previousOptionIndex
        } else {
            ThemeStore.endPreview()
            previewingTheme = nil
            previewingPackage = nil
            summaryTheme = pending.previousSummaryTheme
            summaryPackage = pending.previousSummaryPackage
        }
    }

    // MARK: - Root import (Community tab hidden)

    private struct RootSharedLink: Identifiable {
        let url: URL
        var id: String { url.absoluteString }
    }

    private func rootReaderMode(_ url: URL) -> Bool {
        let depth = url.pathComponents
            .filter { $0 != "/" }.count
        let query = url.query?.lowercased() ?? ""
        return depth >= 2 || ["id=", "no=", "idx=", "wr_id=",
                              "document_srl="]
            .contains { query.contains($0) }
    }

    private func rootHideSelectors(_ url: URL) -> [String] {
        let host = url.host?.lowercased() ?? ""
        return store.communities.first {
            URL(string: $0.url)?.host?.lowercased() == host
        }?.siteConfig?.readerHideSelectors ?? []
    }

    private func handleRootImportURL(_ url: URL) {
        selectedTab = TabBarSettings
            .firstVisibleTab(hiddenTabsRaw)
        if url.scheme == "commuse" {
            switch url.host {
            case "open":
                if let target = URLComponents(
                    url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: {
                        $0.name == "url"
                    })?.value,
                   let targetURL = URL(string: target),
                   targetURL.scheme == "http"
                    || targetURL.scheme == "https" {
                    rootSharedURL = targetURL
                }
            case "bundle", "sitepack", "skinpack":
                if let package = PackImport.parseAny(
                    url.absoluteString) {
                    ThemeStore.beginPackPreview(package)
                } else {
                    rootImportError = String(localized:
                        "번들 링크를 해독할 수 없습니다.")
                }
            case "theme":
                if let theme = ThemeDeepLink.parse(
                    url.absoluteString) {
                    ThemeStore.beginPreview(theme)
                } else {
                    rootImportError = String(localized:
                        "테마 링크를 해독할 수 없습니다.")
                }
            case "share":
                if let payload = URLComponents(
                    url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: {
                        $0.name == "file"
                    })?.value {
                    handleRootSharedFile(payload)
                }
            default:
                handleRootImportText(url.absoluteString)
            }
            return
        }
        if url.isFileURL {
            let scoped = url
                .startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            if let text = try? String(contentsOf: url,
                                      encoding: .utf8) {
                handleRootImportText(text)
            } else {
                rootImportError = String(localized:
                    "파일을 읽을 수 없습니다.")
            }
        }
    }

    private func handleRootImportText(_ text: String) {
        if let package = PackImport.parseAny(text) {
            ThemeStore.beginPackPreview(package)
            return
        }
        if let theme = ThemeDeepLink.parse(text) {
            ThemeStore.beginPreview(theme)
            return
        }
        do {
            let config = try SiteConfigDeepLink.parse(text)
            let problems = config.validationProblems
            guard problems.isEmpty else {
                rootImportError = problems
                    .joined(separator: "\n")
                return
            }
            rootImportConfig = config
        } catch {
            rootImportError = error.localizedDescription
        }
    }

    private func handleRootSharedFile(_ payload: String) {
        let maxBytes = 8 * 1024 * 1024
        var payload = payload
        let compressed = payload.hasPrefix("z.")
        if compressed { payload = String(payload.dropFirst(2)) }
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard payload.count <= maxBytes * 2,
              let decoded = Data(base64Encoded: base64),
              decoded.count <= maxBytes else {
            rootImportError = String(localized:
                "공유된 설정 파일을 해독할 수 없습니다.")
            return
        }
        let data: Data
        if compressed {
            guard let inflated = ThemeDeepLink.zlib(
                decoded,
                operation: COMPRESSION_STREAM_DECODE,
                cap: maxBytes) else {
                rootImportError = String(localized:
                    "공유된 설정 파일을 해독할 수 없습니다.")
                return
            }
            data = inflated
        } else {
            data = decoded
        }
        guard let text = String(data: data, encoding: .utf8)
        else {
            rootImportError = String(localized:
                "공유된 설정 파일을 해독할 수 없습니다.")
            return
        }
        handleRootImportText(text)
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
