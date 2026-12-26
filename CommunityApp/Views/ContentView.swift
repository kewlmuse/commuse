import SwiftUI
import Compression
import CoreTransferable
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

/// A web URL shared to Commuse from another app. Reader mode
/// for post-like URLs (deep path or an id-ish query), plain
/// web view for a site/board front page; hide selectors come
/// from the matching community's AI config when there is one.
private struct SharedLink: Identifiable {
    let url: URL
    let readerMode: Bool
    let hideSelectors: [String]
    var id: String { url.absoluteString }

    init(url: URL, communities: [Community]) {
        self.url = url
        let pathDepth = url.pathComponents.filter { $0 != "/" }.count
        let query = url.query?.lowercased() ?? ""
        let idQuery = ["id=", "no=", "idx=", "wr_id=", "document_srl="]
            .contains { query.contains($0) }
        self.readerMode = pathDepth >= 2 || idQuery
        let host = url.host?.lowercased() ?? ""
        self.hideSelectors = communities.first {
            URL(string: $0.url)?.host?.lowercased() == host
        }?.siteConfig?.readerHideSelectors ?? []
    }
}

/// Badge shown when the current theme, rather than the
/// stored global setting, determines a control's value.
private struct ThemeSpecifiedBadge: View {
    var body: some View {
        Text("테마 지정")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.14),
                        in: Capsule())
            .accessibilityLabel("테마 지정")
    }
}

/// Toggle that displays the effective value: a
/// theme-specified value wins over the stored global
/// setting and is disabled, with a badge explaining why.
private struct EffectiveThemeToggle: View {
    let title: String
    let themeValue: Bool?
    @Binding var storedValue: Bool

    var body: some View {
        Toggle(isOn: Binding(
            get: { themeValue ?? storedValue },
            set: { storedValue = $0 })) {
            HStack(spacing: 6) {
                Text(LocalizedStringKey(title))
                if themeValue != nil {
                    ThemeSpecifiedBadge()
                }
            }
        }
        .disabled(themeValue != nil)
    }
}

/// Canonical form used only to detect duplicate site
/// URLs. The stored URL itself is left as entered (with
/// https:// added when omitted), so existing community
/// ids do not change.
private enum SiteURLValidation {
    static func normalizedURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.rangeOfCharacter(
                from: .whitespacesAndNewlines) == nil
        else { return nil }
        let lower = trimmed.lowercased()
        let candidate: String
        if lower.hasPrefix("https://")
            || lower.hasPrefix("http://") {
            candidate = trimmed
        } else if lower.contains("://") {
            return nil
        } else {
            candidate = "https://" + trimmed
        }
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }

    static func canonicalKey(_ raw: String) -> String? {
        guard let url = normalizedURL(raw),
              let host = url.host?.lowercased()
        else { return nil }
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        if path == "/" { path = "" }
        let port = url.port.map { ":\($0)" } ?? ""
        let query = url.query.map { "?\($0)" } ?? ""
        return "\(host)\(port)\(path)\(query)"
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: CommunityStore
    /// Selected tab, so a shared URL/config arriving while
    /// another tab is up switches back to this tab first.
    @Binding var selectedTab: Int
    /// Non-interactive copy shown behind the customization
    /// half sheet; skips clipboard import checks.
    var previewOnly = false
    /// Theme preview mode (an imported theme being tried
    /// on the real app, ended from the floating 미리보기
    /// 종료 button at the app root) hides the
    /// edit/add/menu items and disables row swipe/delete
    /// so previewing cannot mutate the community list.
    /// Navigation and search stay working.
    private var isThemePreview: Bool {
        ThemeStore.isPreviewing
    }
    #if os(iOS)
    @Environment(\.editMode) private var editMode
    #else
    // `editMode` is iOS-only; on macOS the Edit button toggles this directly.
    @State private var macEditing = false
    #endif
    @State private var searchText = ""
    @AppStorage(CommunityListSettings.showEditButtonKey)
    private var showEditButton = true
    @AppStorage(CommunityListSettings.showAddButtonKey)
    private var showAddButton = true
    @AppStorage(CommunityListSettings.showSearchKey)
    private var showSearch = true
    @AppStorage(CommunityListSettings.showNonFavoritesKey)
    private var showNonFavorites = true
    @AppStorage(CommunityListSettings.showDescriptionKey)
    private var showDescription = true
    @Environment(\.appTheme) private var theme
    @State private var showAdd = false
    @State private var showListCustomization = false
    @State private var editingCommunity: Community?
    @State private var analyzingCommunity: Community?
    // Analysis requested from inside the add/edit sheet. The
    // analysis sheet hangs off this same view, and SwiftUI drops a
    // second sheet presentation while the first sheet is still up
    // (the edit sheet's AI button looked dead), so the request is
    // parked here and presented from the first sheet's onDismiss.
    // `pendingAnalysisSource` is the stored community the edit
    // sheet was editing, so unsaved edits are saved on the way.
    @State private var pendingAnalysis: Community?
    @State private var pendingAnalysisSource: Community?
    @State private var pendingImport: SiteConfig?
    @State private var sharedLink: SharedLink?
    @State private var importError: String?
    @State private var clipboardCandidate: String?
    @State private var clipboardCandidateDetail: String?
    /// Persisted so dismissing a clipboard import offer
    /// survives relaunch without storing the (possibly
    /// large) clipboard text itself.
    @AppStorage("clipboard.dismissedImportHash")
    private var dismissedClipboardHash = ""
    /// Last pasteboard change already inspected this
    /// launch; reading the string again on every
    /// foreground can retrigger the system paste prompt
    /// for unchanged content. Not persisted: change
    /// counts are not meaningful across launches.
    @State private var lastClipboardChangeCount = -1
    @State private var showResetConfirm = false
    @State private var pendingCommunityDeletion: Community?
    @State private var previewTick = 0
    @Environment(\.scenePhase) private var scenePhase

    static let iconChoices = [
        "person.3.fill", "cpu.fill", "sportscourt.fill", "gamecontroller.fill",
        "photo.on.rectangle.angled", "tag.fill", "star.fill", "newspaper.fill",
        "bubble.left.and.bubble.right.fill", "face.smiling.fill", "globe", "bookmark.fill",
    ]

    private var isEditing: Bool {
        #if os(iOS)
        editMode?.wrappedValue == .active
        #else
        macEditing
        #endif
    }

    /// Communities shown: during a preset preview, only
    /// the preset's sites, in preset order.
    private var listedCommunities: [Community] {
        guard let filter = ThemeStore.previewSiteFilter
        else { return store.communities }
        return filter.compactMap { host in
            store.communities.first {
                ThemeStore.hostKey(for: $0.url) == host
            }
        }
    }

    private var favorites: [Community] {
        listedCommunities.filter { $0.isFavorite }
    }
    // Favorites filtered by the search text, so the favorites section can
    // stay in the List (possibly empty) instead of appearing/disappearing
    // while the other section's row count also changes — that combination
    // crashed the iOS list with "invalid number of items in section 0".
    private var trimmedSearchQuery: String {
        searchText.trimmingCharacters(
            in: .whitespacesAndNewlines)
    }
    private var visibleFavorites: [Community] {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return favorites }
        return favorites.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.description
                    .localizedCaseInsensitiveContains(query)
        }
    }
    private var others: [Community] {
        let list = listedCommunities.filter { !$0.isFavorite }
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.description
                    .localizedCaseInsensitiveContains(query)
        }
    }
    private var hasVisibleCommunities: Bool {
        !visibleFavorites.isEmpty
            || (showNonFavorites && !others.isEmpty)
    }

    var body: some View {
        NavigationStack {
            List {
                if isEditing {
                    // Edit mode: one flat list in store order, so reorder
                    // and delete apply to the stored order directly.
                    Section("순서 변경 · 삭제") {
                        ForEach(listedCommunities) { community in
                            communityRow(community, navigate: false)
                        }
                        .onDelete { offsets in
                            pendingCommunityDeletion =
                                offsets.first.map {
                                    listedCommunities[$0]
                                }
                        }
                        .onMove { store.move(from: $0, to: $1) }
                    }
                } else {
                    // Both sections are always present (the favorites one may
                    // be empty) so toggling a favorite never adds/removes a
                    // section in the same update that changes row counts.
                    Section {
                        ForEach(visibleFavorites) { community in
                            communityRow(community, navigate: true)
                        }
                    } header: {
                        if !visibleFavorites.isEmpty {
                            ThemedSectionHeader(title: "즐겨찾기")
                        }
                    }
                    if showNonFavorites {
                        Section {

                            ForEach(others) { community in
                                communityRow(community, navigate: true)
                            }
                            .onDelete { offsets in
                                pendingCommunityDeletion =
                                    offsets.first.map { others[$0] }
                            }
                            .deleteDisabled(isThemePreview)
                        } header: {
                            if !others.isEmpty {
                                ThemedSectionHeader(title: "커뮤니티")
                            }
                        }
                    }
                }
            }
            .overlay {
                if !isEditing && !hasVisibleCommunities {
                    communityEmptyState
                }
            }
            .communityListSearchable(
                isPresented: showSearch && !isEditing,
                text: $searchText)
            .themedList()
            .themedScreen("community")
            .navigationTitle("커뮤니티")
            .toolbar {
                // `.topBarLeading` / `.topBarTrailing` are iOS-only; on macOS
                // the same items use `.navigation` / `.primaryAction`.
                #if os(iOS)
                if !isThemePreview && showEditButton {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                            .themedEditButtonStyle()
                    }
                }
                if showAddButton && !isThemePreview {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: { showAdd = true }) { Image(systemName: "plus") }
                            .accessibilityLabel("사이트 추가")
                    }
                }
                if !isThemePreview {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                showListCustomization = true
                            } label: {
                                Label("목록 커스터마이징",
                                      systemImage: "slider.horizontal.3")
                            }
                            Button("기본 목록으로 초기화", role: .destructive) {
                                showResetConfirm = true
                            }
                        } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("더 보기")
                    }
                }
                #else
                if !isThemePreview && showEditButton {
                    ToolbarItem(placement: .navigation) {
                        Button(macEditing ? LocalizedStringKey("완료") : LocalizedStringKey("편집")) { macEditing.toggle() }
                    }
                }
                if showAddButton && !isThemePreview {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: { showAdd = true }) { Image(systemName: "plus") }
                            .accessibilityLabel("사이트 추가")
                    }
                }
                if !isThemePreview {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button {
                                showListCustomization = true
                            } label: {
                                Label("목록 커스터마이징",
                                      systemImage: "slider.horizontal.3")
                            }
                            Button("기본 목록으로 초기화", role: .destructive) {
                                showResetConfirm = true
                            }
                        } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("더 보기")
                    }
                }
                #endif
            }
            .sheet(isPresented: $showListCustomization) {
                // Half sheet over the live community list:
                // toggles write the same AppStorage keys this
                // list reads, so the background preview
                // updates as they change.
                CommunityListCustomizationSheet()
                    .customizationHalfSheet()
            }
            .sheet(isPresented: $showAdd, onDismiss: presentPendingAnalysis) {
                AddSiteView(
                    existingURLs: store.communities.map(\.url),
                    onAdd: { name, url in store.addCustom(name: name, urlString: url) },
                    onAnalyze: { name, url in startAnalysisForNewSite(name: name, urlString: url) }
                )
            }
            .sheet(item: $editingCommunity, onDismiss: presentPendingAnalysis) { community in
                EditCommunityView(
                    community: community,
                    existingURLs: store.communities.map(\.url),
                    onSave: { updated in
                        // Dismiss first, then replace the community on
                        // the next run loop: the edit changes the row's
                        // id (its URL), and updating it while the sheet
                        // is still dismissing can crash the List.
                        editingCommunity = nil
                        DispatchQueue.main.async {
                            store.updateCommunity(community, with: updated)
                        }
                    },
                    onAnalyze: { updated in
                        pendingAnalysis = updated
                        pendingAnalysisSource = community
                        editingCommunity = nil
                    }
                )
            }
            .sheet(item: $analyzingCommunity) { community in
                SiteAnalysisView(community: community)
                    .environmentObject(store)
            }
            .sheet(item: $pendingImport) { config in
                SiteConfigImportView(config: config)
                    .environmentObject(store)
            }
            .navigationDestination(isPresented: Binding(
                get: { sharedLink != nil },
                set: { if !$0 { sharedLink = nil } }
            )) {
                if let link = sharedLink {
                    CommunityWebView(title: link.url.host ?? "",
                                     urlString: link.url.absoluteString,
                                     readerMode: link.readerMode,
                                     recordHistory: link.readerMode,
                                     readerHideSelectors: link.hideSelectors)
                }
            }
            .alert("설정을 가져오지 못했습니다", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("확인", role: .cancel) { importError = nil }
            } message: {
                Text(LocalizedStringKey(importError ?? ""))
            }
            .confirmationDialog(
                "기본 목록으로 초기화할까요?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible) {
                Button("기본 목록으로 초기화", role: .destructive) {
                    store.reset()
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("사용자 사이트, 즐겨찾기, 순서와 AI 사이트 설정이 삭제되고 기본 커뮤니티 목록으로 돌아갑니다.")
            }
            .confirmationDialog(
                "커뮤니티를 삭제할까요?",
                isPresented: Binding(
                    get: { pendingCommunityDeletion != nil },
                    set: {
                        if !$0 { pendingCommunityDeletion = nil }
                    }),
                titleVisibility: .visible,
                presenting: pendingCommunityDeletion) { community in
                Button("삭제", role: .destructive) {
                    store.remove(community)
                    pendingCommunityDeletion = nil
                }
                Button("취소", role: .cancel) {
                    pendingCommunityDeletion = nil
                }
            } message: { community in
                Text(community.siteConfig == nil
                     ? "\(community.name)을(를) 목록에서 삭제합니다."
                     : "\(community.name)과(와) 적용된 AI 사이트 설정을 삭제합니다.")
            }
            .safeAreaInset(edge: .top) {
                VStack(spacing: 0) {
                if ThemeStore.previewSiteFilter != nil {
                    HStack {
                        Image(systemName: "eye")
                        Text("프리셋 미리보기 · \(ThemeStore.previewLabel ?? "") · 사이트 \(listedCommunities.count)개")
                            .font(.footnote)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.thinMaterial)
                }
                if let candidate = clipboardCandidate {
                    HStack(alignment: .top) {
                        Image(systemName: "sparkles")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("클립보드에 가져올 설정이 있습니다")
                                .font(.footnote)
                            if let clipboardCandidateDetail {
                                Text(clipboardCandidateDetail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                        Button("가져오기") {
                            dismissedClipboardHash =
                                Self.clipboardHash(candidate)
                            clipboardCandidate = nil
                            clipboardCandidateDetail = nil
                            handleImportText(candidate)
                        }
                        Button("무시") {
                            dismissedClipboardHash =
                                Self.clipboardHash(candidate)
                            clipboardCandidate = nil
                            clipboardCandidateDetail = nil
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.thinMaterial)
                }
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: .themePreviewOverrideChanged)) { _ in
                previewTick += 1
            }
            .onOpenURL { url in handleOpenURL(url) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && !previewOnly { checkClipboard() }
            }
            // Cold launch: scenePhase may already be .active when
            // this view appears, so onChange alone can miss the
            // first check. Run it once on appear as well.
            .task { if !previewOnly { checkClipboard() } }
            .onChange(of: showSearch) { _, shown in
                if !shown { searchText = "" }
            }
            .onChange(of: isEditing) { _, editing in
                // Edit mode operates on the full stored
                // order; a leftover query must not imply
                // the rows shown are filtered.
                if editing { searchText = "" }
            }
        }
    }

    @ViewBuilder
    private var communityEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: trimmedSearchQuery.isEmpty
                  ? "person.3" : "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if !trimmedSearchQuery.isEmpty
                && !showNonFavorites && !others.isEmpty {
                Text("즐겨찾기 아닌 목록에 검색 결과가 있습니다.")
                    .foregroundStyle(.secondary)
                Button("즐겨찾기 아닌 목록 표시") {
                    showNonFavorites = true
                }
                Button("검색 지우기") { searchText = "" }
            } else if !trimmedSearchQuery.isEmpty {
                Text("검색 결과가 없습니다.")
                    .foregroundStyle(.secondary)
                Button("검색 지우기") { searchText = "" }
            } else if listedCommunities.isEmpty {
                Text("커뮤니티가 없습니다.")
                    .foregroundStyle(.secondary)
                if !isThemePreview {
                    Button("사이트 추가") { showAdd = true }
                }
            } else if !showNonFavorites {
                Text("즐겨찾기한 커뮤니티가 없습니다.")
                    .foregroundStyle(.secondary)
                Button("즐겨찾기 아닌 목록 표시") {
                    showNonFavorites = true
                }
            } else {
                Text("표시할 커뮤니티가 없습니다.")
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    /// commuse://import deep link, a URL/config shared to
    /// Commuse from another app's share sheet (forwarded by the
    /// share extension as commuse://open / commuse://share), or
    /// a .json config file opened with Commuse. Import preview
    /// opens; nothing applies automatically.
    private func handleOpenURL(_ url: URL) {
        selectedTab = 0
        if url.scheme == "commuse" {
            switch url.host {
            case "open":
                if let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "url" })?.value,
                   let targetURL = URL(string: target),
                   targetURL.scheme == "http" || targetURL.scheme == "https" {
                    sharedLink = SharedLink(url: targetURL, communities: store.communities)
                }
            case "bundle", "sitepack", "skinpack":
                if let package = PackImport.parseAny(
                    url.absoluteString) {
                    ThemeStore.beginPackPreview(package)
                } else {
                    importError = String(localized:
                        url.host == "sitepack"
                        ? "사이트 팩 링크를 해독할 수 없습니다."
                        : url.host == "skinpack"
                        ? "스킨 팩 링크를 해독할 수 없습니다."
                        : "번들 링크를 해독할 수 없습니다.")
                }
            case "theme":
                if let theme = ThemeDeepLink.parse(url.absoluteString) {
                    ThemeStore.beginPreview(theme)
                } else {
                    importError = String(localized: "테마 링크를 해독할 수 없습니다.")
                }
            case "share":
                // Config file forwarded by the share extension:
                // base64url JSON, treated as a file import so
                // v2 script configs keep working (preview gate
                // still applies). Not the deep-link channel.
                if let payload = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "file" })?.value {
                    handleSharedFilePayload(payload)
                }
            default:
                handleImportText(url.absoluteString)
            }
            return
        }
        if url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                handleImportText(text)
            } else {
                importError = String(localized: "파일을 읽을 수 없습니다.")
            }
        }
    }

    private func handleImportText(_ text: String) {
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
                importError = problems.joined(separator: "\n")
                return
            }
            pendingImport = config
        } catch {
            importError = error.localizedDescription
        }
    }

    /// Shared-file payload from the share extension: plain
    /// base64url JSON, or "z." + zlib-compressed JSON. The
    /// cap matches the extension's 8 MB — a theme file
    /// embedding custom fonts reaches ~5.6 MB of JSON, so
    /// the old 1 MB cap rejected exactly those files.
    private func handleSharedFilePayload(_ payload: String) {
        let maxSharedFileBytes = 8 * 1024 * 1024
        var payload = payload
        let isCompressed = payload.hasPrefix("z.")
        if isCompressed { payload = String(payload.dropFirst(2)) }
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard payload.count <= maxSharedFileBytes * 2,
              let decoded = Data(base64Encoded: base64),
              decoded.count <= maxSharedFileBytes else {
            importError = String(localized: "공유된 설정 파일을 해독할 수 없습니다.")
            return
        }
        let data: Data
        if isCompressed {
            guard let inflated = ThemeDeepLink.zlib(
                decoded, operation: COMPRESSION_STREAM_DECODE,
                cap: maxSharedFileBytes) else {
                importError = String(localized: "공유된 설정 파일을 해독할 수 없습니다.")
                return
            }
            data = inflated
        } else {
            data = decoded
        }
        guard let text = String(data: data, encoding: .utf8) else {
            importError = String(localized: "공유된 설정 파일을 해독할 수 없습니다.")
            return
        }
        handleImportText(text)
    }

    /// Deterministic FNV-1a hash for remembering a
    /// dismissed clipboard offer across launches. This
    /// is not a security boundary; the length is included
    /// to make accidental collisions still less likely.
    private static func clipboardHash(_ text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return "\(text.utf8.count)-\(String(hash, radix: 16))"
    }

    /// Human-readable identity of a clipboard candidate:
    /// kind, name, and host/script where the payload
    /// itself reveals them. Parsing here is only for the
    /// banner label; importing still goes through the
    /// normal preview gates.
    private func clipboardDetail(for text: String) -> String? {
        if let package = PackImport.parseAny(text) {
            var parts = [package.title, package.bundle.name]
            if !package.bundle.configs.isEmpty {
                parts.append(String(localized:
                    "사이트 설정 \(package.bundle.configs.count)개"))
            }
            if !package.bundle.skins.isEmpty {
                parts.append(String(localized:
                    "스킨 \(package.bundle.skins.count)개"))
            }
            if !package.bundle.presets.isEmpty {
                parts.append(String(localized:
                    "프리셋 \(package.bundle.presets.count)개"))
            }
            if package.bundle.hasScriptConfig {
                parts.append(String(localized: "스크립트 포함"))
            }
            return parts.filter { !$0.isEmpty }
                .joined(separator: " · ")
        }
        if let theme = ThemeDeepLink.parse(text) {
            return [String(localized: "테마"), theme.name]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        }
        if let config = try? SiteConfigDeepLink.parse(text) {
            var parts = [String(localized: "사이트 설정")]
            let name = config.name.trimmingCharacters(
                in: .whitespacesAndNewlines)
            if !name.isEmpty { parts.append(name) }
            if let host = URL(string: config.baseURL)?.host {
                parts.append(host)
            }
            if config.hasScript {
                parts.append(String(localized: "스크립트 포함"))
            }
            return parts.joined(separator: " · ")
        }
        return nil
    }

    /// Clipboard fallback: if returning to the app with an import
    /// link/config on the clipboard, offer — never auto-apply.
    private func checkClipboard() {
        #if os(iOS)
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastClipboardChangeCount else {
            return
        }
        lastClipboardChangeCount = changeCount
        // hasStrings does not reveal content (and does not prompt);
        // reading .string from another app's copy shows the system
        // paste-permission prompt, so only read when a string exists
        // and only once per pasteboard change.
        guard pasteboard.hasStrings else { return }
        let text = pasteboard.string
        #else
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastClipboardChangeCount else {
            return
        }
        lastClipboardChangeCount = changeCount
        let text = pasteboard.string(forType: .string)
        #endif
        guard let text,
              Self.clipboardHash(text) != dismissedClipboardHash,
              SiteConfigDeepLink.looksImportable(text)
                || ThemeDeepLink.looksImportable(text)
                || PackDeepLink.looksImportable(text) else { return }
        clipboardCandidate = text
        clipboardCandidateDetail = clipboardDetail(for: text)
    }

    /// Add-sheet AI path: hand the typed name/address to the
    /// analysis sheet as a draft community. Nothing is added to
    /// the store until a config is applied there, so closing the
    /// analysis leaves no orphan entry.
    private func startAnalysisForNewSite(name: String, urlString: String) {
        var url = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.lowercased().hasPrefix("http") { url = "https://" + url }
        guard let parsed = URL(string: url), parsed.host != nil else { return }
        let draft = Community(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            url: parsed.absoluteString,
            description: parsed.host ?? url,
            icon: "globe", isCustom: true)
        // Park the draft and dismiss; presentPendingAnalysis runs
        // from the add sheet's onDismiss, once it is fully gone.
        pendingAnalysis = draft
        pendingAnalysisSource = nil
        showAdd = false
    }

    /// Runs from the add/edit sheets' onDismiss. No-op unless the
    /// AI button parked a request (cancel/save/add leave it nil).
    private func presentPendingAnalysis() {
        guard let pending = pendingAnalysis else { return }
        pendingAnalysis = nil
        if let source = pendingAnalysisSource {
            pendingAnalysisSource = nil
            store.updateCommunity(source, with: pending)
        }
        analyzingCommunity = pending
    }

    @ViewBuilder
    private func communityRow(_ community: Community, navigate: Bool) -> some View {
        // Long-press sharing for communities with an AI site config,
        // so sharing a config doesn't require opening the edit sheet.
        // No config → no context menu at all (not a disabled item).
        if navigate, let config = community.siteConfig {
            communityRowContent(community, navigate: navigate)
                .contextMenu {
                    if let link = SiteConfigDeepLink.makeURL(for: config) {
                        ShareLink(item: link.absoluteString) {
                            Label("설정 링크 공유", systemImage: "link")
                        }
                    }
                    ShareLink(item: SiteConfigFile(config: config),
                              preview: SharePreview(SiteConfigFile(config: config).fileName)) {
                        Label("설정 파일 내보내기 (.commuse.json)", systemImage: "square.and.arrow.up")
                    }
                }
        } else {
            communityRowContent(community, navigate: navigate)
        }
    }

    private func communityRowContent(_ community: Community, navigate: Bool) -> some View {
        Group {
            if navigate {
                ListChevronNavigationLink(
                    destination: LazyDestination {
                        ForumListView(community: community)
                    },
                    accessibilityLabel: community.name) {
                    communityLabel(community)
                }
            } else {
                communityLabel(community)
            }
        }
        .themedListRow()
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if navigate && !isThemePreview {
                Button(action: { store.toggleFavorite(community) }) {
                    Label(community.isFavorite ? LocalizedStringKey("즐겨찾기 해제") : LocalizedStringKey("즐겨찾기"), systemImage: "star")
                }.tint(.yellow)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if navigate && !isThemePreview {
                Button(action: { editingCommunity = community }) {
                    Label("편집", systemImage: "pencil")
                }.tint(.blue)
                Button(role: .destructive,
                       action: {
                           pendingCommunityDeletion = community
                       }) {
                    Label("삭제", systemImage: "trash")
                }
            }
        }
    }

    private func communityLabel(_ community: Community) -> some View {
        let iconSize = CGFloat(theme.communityIconSize ?? 28)
        let showDesc = theme.showCommunityDescription ?? showDescription
        return HStack(alignment: theme.rowAlignment == "center"
                      ? .center : .top,
                      spacing: theme.widgetSpacing) {
            if theme.communityIconPosition != "trailing" {
                CommunityIconView(urlString: community.url,
                                  fallbackIcon: community.icon,
                                  size: iconSize)
            }
            if theme.communityLayout == "oneLine" {
                if descriptionFirst {
                    communityDescriptionText(community)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    communityNameText(community)
                        .lineLimit(1)
                } else {
                    communityNameText(community)
                        .lineLimit(1)
                    if showDesc {
                        communityDescriptionText(community)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    if descriptionFirst {
                        if showDesc {
                            communityDescriptionText(community)
                        }
                        communityNameText(community)
                    } else {
                        communityNameText(community)
                        if showDesc {
                            communityDescriptionText(community)
                        }
                    }
                }
            }
            if theme.communityIconPosition == "trailing" {
                Spacer(minLength: 8)
                CommunityIconView(urlString: community.url,
                                  fallbackIcon: community.icon,
                                  size: iconSize)
            }
        }
    }

    /// Text widget order from the half sheet / theme:
    /// description before name when reordered that way.
    private var descriptionFirst: Bool {
        let order = theme.textOrder
        return (order.firstIndex(of: "communityDescription") ?? 0)
            < (order.firstIndex(of: "communityName") ?? 0)
    }

    private func communityNameText(
        _ community: Community) -> some View {
        Text(community.name)
            .themedText("communityName",
                        base: theme.titleBaseStyle)
    }

    @ViewBuilder
    private func communityDescriptionText(
        _ community: Community) -> some View {
        if theme.showCommunityDescription ?? showDescription {
            Text(LocalizedStringKey(community.description))
                .themedText("communityDescription",
                            base: theme.metaBaseStyle,
                            baseColor: .secondary)
        }
    }
}

// MARK: - Site favicon

/// A community's real site favicon in a small rounded tile, falling back
/// to the community's SF Symbol while loading or when no favicon loads.
/// The tile is always white so dark/transparent favicons stay visible in
/// dark mode; the fallback tile keeps the same size, so rows never shift.
struct CommunityIconView: View {
    let urlString: String
    let fallbackIcon: String
    var size: CGFloat = 28
    @State private var favicon: PlatformImage?
    @Environment(\.appTheme) private var theme

    var body: some View {
        Group {
            if let favicon {
                #if os(iOS)
                Image(uiImage: favicon).resizable().scaledToFit()
                #else
                Image(nsImage: favicon).resizable().scaledToFit()
                #endif
            } else {
                Image(systemName: fallbackIcon)
                    .font(.system(size: size * 0.55))
                    .foregroundStyle(theme.accent ?? .blue)
            }
        }
        .frame(width: size, height: size)
        .background(favicon != nil ? Color.white : (theme.accent ?? Color.blue).opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .task(id: urlString) {
            favicon = await FaviconLoader.shared.image(for: urlString)
        }
    }
}

/// Loads and caches site favicons by host: in memory for the session and
/// on disk (Caches/Favicons) across launches, so list rows don't flicker.
/// Discovery order: `<link rel="icon">` / `apple-touch-icon` declared by
/// the site's front page (largest first), then the conventional
/// /apple-touch-icon.png, /favicon.ico, /favicon.png paths, trying the
/// www / bare host variants. Any failure just leaves the SF Symbol.
@MainActor
final class FaviconLoader {
    static let shared = FaviconLoader()
    private var memory: [String: PlatformImage] = [:]
    private var failed: Set<String> = []
    private var inFlight: [String: Task<PlatformImage?, Never>] = [:]

    private init() {}

    func image(for urlString: String) async -> PlatformImage? {
        guard let url = URL(string: urlString), let host = url.host else { return nil }
        if let cached = memory[host] { return cached }
        if failed.contains(host) { return nil }
        if let task = inFlight[host] { return await task.value }
        // Discover from the site root even when handed a post URL (기록 rows).
        let root = URL(string: "https://\(host)/") ?? url
        let task = Task { await load(host: host, pageURL: root) }
        inFlight[host] = task
        let image = await task.value
        inFlight[host] = nil
        if let image {
            memory[host] = image
        } else {
            failed.insert(host)
        }
        return image
    }

    private func load(host: String, pageURL: URL) async -> PlatformImage? {
        if let data = diskData(host: host), let image = PlatformImage(data: data) {
            return image
        }
        for candidate in await candidates(host: host, pageURL: pageURL) {
            guard let data = await fetch(candidate),
                  data.count > 100,
                  let image = PlatformImage(data: data),
                  image.size.width >= 8, image.size.height >= 8
            else { continue }
            saveToDisk(data, host: host)
            return image
        }
        return nil
    }

    /// Candidate icon URLs, best first.
    private func candidates(host: String, pageURL: URL) async -> [URL] {
        var urls: [URL] = []
        // Icons the front page declares about itself.
        if let html = await fetch(pageURL).flatMap({ String(data: $0, encoding: .utf8) }) {
            // Regex over a full homepage must not run on
            // the main actor: ten community rows doing it
            // at launch froze touches for seconds.
            urls += await Task.detached(priority: .utility) {
                FaviconLoader.declaredIcons(
                    in: html, base: pageURL)
            }.value
        }
        // Conventional locations, on the host as given and its www/bare twin.
        var hosts = [host]
        if host.hasPrefix("www.") {
            hosts.append(String(host.dropFirst(4)))
        } else {
            hosts.append("www." + host)
        }
        for path in ["/apple-touch-icon.png", "/apple-touch-icon-precomposed.png",
                     "/favicon.ico", "/favicon.png"] {
            for h in hosts {
                if let u = URL(string: "https://\(h)\(path)") { urls.append(u) }
            }
        }
        var seen = Set<String>()
        return urls.filter { seen.insert($0.absoluteString).inserted }
    }

    /// `<link rel="...icon..." href="...">` tags, largest declared size
    /// first; SVG icons are skipped (the platform image decoders can't
    /// render them).
    nonisolated static func declaredIcons(in html: String, base: URL) -> [URL] {
        var found: [(size: Int, url: URL)] = []
        let pattern = #"<link[^>]+>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard let r = Range(match.range, in: html) else { continue }
            let tag = String(html[r])
            let lower = tag.lowercased()
            guard lower.contains("icon"), !lower.contains("mask-icon") else { continue }
            guard let href = Self.attribute("href", in: tag),
                  !href.lowercased().hasSuffix(".svg"),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL
            else { continue }
            var size = lower.contains("apple-touch-icon") ? 180 : 32
            if let sizes = Self.attribute("sizes", in: tag),
               let first = sizes.split(separator: "x").first,
               let value = Int(first.filter(\.isNumber)) {
                size = value
            }
            found.append((size, url))
        }
        return found.sorted { $0.size > $1.size }.map(\.url)
    }

    nonisolated static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\(name)\\s*=\\s*[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let r = Range(match.range(at: 1), in: tag)
        else { return nil }
        return String(tag[r])
    }

    private func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode)
        else { return nil }
        return data
    }

    // MARK: Disk cache

    private func cacheFile(host: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = dir.appendingPathComponent("Favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = host.replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent(safe + ".img")
    }

    private func diskData(host: String) -> Data? {
        guard let file = cacheFile(host: host) else { return nil }
        return try? Data(contentsOf: file)
    }

    private func saveToDisk(_ data: Data, host: String) {
        guard let file = cacheFile(host: host) else { return }
        try? data.write(to: file)
    }
}

// MARK: - Platform helpers (iOS-only APIs guarded for macOS)

extension View {
    /// `.presentationDetents` is iOS-only at the macOS 14 deployment target.
    /// On macOS a sheet otherwise sizes to its full content: a long
    /// form (the AI analysis preview lists 100+ boards) grows past
    /// the screen and cannot scroll, so give macOS sheets a bounded
    /// frame and let the form scroll inside it.
    #if os(iOS)
    func mediumSheet() -> some View { self.presentationDetents([.medium]) }
    func mediumLargeSheet() -> some View { self.presentationDetents([.medium, .large]) }
    #else
    func mediumSheet() -> some View {
        self.frame(minWidth: 480, idealWidth: 560,
                   minHeight: 440, idealHeight: 600)
    }
    func mediumLargeSheet() -> some View {
        self.frame(minWidth: 540, idealWidth: 640,
                   minHeight: 560, idealHeight: 760)
    }
    #endif

    /// Screen customization: a half sheet over the live
    /// screen behind it. The background stays visible
    /// (and interactive at the medium detent) so toggle
    /// changes preview in place. Medium detent only:
    /// the sheet does not grow to full screen.
    #if os(iOS)
    func customizationHalfSheet() -> some View {
        self.presentationDetents([.medium])
            .presentationBackgroundInteraction(
                .enabled(upThrough: .medium))
            .presentationDragIndicator(.visible)
    }
    #else
    func customizationHalfSheet() -> some View {
        self.frame(minWidth: 420, idealWidth: 520,
                   minHeight: 360, idealHeight: 480)
    }
    #endif

    /// From Settings, customization first puts the actual
    /// screen on screen as the preview background, then
    /// slides the half sheet up over it.
    func customizationPreview<Content: View, Sheet: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder sheet: @escaping () -> Sheet) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented) {
            HalfSheetCustomizationPreview(content: content,
                                          sheet: sheet)
        }
        #else
        // `self.` because the `sheet` parameter shadows
        // `View.sheet(isPresented:content:)` on macOS.
        self.sheet(isPresented: isPresented) {
            HalfSheetCustomizationPreview(content: content,
                                          sheet: sheet)
                .frame(minWidth: 640, idealWidth: 760,
                       minHeight: 560, idealHeight: 720)
        }
        #endif
    }

    /// URL fields: URL keyboard, no autocapitalization / autocorrection on
    /// iOS. macOS text fields do not autocapitalize, so nothing is needed
    /// there.
    #if os(iOS)
    func urlFieldStyle() -> some View {
        self.keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
    #else
    func urlFieldStyle() -> some View { self }
    #endif

    /// Config JSON editor: autocorrection / autocapitalization /
    /// smart punctuation must never rewrite pasted or typed JSON
    /// (a smart quote makes it unparseable).
    #if os(iOS)
    func jsonFieldStyle() -> some View {
        self.autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }
    #else
    func jsonFieldStyle() -> some View { self.autocorrectionDisabled() }
    #endif
}


// MARK: - Visited history

struct HistoryEntry: Codable, Identifiable {
    var title: String
    var url: String
    var community: String? = nil
    var forum: String
    var visitedAt: Date
    var id: String { url }

    static func load() -> [HistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: "postList.history"),
              let entries = try? JSONDecoder().decode([HistoryEntry].self, from: data)
        else { return [] }
        return entries
    }

    static func save(_ entries: [HistoryEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: "postList.history")
        }
    }
}

/// Favorites display toggles (customization half sheet),
/// persisted in UserDefaults; all default to shown.
enum FavoritesDisplaySettings {
    static let showStarKey = "favorites.showStar"
    static let showCommunityIconKey = "favorites.showCommunityIcon"
    static let showSearchKey = "favorites.showSearch"
}

/// History display toggles, same pattern as favorites.
enum HistoryDisplaySettings {
    static let showIconKey = "history.showIcon"
    static let showMetaKey = "history.showMeta"
    static let showSearchKey = "history.showSearch"
}

struct HistoryView: View {
    @State private var entries: [HistoryEntry]
    @State private var searchText = ""
    @State private var communityFilter: String? = nil
    @State private var showCustomization = false
    @State private var showClearConfirm = false
    @AppStorage(HistoryDisplaySettings.showIconKey)
    private var showIcon = true
    @AppStorage(HistoryDisplaySettings.showMetaKey)
    private var showMeta = true
    @AppStorage(HistoryDisplaySettings.showSearchKey)
    private var showSearch = true
    private let previewEntries: [HistoryEntry]?

    private var communities: [String] {
        Array(Set(entries.compactMap { $0.community })).sorted()
    }

    private var trimmedSearchQuery: String {
        searchText.trimmingCharacters(
            in: .whitespacesAndNewlines)
    }

    private var visibleEntries: [HistoryEntry] {
        let query = trimmedSearchQuery
        return entries.filter { entry in
            (communityFilter == nil
                || entry.community == communityFilter)
            && (query.isEmpty
                || entry.title
                    .localizedCaseInsensitiveContains(query)
                || entry.forum
                    .localizedCaseInsensitiveContains(query)
                || (entry.community ?? "")
                    .localizedCaseInsensitiveContains(query))
        }
    }

    private func clearStaleFilter() {
        if let communityFilter,
           !communities.contains(communityFilter) {
            self.communityFilter = nil
        }
    }

    private func removeVisited(_ urls: [String]) {
        guard !urls.isEmpty else { return }
        var visited = Set(UserDefaults.standard
            .stringArray(forKey: "postList.visited") ?? [])
        visited.subtract(urls)
        UserDefaults.standard.set(
            Array(visited), forKey: "postList.visited")
    }

    init(previewEntries: [HistoryEntry]? = nil) {
        self.previewEntries = previewEntries
        _entries = State(initialValue: previewEntries ?? [])
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("방문한 글이 없습니다")
                            .foregroundStyle(.secondary)
                        Text("글을 열면 여기에 기록됩니다.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .padding()
                } else if visibleEntries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("검색 결과가 없습니다.")
                            .foregroundStyle(.secondary)
                        if communityFilter != nil {
                            Text("커뮤니티 필터: \(communityFilter ?? "")")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button("검색·필터 초기화") {
                            searchText = ""
                            communityFilter = nil
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding()
                } else {
                    List {
                        ForEach(visibleEntries) { entry in
                            ListChevronNavigationLink(destination: CommunityWebView(
                                title: entry.title, urlString: entry.url, readerMode: true),
                                accessibilityLabel: entry.title) {
                                HistoryRowLabel(entry: entry, showIcon: showIcon,
                                            showMeta: showMeta)
                            }
                            .themedListRow()
                        }
                        .onDelete { offsets in
                            let removed = offsets.map {
                                visibleEntries[$0].url
                            }
                            entries.removeAll {
                                removed.contains($0.url)
                            }
                            HistoryEntry.save(entries)
                            removeVisited(removed)
                            clearStaleFilter()
                        }
                    }
                }
            }
            .themedList()
            .themedScreen("history")
            .navigationTitle("기록")
            .historySearchable(isPresented: showSearch,
                               text: $searchText)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showCustomization = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("목록 커스터마이징")
                }
                if !entries.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker("커뮤니티", selection: $communityFilter) {
                                Text("전체").tag(String?.none)
                                ForEach(communities, id: \.self) { name in
                                    Text(name).tag(String?.some(name))
                                }
                            }
                        } label: {
                            // Plain symbol per HIG toolbar guidance;
                            // an active filter keeps a visible cue
                            // as a small dot instead of the old
                            // filled-circle variant (toolbar tint
                            // overrides foregroundStyle here).
                            Image(systemName: "line.3.horizontal.decrease")
                                .overlay(alignment: .bottomTrailing) {
                                    if communityFilter != nil {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 7, height: 7)
                                            .offset(x: 3, y: 3)
                                    }
                                }
                        }
                        .accessibilityLabel("필터")
                        .accessibilityValue(
                            communityFilter ?? String(
                                localized: "전체"))
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("기록 모두 지우기",
                                   role: .destructive) {
                                showClearConfirm = true
                            }
                        } label: {
                            Label("설정", systemImage: "ellipsis")
                        }
                        .accessibilityLabel("더 보기")
                    }
                }
            }
            .onAppear {
                if previewEntries == nil {
                    entries = HistoryEntry.load()
                }
                clearStaleFilter()
            }
            .onChange(of: communities) { _, _ in
                clearStaleFilter()
            }
            .onChange(of: showSearch) { _, shown in
                if !shown { searchText = "" }
            }
            .confirmationDialog(
                "기록을 모두 지울까요?",
                isPresented: $showClearConfirm,
                titleVisibility: .visible) {
                Button("기록 모두 지우기", role: .destructive) {
                    entries = []
                    HistoryEntry.save(entries)
                    UserDefaults.standard.removeObject(
                        forKey: "postList.visited")
                    searchText = ""
                    communityFilter = nil
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("방문 기록과 글 목록의 읽음 표시가 모두 삭제됩니다.")
            }
            .sheet(isPresented: $showCustomization) {
                HistoryCustomizationSheet()
                    .customizationHalfSheet()
            }
        }
    }
}

extension View {
    /// `.searchable` only while the history search toggle is
    /// on, mirroring the community list.
    @ViewBuilder
    func historySearchable(isPresented: Bool,
                           text: Binding<String>) -> some View {
        if isPresented {
            #if os(iOS)
            searchable(text: text,
                       placement: .navigationBarDrawer(displayMode: .always),
                       prompt: "기록 검색")
            #else
            searchable(text: text, prompt: "기록 검색")
            #endif
        } else {
            self
        }
    }

    @ViewBuilder
    func favoritesSearchable(isPresented: Bool,
                             text: Binding<String>) -> some View {
        if isPresented {
            #if os(iOS)
            searchable(text: text,
                       placement: .navigationBarDrawer(displayMode: .always),
                       prompt: "즐겨찾기 검색")
            #else
            searchable(text: text, prompt: "즐겨찾기 검색")
            #endif
        } else {
            self
        }
    }
}

/// History display toggles in a half sheet over the live
/// history list; same AppStorage keys the list reads.
struct HistoryCustomizationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @AppStorage(HistoryDisplaySettings.showIconKey)
    private var showIcon = true
    @AppStorage(HistoryDisplaySettings.showMetaKey)
    private var showMeta = true
    @AppStorage(HistoryDisplaySettings.showSearchKey)
    private var showSearch = true
    @AppStorage(ListDisplaySettings.showChevronKey)
    private var showChevron = true

    var body: some View {
        ListCustomizationSheetScaffold(
            theme: theme,
            groups: [TextWidgetGroup(
                title: "행", elements: ["title", "meta"])]) {
                Section("기록") {
                    Toggle("아이콘 표시", isOn: $showIcon)
                    Toggle("커뮤니티 · 게시판 · 날짜 표시",
                           isOn: $showMeta)
                    Toggle("검색 표시", isOn: $showSearch)
                    EffectiveThemeToggle(
                        title: "목록 꺾쇠 표시",
                        themeValue: theme.showListChevron,
                        storedValue: $showChevron)
                }
        }
    }
}

/// Favorites display toggles, same half-sheet pattern.
struct FavoritesCustomizationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @AppStorage(FavoritesDisplaySettings.showStarKey)
    private var showStar = true
    @AppStorage(FavoritesDisplaySettings.showCommunityIconKey)
    private var showCommunityIcon = true
    @AppStorage(FavoritesDisplaySettings.showSearchKey)
    private var showSearch = true
    @AppStorage(ListDisplaySettings.showChevronKey)
    private var showChevron = true

    var body: some View {
        ListCustomizationSheetScaffold(
            theme: theme,
            groups: [TextWidgetGroup(title: "행",
                                     elements: ["forumName"]),
                     TextWidgetGroup(title: "섹션",
                                     elements: ["sectionHeader"])]) {
                Section("즐겨찾기") {
                    Toggle("즐겨찾기 별 표시", isOn: $showStar)
                    Toggle("커뮤니티 아이콘 표시",
                           isOn: $showCommunityIcon)
                    Toggle("검색 표시", isOn: $showSearch)
                    EffectiveThemeToggle(
                        title: "목록 꺾쇠 표시",
                        themeValue: theme.showListChevron,
                        storedValue: $showChevron)
                }
        }
    }
}


private struct HistoryRowLabel: View {
    let entry: HistoryEntry
    var showIcon = true
    var showMeta = true
    @Environment(\.appTheme) private var theme
    private var metaFirst: Bool {
        let order = theme.textOrder
        return (order.firstIndex(of: "meta") ?? 0)
            < (order.firstIndex(of: "title") ?? 0)
    }
    private var titleText: some View {
        Text(entry.title)
            .themedText("title", base: theme.titleBaseStyle)
            .lineLimit(theme.titleLineLimit ?? 2)
    }
    @ViewBuilder
    private var metaText: some View {
        if showMeta {
            Text("\(entry.community.map { $0 + " · " } ?? "")\(entry.forum) · \(entry.visitedAt.formatted(date: .abbreviated, time: .shortened))")
                .themedText("meta", base: theme.metaBaseStyle,
                            baseColor: .secondary)
        }
    }
    var body: some View {
        HStack(alignment: theme.rowAlignment == "center"
               ? .center : .top, spacing: theme.widgetSpacing) {
            if showIcon, theme.communityIconPosition != "trailing" {
                CommunityIconView(urlString: entry.url,
                                  fallbackIcon: "globe", size: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                if metaFirst {
                    metaText
                    titleText
                } else {
                    titleText
                    metaText
                }
            }
            if showIcon, theme.communityIconPosition == "trailing" {
                Spacer(minLength: 8)
                CommunityIconView(urlString: entry.url,
                                  fallbackIcon: "globe", size: 24)
            }
        }
    }
}

// MARK: - Favorite forums

struct FavoriteForumsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: CommunityStore
    @EnvironmentObject private var forumStore: ForumStore
    @State private var searchText = ""
    @State private var showCustomization = false
    @AppStorage(FavoritesDisplaySettings.showStarKey)
    private var showStar = true
    @AppStorage(FavoritesDisplaySettings.showCommunityIconKey)
    private var showCommunityIcon = true
    @AppStorage(FavoritesDisplaySettings.showSearchKey)
    private var showSearch = true

    private var sections: [(community: Community, forums: [Forum])] {
        let query = searchText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return store.communities.compactMap { community in
            var forums = forumStore.favoriteForums(for: community)
            if !query.isEmpty,
               !community.name.localizedCaseInsensitiveContains(query) {
                forums = forums.filter {
                    $0.name.localizedCaseInsensitiveContains(query)
                }
            }
            return forums.isEmpty ? nil : (community, forums)
        }
    }
    private var hasFavorites: Bool {
        store.communities.contains {
            !forumStore.favoriteForums(for: $0).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !hasFavorites {
                    VStack(spacing: 12) {
                        Image(systemName: "star")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("즐겨찾기한 게시판이 없습니다")
                            .foregroundStyle(.secondary)
                    }
                } else if sections.isEmpty {
                    Text("검색 결과가 없습니다.")
                        .foregroundStyle(.secondary)
                } else {
                    List {
                        ForEach(sections, id: \.community.id) { section in
                            Section {
                                ForEach(section.forums) { forum in
                                    ListChevronNavigationLink(destination: PostListView(forum: forum),
                                        accessibilityLabel: forum.name) {
                                        // A per-forum icon wins over
                                        // the star; "none" hides both.
                                        if let icon = forumStore.iconOverride(for: forum) {
                                            if icon == "none" {
                                                Text(forum.name)
                                                    .themedText("forumName", base: .body,
                                                                baseColor: .primary)
                                            } else {
                                                Label(forum.name,
                                                      systemImage: ForumListDisplaySettings.symbol(for: icon))
                                                    .themedText("forumName", base: .body,
                                                                baseColor: .primary)
                                            }
                                        } else if showStar {
                                            Label(forum.name, systemImage: "star.fill")
                                                .themedText("forumName", base: .body,
                                                            baseColor: .primary)
                                        } else {
                                            Text(forum.name)
                                                .themedText("forumName", base: .body,
                                                            baseColor: .primary)
                                        }
                                    }
                                    .themedListRow()
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            forumStore.setFavorite(forum, isFavorite: false)
                                        } label: {
                                            Label("즐겨찾기 해제", systemImage: "star.slash")
                                        }
                                    }
                                }
                            } header: {
                                HStack(spacing: 6) {
                                    if showCommunityIcon {
                                        CommunityIconView(urlString: section.community.url,
                                                          fallbackIcon: section.community.icon,
                                                          size: 18)
                                    }
                                    ThemedSectionHeader(
                                        title: section.community.name)
                                }
                            }
                        }
                    }
                }
            }
            .themedList()
            .themedScreen("favorites")
            .navigationTitle("즐겨찾기")
            .favoritesSearchable(isPresented: showSearch,
                                 text: $searchText)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showCustomization = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("목록 커스터마이징")
                }
            }
            .onChange(of: showSearch) { _, shown in
                if !shown { searchText = "" }
            }
            .sheet(isPresented: $showCustomization) {
                FavoritesCustomizationSheet()
                    .customizationHalfSheet()
            }
        }
    }
}

#if DEBUG
/// Full app shell for live-preview verification: the same tab
/// structure and stores as CommunityApp, so add/edit sheets,
/// context menus, and navigation can be exercised in preview
/// without installing on a phone.
#Preview("Communities (full app)") {
    TabView {
        ContentView(selectedTab: .constant(0))
            .tabItem { Label("커뮤니티", systemImage: "person.3.fill") }
        FavoriteForumsView()
            .tabItem { Label("즐겨찾기", systemImage: "star.fill") }
        HistoryView()
            .tabItem { Label("기록", systemImage: "clock.arrow.circlepath") }
    }
    .environmentObject(CommunityStore())
    .environmentObject(ForumStore())
}
#endif

#if DEBUG
#Preview("Favorite forums") {
    let store = CommunityStore()
    let forumStore = ForumStore()
    let damoang = Community.defaults[0]
    let clien = Community.defaults[1]
    forumStore.setCache([ForumGroup(name: "커뮤", forums: [
        Forum(name: "자유게시판", url: "https://www.damoang.net/free", communityName: "다모앙"),
        Forum(name: "질문과 답변", url: "https://www.damoang.net/qa", communityName: "다모앙"),
        Forum(name: "새로운 소식", url: "https://www.damoang.net/new", communityName: "다모앙"),
    ])], usedFallback: false, for: damoang)
    forumStore.setCache([ForumGroup(name: "모두의광장", forums: [
        Forum(name: "모두의공원", url: "https://www.clien.net/service/board/park", communityName: "클리앙"),
    ])], usedFallback: false, for: clien)
    forumStore.favorites = ["https://www.damoang.net/free",
                            "https://www.damoang.net/new",
                            "https://www.clien.net/service/board/park"]
    return FavoriteForumsView()
        .environmentObject(store)
        .environmentObject(forumStore)
}
#endif


#if DEBUG
#Preview("History") {
    HistoryView(previewEntries: [
        HistoryEntry(title: "이재명씨, 너무 속 보이는 거 아닙니까?", url: "https://www.damoang.net/free/1",
                     community: "다모앙", forum: "자유게시판", visitedAt: Date()),
        HistoryEntry(title: "오늘의 스테이크.jpg", url: "https://www.damoang.net/free/2",
                     community: "다모앙", forum: "자유게시판", visitedAt: Date().addingTimeInterval(-3600)),
        HistoryEntry(title: "새로운 소식 샘플 제목입니다", url: "https://www.damoang.net/new/3",
                     community: "다모앙", forum: "새로운 소식", visitedAt: Date().addingTimeInterval(-86400)),
        HistoryEntry(title: "더쿠 스퀘어 샘플 글 제목입니다", url: "https://theqoo.net/square/4434855253",
                     community: "더쿠", forum: "스퀘어", visitedAt: Date().addingTimeInterval(-172800)),
    ])
}
#endif

// MARK: - Settings / AI provider visibility

/// Master AI feature toggle. When off, AI entry points
/// (analysis buttons, ask-Muse, provider settings) hide.
/// Applied site configs keep working; only AI UI is hidden.
enum AIFeatureSettings {
    static let enabledKey = "ai.enabled"
}

/// Which AI providers the analysis sheet's picker shows.
/// Hidden provider raw values, comma-joined in UserDefaults;
/// empty means all visible. At least one provider always
/// stays visible so the picker is never empty.
enum AIProviderVisibility {
    static let storageKey = "ai.hiddenProviders"

    static func hiddenSet(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init))
    }

    static func visibleProviders(_ raw: String) -> [SiteConfigAIProvider] {
        let hidden = hiddenSet(raw)
        let visible = SiteConfigAIProvider.allCases.filter {
            !hidden.contains($0.rawValue)
        }
        return visible.isEmpty ? [.Muse] : visible
    }
}

/// Toggle list for AI provider visibility, reached from the
/// gear button beside the analysis sheet's AI picker and
/// from the Settings tab.
struct AIProviderToggleListView: View {
    @AppStorage(AIProviderVisibility.storageKey)
    private var hiddenRaw = ""

    private var visibleCount: Int {
        AIProviderVisibility.visibleProviders(hiddenRaw).count
    }

    var body: some View {
        Form {
            Section {
                ForEach(SiteConfigAIProvider.allCases) { provider in
                    Toggle(LocalizedStringKey(provider.rawValue), isOn: Binding(
                        get: {
                            !AIProviderVisibility.hiddenSet(hiddenRaw)
                                .contains(provider.rawValue)
                        },
                        set: { isOn in
                            var hidden = AIProviderVisibility
                                .hiddenSet(hiddenRaw)
                            if isOn {
                                hidden.remove(provider.rawValue)
                            } else {
                                hidden.insert(provider.rawValue)
                            }
                            hiddenRaw = hidden.sorted()
                                .joined(separator: ",")
                        }))
                    // Keep at least one provider visible.
                    .disabled(visibleCount <= 1
                              && !AIProviderVisibility
                                  .hiddenSet(hiddenRaw)
                                  .contains(provider.rawValue))
                }
            } footer: {
                Text("끄면 AI 분석 화면의 AI 선택 목록에서 숨겨집니다. 최소 하나는 켜져 있어야 합니다.")
            }
        }
        .navigationTitle("AI 제공자 표시")
    }
}

/// Suggested-prompt chips in the Ask AI sheet. Stored as a
/// JSON array of strings; empty storage means the built-in
/// defaults, which localize with the UI language. Once the
/// user edits the list it is stored verbatim (their words,
/// their language), and resetting clears storage so the
/// localized defaults come back.
enum AskAIPromptPresets {
    static let storageKey = "ai.askPresets"
    static let maxCount = 20

    static var defaults: [String] {
        ["요약해줘", "사실 확인해줘", "댓글 반응은 어때?"]
            .map { LanguageSettings.localized($0) }
    }

    static func presets(from raw: String) -> [String] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder()
                  .decode([String].self, from: data)
        else { return defaults }
        return sanitized(decoded)
    }

    /// Trim, drop blanks, cap count and length. An empty
    /// result is a valid user choice (no chips), distinct
    /// from empty storage (defaults) because it encodes as
    /// "[]", not "".
    static func sanitized(_ list: [String]) -> [String] {
        list.map {
            String($0.trimmingCharacters(
                in: .whitespacesAndNewlines).prefix(500))
        }
        .filter { !$0.isEmpty }
        .prefix(maxCount)
        .map { $0 }
    }

    /// Storage value for an edited list; a list equal to the
    /// (localized) defaults collapses back to default state.
    static func rawValue(for list: [String]) -> String {
        let clean = sanitized(list)
        if clean == defaults { return "" }
        guard let data = try? JSONEncoder().encode(clean),
              let raw = String(data: data, encoding: .utf8)
        else { return "" }
        return raw
    }
}

/// Editor for the Ask AI suggested prompts, reached from
/// Settings → AI and from the edit button in the Ask AI
/// sheet itself. Edits save as they are made (blank rows
/// are dropped from storage), so there is no save step to
/// forget; reorder via drag (edit mode) or the up/down
/// buttons, delete via swipe or the trash button.
struct AskAIPromptPresetsEditorView: View {
    private struct Item: Identifiable {
        let id = UUID()
        var text: String
    }

    @AppStorage(AskAIPromptPresets.storageKey)
    private var presetsRaw = ""
    @State private var items: [Item]
    @State private var showResetConfirm = false
    @FocusState private var focusedID: UUID?

    init() {
        let raw = UserDefaults.standard
            .string(forKey: AskAIPromptPresets.storageKey) ?? ""
        _items = State(initialValue:
            AskAIPromptPresets.presets(from: raw)
                .map { Item(text: $0) })
    }

    var body: some View {
        List {
            Section {
                if items.isEmpty {
                    Text("제안 프롬프트가 없습니다. 추가하면 AI에게 묻기 화면에 칩으로 표시됩니다.")
                        .foregroundStyle(.secondary)
                }
                ForEach($items) { $item in
                    HStack(spacing: 8) {
                        TextField("프롬프트 입력", text: $item.text,
                                  axis: .vertical)
                            .lineLimit(1...3)
                            .focused($focusedID, equals: item.id)
                        Button {
                            move(item.id, by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .frame(minWidth: 44,
                                       minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(items.first?.id == item.id)
                        .accessibilityLabel("위로 이동")
                        Button {
                            move(item.id, by: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .frame(minWidth: 44,
                                       minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(items.last?.id == item.id)
                        .accessibilityLabel("아래로 이동")
                        Button(role: .destructive) {
                            items.removeAll { $0.id == item.id }
                        } label: {
                            Image(systemName: "trash")
                                .frame(minWidth: 44,
                                       minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("이 제안 삭제")
                    }
                    .buttonStyle(.borderless)
                }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { items.remove(atOffsets: $0) }
                Button {
                    let item = Item(text: "")
                    items.append(item)
                    focusedID = item.id
                } label: {
                    Label("제안 프롬프트 추가",
                          systemImage: "plus.circle")
                }
                .disabled(items.count >= AskAIPromptPresets.maxCount)
            } footer: {
                Text("AI에게 묻기 화면의 제안 칩으로 표시됩니다. 빈 항목은 저장되지 않으며, 최대 20개까지 추가할 수 있습니다.")
            }
            Section {
                Button("기본값으로 재설정", role: .destructive) {
                    showResetConfirm = true
                }
                .disabled(presetsRaw.isEmpty)
            }
        }
        .themedList()
        .navigationTitle("제안 프롬프트")
        .inlineTitleDisplayMode()
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
                    .themedEditButtonStyle()
            }
            #endif
        }
        .onChange(of: items.map(\.text)) { _, texts in
            presetsRaw = AskAIPromptPresets.rawValue(for: texts)
        }
        .alert("제안 프롬프트를 기본값으로 되돌릴까요?",
               isPresented: $showResetConfirm) {
            Button("기본값으로 재설정", role: .destructive) {
                items = AskAIPromptPresets.defaults
                    .map { Item(text: $0) }
                presetsRaw = ""
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id })
        else { return }
        let target = index + offset
        guard items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }
}

/// Community list display toggles, persisted in UserDefaults.
/// All default to shown.
enum CommunityListSettings {
    static let showEditButtonKey = "communityList.showEditButton"
    static let showAddButtonKey = "communityList.showAddButton"
    static let showSearchKey = "communityList.showSearch"
    static let showNonFavoritesKey = "communityList.showNonFavorites"
    static let showDescriptionKey = "communityList.showDescription"
}

/// In-app language selection. "system" follows the device
/// language; ko/en override via the locale environment for
/// immediate effect and AppleLanguages for the next launch
/// (bundle-localized strings outside SwiftUI).
enum LanguageSettings {
    static let key = "app.language"
    static let options: [(raw: String, label: String)] = [
        ("system", "시스템"),
        ("ko", "한국어"),
        ("en", "English"),
    ]

    static func locale(for raw: String) -> Locale {
        switch raw {
        case "ko": return Locale(identifier: "ko")
        case "en": return Locale(identifier: "en")
        default: return .autoupdatingCurrent
        }
    }

    /// Localize a plain string honoring the in-app language
    /// override (String(localized:) follows the system
    /// language until relaunch). Korean is the source
    /// language, so ko returns the key itself.
    static func localized(_ stringKey: String,
                          _ args: CVarArg...) -> String {
        let raw = UserDefaults.standard
            .string(forKey: LanguageSettings.key) ?? "system"
        let format: String
        switch raw {
        case "ko":
            format = stringKey
        case "en":
            if let path = Bundle.main.path(
                forResource: "en", ofType: "lproj"),
               let bundle = Bundle(path: path) {
                format = bundle.localizedString(
                    forKey: stringKey, value: stringKey, table: nil)
            } else {
                format = NSLocalizedString(stringKey, comment: "")
            }
        default:
            format = NSLocalizedString(stringKey, comment: "")
        }
        return args.isEmpty ? format
            : String(format: format, arguments: args)
    }

    static func apply(_ raw: String) {
        if raw == "ko" || raw == "en" {
            UserDefaults.standard.set([raw], forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }
}

extension View {
    /// `.searchable` only when the community-list search
    /// toggle is on; hiding it also clears any search text
    /// effect because the field can no longer be edited.
    @ViewBuilder
    func communityListSearchable(isPresented: Bool,
                                 text: Binding<String>) -> some View {
        if isPresented {
            #if os(iOS)
            searchable(
                text: text,
                placement: .navigationBarDrawer(
                    displayMode: .always),
                prompt: "커뮤니티 검색")
            #else
            searchable(text: text, prompt: "커뮤니티 검색")
            #endif
        } else {
            self
        }
    }
}

/// Which tabs the tab bar shows. Hidden tab tags,
/// comma-joined in UserDefaults; empty means all visible.
/// The Settings tab (tag 3) is never hideable, so there is
/// always a way back to these toggles.
enum TabBarSettings {
    static let hiddenTabsKey = "tabBar.hiddenTabs"
    static let hideableTabs: [(tag: Int, name: String,
                               icon: String)] = [
        (0, "커뮤니티", "person.3.fill"),
        (1, "즐겨찾기", "star.fill"),
        (2, "기록", "clock.arrow.circlepath"),
    ]

    static func hiddenSet(_ raw: String) -> Set<Int> {
        Set(raw.split(separator: ",").compactMap { Int($0) })
    }

    static func isVisible(_ tag: Int, _ raw: String) -> Bool {
        tag == 3 || !hiddenSet(raw).contains(tag)
    }

    static func firstVisibleTab(_ raw: String) -> Int {
        hideableTabs.first { isVisible($0.tag, raw) }?.tag ?? 3
    }
}

/// Settings tab: community list display toggles and the AI
/// provider visibility toggles.

// MARK: - Backup (favorites, edits, history)

/// One-file backup of the user's own Commuse data:
/// community list (order, favorites, custom sites, AI
/// site configs), forum favorites/renames/hidden/order/
/// icons, and the full visited history. Site logins,
/// cookies, and cached forum extractions are NOT
/// included — after a reinstall the user signs in again
/// on each site, and forum edits reapply automatically
/// when forums load because they are stored separately
/// from the extraction cache.
struct CommuseBackup: Codable {
    var kind: String = "commuse-backup"
    var version: Int = 1
    var exportedAt: Date
    var communities: [Community]
    var forumFavorites: [String]
    var forumHidden: [String]
    var forumOrder: [String: [String]]
    var forumNames: [String: String]
    var forumIcons: [String: String]
    var history: [HistoryEntry]
    var visited: [String]

    static let currentVersion = 1

    /// Full validation before anything is overwritten:
    /// an invalid or incompatible file is rejected with
    /// current data untouched.
    var validationProblem: String? {
        if kind != "commuse-backup" {
            return LanguageSettings.localized(
                "Commuse 백업 파일이 아닙니다.")
        }
        if version != Self.currentVersion {
            return LanguageSettings.localized(
                "지원하지 않는 백업 버전입니다 (version %lld)",
                version)
        }
        if communities.isEmpty {
            return LanguageSettings.localized(
                "백업에 커뮤니티 목록이 없습니다.")
        }
        func isWebURL(_ string: String) -> Bool {
            guard let url = URL(string: string),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  url.host != nil else { return false }
            return true
        }
        if communities.contains(where: {
            !isWebURL($0.url)
        }) {
            return LanguageSettings.localized(
                "백업에 올바르지 않은 커뮤니티 주소가 있습니다.")
        }
        if history.contains(where: {
            !isWebURL($0.url)
        }) {
            return LanguageSettings.localized(
                "백업에 올바르지 않은 기록 주소가 있습니다.")
        }
        return nil
    }

    static func parse(_ text: String) -> CommuseBackup? {
        guard let data = text.data(using: .utf8) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(
            CommuseBackup.self, from: data)
    }

    var jsonData: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,
                                    .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(self)) ?? Data()
    }

    var summary: String {
        LanguageSettings.localized(
            "커뮤니티 %lld개 · 즐겨찾기 게시판 %lld개 · 기록 %lld개",
            communities.count, forumFavorites.count,
            history.count)
    }
}

struct CommuseBackupFile: Transferable {
    let backup: CommuseBackup

    var fileName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "commuse-backup-"
            + formatter.string(from: backup.exportedAt)
            + ".commuse-backup.json"
    }

    static var transferRepresentation:
        some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) {
            file in
            let url = FileManager.default
                .temporaryDirectory
                .appendingPathComponent(file.fileName)
            try file.backup.jsonData.write(
                to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

struct SettingsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: CommunityStore
    @EnvironmentObject private var forumStore: ForumStore
    @AppStorage(ForumListDisplaySettings.showIconKey)
    private var showForumIcon = true
    @AppStorage(ForumListDisplaySettings.iconStyleKey)
    private var forumIconStyle =
        ForumListDisplaySettings.defaultIconStyle
    @AppStorage(AIProviderVisibility.storageKey)
    private var hiddenRaw = ""
    @AppStorage(AskAIPromptPresets.storageKey)
    private var askPresetsRaw = ""
    @AppStorage(CommunityListSettings.showEditButtonKey)
    private var showEditButton = true
    @AppStorage(CommunityListSettings.showAddButtonKey)
    private var showAddButton = true
    @AppStorage(CommunityListSettings.showSearchKey)
    private var showSearch = true
    @AppStorage(CommunityListSettings.showNonFavoritesKey)
    private var showNonFavorites = true
    @AppStorage(CommunityListSettings.showDescriptionKey)
    private var showDescription = true
    @AppStorage(LanguageSettings.key)
    private var language = "system"
    @AppStorage(ListDisplaySettings.showChevronKey)
    private var showListChevron = true
    @AppStorage(TabBarSettings.hiddenTabsKey)
    private var hiddenTabsRaw = ""
    @AppStorage(AIFeatureSettings.enabledKey)
    private var aiEnabled = true
    @AppStorage(ReaderFontSettings.fontKey)
    private var readerFont = "site"
    @AppStorage(ReaderFontSettings.sizeKey)
    private var readerFontSize = 0.0
    @AppStorage(ReaderFontSettings.lineHeightKey)
    private var readerLineHeight = 0.0
    @AppStorage(ReaderFontSettings.customCSSKey)
    private var readerCustomCSS = ""
    @AppStorage(ReaderFontSettings.customFontNameKey)
    private var readerCustomFontName: String?
    @State private var showSitePackExport = false
    @State private var showSkinPackExport = false
    @State private var showBundleImporter = false
    @State private var bundleImportError: String?
    @State private var showCommunityListCustomization = false
    @State private var showFavoritesCustomization = false
    @State private var showHistoryCustomization = false
    @State private var showBackupImporter = false
    @State private var pendingBackup: CommuseBackup?
    @State private var backupMessage: String?
    @State private var backupError: String?
    @State private var backupFile: CommuseBackupFile?

    private var currentBackup: CommuseBackup {
        CommuseBackup(
            exportedAt: Date(),
            communities: store.communities,
            forumFavorites: forumStore.favorites.sorted(),
            forumHidden: forumStore.hidden.sorted(),
            forumOrder: forumStore.order,
            forumNames: forumStore.names,
            forumIcons: forumStore.icons,
            history: HistoryEntry.load(),
            visited: UserDefaults.standard
                .stringArray(forKey: "postList.visited") ?? [])
    }

    private func restoreBackup(_ backup: CommuseBackup) {
        // Validation already passed; apply everything.
        // Forum edits live outside the extraction cache,
        // so they reapply when forums load.
        store.communities = backup.communities
        forumStore.favorites = Set(backup.forumFavorites)
        forumStore.hidden = Set(backup.forumHidden)
        forumStore.order = backup.forumOrder
        forumStore.names = backup.forumNames
        forumStore.icons = backup.forumIcons
        HistoryEntry.save(backup.history)
        UserDefaults.standard.set(
            backup.visited, forKey: "postList.visited")
        backupMessage = LanguageSettings.localized(
            "백업을 복원했습니다. %@", backup.summary)
    }

    /// Extracted so the Settings body type-checks:
    /// ShareLink with a Transferable item inline in the
    /// long Form exceeded the compiler's budget.
    private var backupSection: some View {
        // Snapshot built on tap, not in body: it decodes
        // the full history, and Settings body evaluates
        // far more often than anyone exports a backup.
        Section(
            header: Text("백업"),
            footer: Text("즐겨찾기, 게시판 이름·숨김·순서 편집, 방문 기록을 파일 하나로 저장합니다. 사이트 로그인과 쿠키는 포함되지 않습니다.")
        ) {
            Button {
                backupFile = CommuseBackupFile(
                    backup: currentBackup)
            } label: {
                Label("백업 파일 내보내기",
                      systemImage: "square.and.arrow.up")
            }
            .sheet(isPresented: Binding(
                get: { backupFile != nil },
                set: { if !$0 { backupFile = nil } }
            )) {
                if let backupFile {
                    VStack(spacing: 16) {
                        Text(backupFile.fileName)
                            .font(.headline)
                        Text(backupFile.backup.summary)
                            .foregroundStyle(.secondary)
                        ShareLink(
                            item: backupFile,
                            preview: SharePreview(
                                backupFile.fileName)) {
                            Label("공유",
                                  systemImage:
                                    "square.and.arrow.up")
                        }
                        .themedProminentButtonStyle()
                    }
                    .padding()
                    .mediumSheet()
                }
            }
            Button {
                showBackupImporter = true
            } label: {
                Label("백업 파일에서 복원",
                      systemImage: "square.and.arrow.down")
            }
        }
    }

    private var effectiveReaderFont: String {
        theme.readerFont ?? readerFont
    }
    /// Mirrors ReaderFontSettings: a theme font name
    /// wins; the global custom font applies only when
    /// the theme specifies no reader font at all.
    private var effectiveReaderFontName: String? {
        theme.readerFontName
            ?? (theme.readerFont == nil
                ? readerCustomFontName : nil)
    }
    private var readerFontNameIsThemeSpecified: Bool {
        theme.readerFontName != nil || theme.readerFont != nil
    }
    private var effectiveReaderFontSize: Double {
        theme.readerFontSize ?? readerFontSize
    }
    private var effectiveReaderLineHeight: Double {
        theme.readerLineHeight ?? readerLineHeight
    }
    private var themeSpecifiesReaderValue: Bool {
        theme.readerFont != nil
            || theme.readerFontName != nil
            || theme.readerFontSize != nil
            || theme.readerLineHeight != nil
            || !(theme.readerCSS ?? "")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty
    }

    /// Preview size for the effective floor (Dynamic Type
    /// steps included), capped so AX steps don't blow up
    /// Settings.
    private var previewFontSize: Double {
        Double(min(ReaderFontSettings.resolvedSize(
            effectiveReaderFontSize) ?? 17, 34))
    }

    private var readerPreviewFont: Font {
        if let name = effectiveReaderFontName,
           CustomFontStore.isAvailable(name) {
            return .custom(name, size: previewFontSize)
        }
        switch effectiveReaderFont {
        case "serif":
            return .system(size: previewFontSize,
                           design: .serif)
        case "mono", "monospaced":
            return .system(size: previewFontSize,
                           design: .monospaced)
        case "rounded":
            return .system(size: previewFontSize,
                           design: .rounded)
        default:
            return .system(size: previewFontSize)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("언어") {
                    Picker("언어", selection: $language) {
                        ForEach(LanguageSettings.options,
                                id: \.raw) { option in
                            Text(LocalizedStringKey(option.label))
                                .tag(option.raw)
                        }
                    }
                    .themedPickerStyle()
                    .onChange(of: language) { _, raw in
                        LanguageSettings.apply(raw)
                    }
                }
                Section("테마") {
                    ListChevronNavigationLink(
                        destination: ThemeSettingsView()) {
                        Label("테마", systemImage: "paintpalette")
                    }
                }
                Section("프리셋") {
                    ListChevronNavigationLink(
                        destination: PresetListView()) {
                        Label("프리셋", systemImage: "rectangle.stack")
                    }
                }
                Section("팩 · 번들") {
                    ListChevronNavigationLink(
                        destination: BundleEditorView()) {
                        Label("번들 에디터",
                              systemImage: "shippingbox")
                    }
                    Button {
                        showSitePackExport = true
                    } label: {
                        Label("사이트 팩 내보내기",
                              systemImage: "globe")
                    }
                    Button {
                        showSkinPackExport = true
                    } label: {
                        Label("스킨 팩 내보내기",
                              systemImage: "paintpalette")
                    }
                    Button {
                        showBundleImporter = true
                    } label: {
                        Label("팩·번들 파일에서 가져오기",
                              systemImage: "square.and.arrow.down")
                    }
                }
                backupSection
                Section("목록") {
                    EffectiveThemeToggle(
                        title: "목록 꺾쇠 표시",
                        themeValue: theme.showListChevron,
                        storedValue: $showListChevron)
                }
                Section("커뮤니티 목록") {
                    Button {
                        showCommunityListCustomization = true
                    } label: {
                        Label("미리보기로 조정",
                              systemImage: "slider.horizontal.3")
                    }
                    Toggle("편집 버튼 표시", isOn: $showEditButton)
                    Toggle("추가 버튼 표시 (+)", isOn: $showAddButton)
                    Toggle("검색 표시", isOn: $showSearch)
                    Toggle("즐겨찾기 아닌 목록 표시",
                           isOn: $showNonFavorites)
                    EffectiveThemeToggle(
                        title: "설명 표시",
                        themeValue:
                            theme.showCommunityDescription,
                        storedValue: $showDescription)
                }
                Section("게시판 목록") {
                    // Same keys as the forum-list half sheet's
                    // eye tab; a theme-specified icon toggle
                    // shows its effective value disabled, as
                    // in the sheet.
                    EffectiveThemeToggle(
                        title: "아이콘 표시",
                        themeValue: theme.showForumIcon,
                        storedValue: $showForumIcon)
                    ForumIconStylePicker(
                        selection: $forumIconStyle)
                }
                Section("즐겨찾기 · 기록") {
                    Button {
                        showFavoritesCustomization = true
                    } label: {
                        Label("즐겨찾기 미리보기로 조정",
                              systemImage: "star")
                    }
                    Button {
                        showHistoryCustomization = true
                    } label: {
                        Label("기록 미리보기로 조정",
                              systemImage: "clock.arrow.circlepath")
                    }
                }
                Section("탭 바") {
                    ForEach(TabBarSettings.hideableTabs,
                            id: \.tag) { tab in
                        Toggle(isOn: Binding(
                            get: {
                                TabBarSettings.isVisible(
                                    tab.tag, hiddenTabsRaw)
                            },
                            set: { isOn in
                                var hidden = TabBarSettings
                                    .hiddenSet(hiddenTabsRaw)
                                if isOn {
                                    hidden.remove(tab.tag)
                                } else {
                                    hidden.insert(tab.tag)
                                }
                                hiddenTabsRaw = hidden.sorted()
                                    .map(String.init)
                                    .joined(separator: ",")
                            })) {
                            Label(LocalizedStringKey(tab.name), systemImage: tab.icon)
                        }
                    }
                    Label("설정", systemImage: "gearshape")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Picker(selection: Binding(
                        get: { effectiveReaderFont },
                        set: { readerFont = $0 })) {
                        ForEach(ReaderFontSettings.fonts,
                                id: \.raw) { font in
                            Text(LocalizedStringKey(font.label)).tag(font.raw)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("글꼴")
                            if theme.readerFont != nil {
                                ThemeSpecifiedBadge()
                            }
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerFont != nil)
                    HStack(spacing: 6) {
                        CustomFontPicker(
                            label: "리더 커스텀 폰트",
                            selection: Binding(
                                get: { effectiveReaderFontName },
                                set: {
                                    readerCustomFontName = $0
                                }))
                        if readerFontNameIsThemeSpecified {
                            ThemeSpecifiedBadge()
                        }
                    }
                    .disabled(readerFontNameIsThemeSpecified)
                    Picker(selection: Binding(
                        get: { effectiveReaderFontSize },
                        set: { readerFontSize = $0 })) {
                        ForEach(ReaderFontSettings.sizeOptions,
                                id: \.value) { option in
                            Text(LocalizedStringKey(option.label)).tag(option.value)
                        }
                        if !ReaderFontSettings.sizeOptions
                            .contains(where: {
                                $0.value
                                    == effectiveReaderFontSize
                            }) {
                            Text(String(format: "%.0f",
                                        effectiveReaderFontSize))
                                .tag(effectiveReaderFontSize)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("글자 크기 (최소)")
                            if theme.readerFontSize != nil {
                                ThemeSpecifiedBadge()
                            }
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerFontSize != nil)
                    Picker(selection: Binding(
                        get: { effectiveReaderLineHeight },
                        set: { readerLineHeight = $0 })) {
                        Text("사이트 기본").tag(0.0)
                        ForEach([1.4, 1.6, 1.8, 2.0],
                                id: \.self) { height in
                            Text(String(format: "%.1f", height))
                                .tag(height)
                        }
                        if ![0.0, 1.4, 1.6, 1.8, 2.0]
                            .contains(effectiveReaderLineHeight) {
                            Text(String(format: "%.2f",
                                        effectiveReaderLineHeight))
                                .tag(effectiveReaderLineHeight)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("줄간격")
                            if theme.readerLineHeight != nil {
                                ThemeSpecifiedBadge()
                            }
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerLineHeight != nil)
                    Text("리더 모드 미리보기입니다. 글꼴과 크기, 줄간격이 글 본문에 이렇게 적용됩니다.")
                        .font(readerPreviewFont)
                        .lineSpacing(
                            effectiveReaderLineHeight > 0
                            ? (effectiveReaderLineHeight - 1.2)
                                * previewFontSize / 1.7
                            : 2)
                        .foregroundStyle(.secondary)
                    ListChevronNavigationLink(
                        destination: ReaderCustomCSSEditView()) {
                        HStack(spacing: 6) {
                            Label("사용자 지정 CSS",
                                  systemImage: "curlybraces")
                            if !(theme.readerCSS ?? "")
                                .trimmingCharacters(
                                    in: .whitespacesAndNewlines)
                                .isEmpty {
                                ThemeSpecifiedBadge()
                            }
                            Spacer()
                            Text(readerCustomCSS
                                .trimmingCharacters(
                                    in: .whitespacesAndNewlines)
                                .isEmpty ? LocalizedStringKey("없음") : LocalizedStringKey("사용 중"))
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("리더 모드")
                } footer: {
                    if themeSpecifiesReaderValue {
                        Text("테마 지정 값은 현재 테마에서 이 설정보다 우선합니다. 테마 CSS는 사용자 지정 CSS 뒤에 적용되어 겹치는 규칙을 덮을 수 있습니다.")
                    }
                }
                Section("AI") {
                    Toggle("AI 기능 사용", isOn: $aiEnabled)
                    if aiEnabled {
                    ListChevronNavigationLink(
                        destination: AIProviderToggleListView()) {
                        HStack {
                            Label("AI 제공자 표시",
                                  systemImage: "sparkles")
                            Spacer()
                            Text("\(AIProviderVisibility.visibleProviders(hiddenRaw).count)/\(SiteConfigAIProvider.allCases.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ListChevronNavigationLink(
                        destination: AskAIPromptPresetsEditorView()) {
                        HStack {
                            Label("AI에게 묻기 제안 프롬프트",
                                  systemImage: "text.bubble")
                            Spacer()
                            Text("\(AskAIPromptPresets.presets(from: askPresetsRaw).count)개")
                                .foregroundStyle(.secondary)
                        }
                    }
                    }
                }
            }
            .themedList()
            .themedScreen("settings")
            .navigationTitle("설정")
            .sheet(isPresented: $showSitePackExport) {
                SitePackExportView()
            }
            .sheet(isPresented: $showSkinPackExport) {
                SkinPackExportView()
            }
            .fileImporter(isPresented: $showBundleImporter,
                          allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    let scoped = url
                        .startAccessingSecurityScopedResource()
                    defer {
                        if scoped {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    if let text = try? String(
                        contentsOf: url, encoding: .utf8),
                       let package = PackImport.parseAny(text) {
                        ThemeStore.beginPackPreview(package)
                    } else {
                        bundleImportError = String(localized:
                            "팩·번들 파일을 읽을 수 없습니다.")
                    }
                case .failure(let error):
                    bundleImportError = error.localizedDescription
                }
            }
            .alert("팩·번들을 가져오지 못했습니다", isPresented: Binding(
                get: { bundleImportError != nil },
                set: { if !$0 { bundleImportError = nil } }
            )) {
                Button("확인", role: .cancel) {
                    bundleImportError = nil
                }
            } message: {
                Text(LocalizedStringKey(bundleImportError ?? ""))
            }
            .fileImporter(isPresented: $showBackupImporter,
                          allowedContentTypes: [.json]) {
                result in
                switch result {
                case .success(let url):
                    let scoped = url
                        .startAccessingSecurityScopedResource()
                    defer {
                        if scoped {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    guard let text = try? String(
                        contentsOf: url, encoding: .utf8),
                          let backup =
                            CommuseBackup.parse(text)
                    else {
                        backupError = LanguageSettings
                            .localized(
                            "백업 파일을 읽을 수 없습니다. 기존 데이터는 그대로 유지됩니다.")
                        return
                    }
                    if let problem =
                        backup.validationProblem {
                        backupError = problem + " "
                            + LanguageSettings.localized(
                                "기존 데이터는 그대로 유지됩니다.")
                    } else {
                        pendingBackup = backup
                    }
                case .failure(let error):
                    backupError =
                        error.localizedDescription
                }
            }
            .confirmationDialog(
                "백업을 복원할까요?",
                isPresented: Binding(
                    get: { pendingBackup != nil },
                    set: { if !$0 {
                        pendingBackup = nil
                    } }),
                titleVisibility: .visible,
                presenting: pendingBackup) { backup in
                Button("복원", role: .destructive) {
                    restoreBackup(backup)
                    pendingBackup = nil
                }
                Button("취소", role: .cancel) {
                    pendingBackup = nil
                }
            } message: { backup in
                Text("현재 즐겨찾기, 편집, 기록을 백업 내용으로 교체합니다. \(backup.summary)")
            }
            .alert("백업", isPresented: Binding(
                get: { backupMessage != nil },
                set: { if !$0 { backupMessage = nil } }
            )) {
                Button("확인", role: .cancel) {
                    backupMessage = nil
                }
            } message: {
                Text(LocalizedStringKey(
                    backupMessage ?? ""))
            }
            .alert("백업을 복원하지 못했습니다",
                   isPresented: Binding(
                    get: { backupError != nil },
                    set: { if !$0 {
                        backupError = nil
                    } })) {
                Button("확인", role: .cancel) {
                    backupError = nil
                }
            } message: {
                Text(LocalizedStringKey(
                    backupError ?? ""))
            }
            .customizationPreview(
                isPresented: $showCommunityListCustomization) {
                ContentView(selectedTab: .constant(0),
                            previewOnly: true)
            } sheet: {
                CommunityListCustomizationSheet()
            }
            .customizationPreview(
                isPresented: $showFavoritesCustomization) {
                FavoriteForumsView()
            } sheet: {
                FavoritesCustomizationSheet()
            }
            .customizationPreview(
                isPresented: $showHistoryCustomization) {
                HistoryView()
            } sheet: {
                HistoryCustomizationSheet()
            }
        }
    }
}

/// Community-list display toggles in a half sheet. Bound to
/// the same AppStorage keys the list itself reads, so every
/// change updates the list visible behind the sheet live.
struct CommunityListCustomizationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @AppStorage(CommunityListSettings.showEditButtonKey)
    private var showEditButton = true
    @AppStorage(CommunityListSettings.showAddButtonKey)
    private var showAddButton = true
    @AppStorage(CommunityListSettings.showSearchKey)
    private var showSearch = true
    @AppStorage(CommunityListSettings.showNonFavoritesKey)
    private var showNonFavorites = true
    @AppStorage(CommunityListSettings.showDescriptionKey)
    private var showDescription = true

    var body: some View {
        ListCustomizationSheetScaffold(
            theme: theme,
            groups: [TextWidgetGroup(
                        title: "행",
                        elements: ["communityName",
                                   "communityDescription"]),
                     TextWidgetGroup(title: "섹션",
                                     elements: ["sectionHeader"])]) {
                Section("커뮤니티 목록") {
                    Toggle("편집 버튼 표시", isOn: $showEditButton)
                    Toggle("추가 버튼 표시 (+)", isOn: $showAddButton)
                    Toggle("검색 표시", isOn: $showSearch)
                    Toggle("즐겨찾기 아닌 목록 표시",
                           isOn: $showNonFavorites)
                    EffectiveThemeToggle(
                        title: "설명 표시",
                        themeValue:
                            theme.showCommunityDescription,
                        storedValue: $showDescription)
                }
        }
    }
}

/// Settings entry point: the real screen fills the screen
/// as a live preview background, then the customization
/// half sheet slides up over it. Dismissing the sheet
/// leaves the preview too.
struct HalfSheetCustomizationPreview<Content: View,
                                     Sheet: View>: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showSheet = false
    let content: () -> Content
    let sheet: () -> Sheet

    var body: some View {
        content()
            .allowsHitTesting(false)
            .task {
                // Let the preview land first, then slide the
                // half sheet up over it.
                try? await Task.sleep(for: .milliseconds(350))
                showSheet = true
            }
            .sheet(isPresented: $showSheet,
                   onDismiss: { dismiss() }) {
                sheet()
                    .customizationHalfSheet()
            }
    }
}

/// Editor for user-authored reader-mode CSS. Bound straight
/// to UserDefaults, so edits apply live to an open post
/// (WebViewModel observes defaults changes). Empty = off.
struct ReaderCustomCSSEditView: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(ReaderFontSettings.customCSSKey)
    private var customCSS = ""
    @State private var showClearConfirm = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("리더 모드 글 페이지에 그대로 주입됩니다. 비워 두면 적용되지 않습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if !(theme.readerCSS ?? "")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty {
                Label("현재 테마의 리더 CSS가 이 CSS 뒤에 적용되어 겹치는 규칙을 덮을 수 있습니다.",
                      systemImage: "paintpalette")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $customCSS)
                    .focused($editorFocused)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3)))
                if customCSS.isEmpty {
                    Text("body { letter-spacing: -0.02em; }\np { margin-bottom: 1.2em; }")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            HStack {
                Text("\(customCSS.count)자")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("지우기", role: .destructive) {
                    showClearConfirm = true
                }
                .disabled(customCSS.isEmpty)
            }
        }
        .padding()
        .navigationTitle("사용자 지정 CSS")
        .inlineTitleDisplayMode()
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("완료") { editorFocused = false }
            }
        }
        #endif
        .confirmationDialog(
            "사용자 지정 CSS를 지울까요?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible) {
            Button("지우기", role: .destructive) {
                customCSS = ""
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("입력한 CSS가 모두 삭제됩니다.")
        }
    }
}

// MARK: - AI site analysis / config import

/// Result of dry-running a SiteConfig against live pages.
struct SiteConfigPreview {
    var groups: [ForumGroup] = []
    var samplePosts: [Post] = []
    /// Board the sample posts came from (first board found).
    var sampleBoard: Forum? = nil
    var error: String? = nil
    /// Menu page the preview actually fetched, and its size —
    /// part of the AI feedback text when the preview fails.
    var menuURL: String? = nil
    var menuHTMLBytes: Int? = nil
    /// Embedded-data hints excerpt of the menu page structure
    /// summary (sanitized samples included), for AI feedback.
    var structureExcerpt: String? = nil
    var boardCount: Int { groups.flatMap { $0.forums }.count }
    /// Failure or warning worth sending back to the AI that
    /// wrote the config: an error, no boards, or boards but
    /// no sample posts from the first board.
    var needsFeedback: Bool {
        error != nil || boardCount == 0 || samplePosts.isEmpty
    }
}

/// Fetch the menu page (and one sample board) and run the config
/// parser over them. Nothing is saved here — preview only.
@MainActor
func previewSiteConfig(_ config: SiteConfig, community: Community) async -> SiteConfigPreview {
    var preview = SiteConfigPreview()
    let problems = config.validationProblems
    guard problems.isEmpty else {
        preview.error = problems.joined(separator: "\n")
        return preview
    }
    do {
        let menuURL = config.menuURL ?? config.baseURL
        preview.menuURL = menuURL
        let html = try await ForumService.shared.fetchHTML(urlString: menuURL)
        preview.menuHTMLBytes = html.utf8.count
        // Keep the embedded-data hints (with sanitized samples)
        // for AI feedback; the link-pattern list after them is
        // long and the AI already had it in the prompt.
        let summary = ForumService.shared.structureSummary(
            urlString: menuURL, html: html)
        preview.structureExcerpt = String(
            summary.components(separatedBy: "\n링크 경로 패턴").first?
                .prefix(3000) ?? summary.prefix(3000))
        preview.groups = ForumService.shared.configForumGroups(
            community: community, config: config, html: html) ?? []
        if let firstBoard = preview.groups.flatMap({ $0.forums }).first {
            let fetchURL: String
            switch ForumService.shared.scriptFetchTarget(
                config: config, boardURL: firstBoard.url, page: 1,
                boardName: firstBoard.name) {
            case .url(let url): fetchURL = url
            case .useDefault, .noMorePages: fetchURL = firstBoard.url
            }
            if let baseURL = URL(string: fetchURL),
               let boardHTML = try? await ForumService.shared.fetchHTML(urlString: fetchURL) {
                preview.sampleBoard = firstBoard
                preview.samplePosts = ForumService.shared.configPosts(
                    config: config, html: boardHTML, baseURL: baseURL,
                    page: 1, boardName: firstBoard.name,
                    boardURL: firstBoard.url) ?? []
            }
        }
        if preview.boardCount == 0 {
            preview.error = config.hasScript
                ? "게시판을 찾지 못했습니다. 스크립트를 확인해 주세요."
                : "게시판을 찾지 못했습니다. 패턴을 확인해 주세요."
        }
    } catch {
        preview.error = "페이지를 불러오지 못했습니다: \(error.localizedDescription)"
    }
    return preview
}

/// Preview shared by the analysis sheet and deep-link import:
/// the boards the config finds and a real post list from the
/// first board, both tappable before anything is applied — a
/// board opens its post list (the Forum carries the unapplied
/// config, so parsing already uses it) and a post opens in
/// reader mode by URL. Nothing is saved by browsing here.
/// Feedback text for the AI that wrote a config whose preview
/// failed or warned: what the app actually found (real counts),
/// the contract revision/URL, the full config (script
/// included), and the embedded-data hints of the fetched menu
/// page — everything needed to fix it in one round trip,
/// without the user having to describe the failure.
func siteConfigFeedbackText(config: SiteConfig,
                            preview: SiteConfigPreview) -> String {
    var lines: [String] = []
    lines.append("Commuse 사이트 설정 미리보기 피드백입니다. 아래 설정을 앱에서 미리보기했더니 실패/경고가 나왔습니다. 원인을 고쳐 수정된 설정 파일을 다시 주세요.")
    lines.append("")
    lines.append("[미리보기 결과]")
    lines.append("- 사이트: \(config.name.isEmpty ? config.baseURL : config.name) (\(config.baseURL))")
    lines.append("- 설정 버전: v\(config.version)\(config.hasScript ? " (스크립트 포함)" : "")")
    lines.append("- 생성 AI: \(config.generatedBy ?? "미상 (generatedBy 없음)")")
    if let menuURL = preview.menuURL {
        lines.append("- 가져온 메뉴 페이지: \(menuURL)"
                     + (preview.menuHTMLBytes.map { " (HTML \($0)바이트)" } ?? ""))
    }
    lines.append("- 찾은 게시판: \(preview.boardCount)개 · 그룹 \(preview.groups.count)개")
    lines.append("- 샘플 글: \(preview.samplePosts.count)개"
                 + (preview.sampleBoard.map { " (게시판: \($0.name))" } ?? ""))
    if let error = preview.error {
        lines.append("- 오류: \(error)")
    } else if preview.boardCount > 0, preview.samplePosts.isEmpty {
        lines.append("- 경고: 게시판은 찾았지만 첫 게시판에서 샘플 글을 하나도 추출하지 못했습니다.")
    }
    lines.append("")
    lines.append("[계약]")
    lines.append("전체 계약(개정판 3): https://muse.ai/s/commuse-site-config-contract-xri6xq8xdxv3qxgxl/0TpcGoN7q26i3eypI6zcrvm7BYbzT7y3GJ-XxbpIPh8 — 브라우징 가능하면 이 버전을 따르세요. 앱 지원 상한은 개정판 3입니다.")
    lines.append("스킬: https://github.com/kewlmuse/commuse-config-skill — 브라우징 가능하면 SKILL.md 워크플로와 검증 스크립트(scripts/validate.mjs)로 자가검증한 뒤 반환하세요.")
    if config.hasScript {
        lines.append("흔한 실패 원인: 중첩 리터럴을 비탐욕 정규식으로 잘라 JSON.parse가 실패하고 catch가 빈 배열을 반환하는 경우, 확인되지 않은 전역 변수(window.postsData 등)를 지어낸 경우. 앱 호스트 헬퍼 extractLiteral(html, 이름)으로 리터럴을 추출하세요(예: extractLiteral(html, \"menus\")). 예외를 삼키지 마세요.")
        lines.append("참고: boards(html, url)의 html은 메뉴 페이지 HTML 전체입니다. 게시판 데이터가 application/json 블록이 아니라 일반 <script> 안의 JS 변수 리터럴(menus:[...] 등)에 있을 수 있으니, 아래 구조 요약의 임베디드 데이터 힌트와 샘플 객체를 근거로 실제 데이터 위치를 파싱하세요. 샘플의 \"<string>\"/123은 자리표시자이니 하드코딩하지 마세요.")
    }
    if let excerpt = preview.structureExcerpt, !excerpt.isEmpty {
        lines.append("")
        lines.append("[메뉴 페이지 구조 요약 핵심 — 임베디드 데이터 힌트]")
        lines.append(excerpt)
    }
    lines.append("")
    lines.append("[실패한 설정 전문]")
    lines.append("```json")
    lines.append(config.jsonString)
    lines.append("```")
    lines.append("")
    lines.append("[요청]")
    lines.append("수정된 설정을 \(config.name.isEmpty ? "사이트" : config.name).commuse.json 파일 첨부로 다시 주세요."
                 + (config.hasScript
                    ? " 스크립트(v2) 설정은 commuse://import 링크로 받을 수 없습니다(앱이 거부). 파일로만 주세요."
                    : " 파일이 어려우면 commuse://import 링크도 됩니다."))
    lines.append("지어내지 말고 위 구조 요약/샘플에 근거해서 고치세요. 확실하지 않은 필드는 비워 두세요.")
    return lines.joined(separator: "\n")
}

/// Copy-to-clipboard that works on both platforms (the
/// analysis sheet has its own copyPrompt; this is shared by
/// the preview feedback buttons).
@MainActor
func copyToPasteboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #else
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
    CopyToastCenter.shared.show()
}

/// Transient "복사했습니다" toast shown after any copy button,
/// so the user gets visible confirmation (success feedback
/// must be visible, or the button looks dead).
@MainActor
final class CopyToastCenter: ObservableObject {
    static let shared = CopyToastCenter()
    @Published var visible = false
    private var hideTask: Task<Void, Never>?

    func show() {
        hideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) { visible = true }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { visible = false }
        }
    }
}

private struct CopyToastModifier: ViewModifier {
    @ObservedObject private var center = CopyToastCenter.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if center.visible {
                Label("복사했습니다", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 6, y: 2)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    /// Attach to root and to sheets containing copy buttons
    /// (a root overlay does not show above a presented sheet).
    func copyToast() -> some View { modifier(CopyToastModifier()) }
}

struct SiteConfigPreviewView: View {
    let preview: SiteConfigPreview
    let config: SiteConfig
    @State private var feedbackCopied = false
    @State private var scriptExpanded = false
    /// Preview board groups start collapsed; the label shows
    /// the child (board) count.
    @State private var expandedGroups: Set<String> = []

    /// Host shown for rows pointing off the config's own host,
    /// so deceptive cross-host links are visible before
    /// applying (off-host rows are allowed for CDN boards).
    private func offHost(_ urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased(),
              let baseHost = URL(string: config.baseURL)?.host?.lowercased()
        else { return nil }
        func bare(_ host: String) -> String {
            var result = host
            if result.hasPrefix("www.") { result = String(result.dropFirst(4)) }
            if result.hasPrefix("m.") { result = String(result.dropFirst(2)) }
            return result
        }
        return bare(host) == bare(baseHost) ? nil : host
    }

    var body: some View {
        if let generatedBy = config.generatedBy,
           !generatedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Label("생성 AI: \(generatedBy)", systemImage: "sparkles")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if config.hasScript {
            Label("스크립트 포함 — 적용하면 이 스크립트가 게시판/글 목록을 만듭니다",
                  systemImage: "scroll")
                .font(.footnote.bold())
                .foregroundStyle(.orange)
            DisclosureGroup("스크립트 소스 보기", isExpanded: $scriptExpanded) {
                ScrollView {
                    Text(config.script ?? "")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 240)
            }
            .font(.footnote)
        }
        if let error = preview.error {
            Text(error).foregroundStyle(.red).font(.footnote)
        }
        if preview.needsFeedback {
            // Send the failure back to the AI that wrote the
            // config (e.g. ChatGPT free): one tap copies a
            // complete feedback text to paste into that chat.
            Button {
                copyToPasteboard(siteConfigFeedbackText(
                    config: config, preview: preview))
                feedbackCopied = true
            } label: {
                Label(feedbackCopied
                      ? LocalizedStringKey("피드백 복사됨 — AI 대화에 붙여넣으세요")
                      : LocalizedStringKey("AI에게 피드백 복사"),
                      systemImage: feedbackCopied
                      ? "checkmark.circle" : "doc.on.doc")
            }
            .font(.footnote.bold())
            ShareLink(item: siteConfigFeedbackText(
                config: config, preview: preview)) {
                Label("AI에게 피드백 공유", systemImage: "square.and.arrow.up")
            }
            .font(.footnote)
            Text("실패 사유·계약·설정 전문·구조 요약을 담은 텍스트를 복사/공유합니다. 설정을 만든 AI 대화에 붙여넣으면 수정된 파일을 받을 수 있습니다.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if preview.boardCount > 0 {
            Text("게시판 \(preview.boardCount)개 · 그룹 \(preview.groups.count)개")
                .font(.subheadline.bold())
            ForEach(preview.groups) { group in
                DisclosureGroup(isExpanded: Binding(
                    get: { expandedGroups.contains(group.id) },
                    set: { expanded in
                        if expanded {
                            expandedGroups.insert(group.id)
                        } else {
                            expandedGroups.remove(group.id)
                        }
                    })) {
                    ForEach(group.forums) { forum in
                        ListChevronNavigationLink(destination: PostListView(forum: forum)) {
                            HStack {
                                Text(forum.name)
                                if let host = offHost(forum.url) {
                                    Text(host).font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(group.name).font(.footnote.bold())
                        Text("\(group.forums.count)개")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        if !preview.samplePosts.isEmpty {
            Text("샘플 글 \(preview.samplePosts.count)개"
                 + (preview.sampleBoard.map { " · \($0.name)" } ?? ""))
                .font(.subheadline.bold())
            ForEach(preview.samplePosts) { post in
                ListChevronNavigationLink(destination: CommunityWebView(
                    title: post.title, urlString: post.url, readerMode: true,
                    readerHideSelectors: config.readerHideSelectors)) {
                    VStack(alignment: .leading, spacing: 2) {
                        PostRowView(post: post)
                        if let host = offHost(post.url) {
                            Text(host).font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}

/// A subscription AI app the analysis request can be handed
/// to. Only the URL scheme is used (install detection +
/// open); no app here has a documented prompt-prefill route
/// we rely on, so the request is copied for pasting instead.
/// Schemes: chatgpt:// and claude:// are documented by their
/// vendors (Claude help center); googlegemini:// is the
/// Gemini app's scheme. LSApplicationQueriesSchemes in
/// Info.plist lets iOS answer canOpenURL for them.
struct SubscriptionAIApp: Identifiable {
    let name: String
    let subscriptionName: String
    let scheme: String
    let webURL: URL
    var id: String { scheme }
    var schemeURL: URL? { URL(string: "\(scheme)://") }
    var isInstalled: Bool {
        guard let url = schemeURL else { return false }
        #if os(iOS)
        return UIApplication.shared.canOpenURL(url)
        #else
        return NSWorkspace.shared.urlForApplication(toOpen: url) != nil
        #endif
    }
    static let all: [SubscriptionAIApp] = [
        SubscriptionAIApp(name: "ChatGPT", subscriptionName: "ChatGPT Plus",
                          scheme: "chatgpt",
                          webURL: URL(string: "https://chatgpt.com/")!),
        SubscriptionAIApp(name: "Claude", subscriptionName: "Claude Pro",
                          scheme: "claude",
                          webURL: URL(string: "https://claude.ai/")!),
        SubscriptionAIApp(name: "Gemini", subscriptionName: "Gemini Advanced",
                          scheme: "googlegemini",
                          webURL: URL(string: "https://gemini.google.com/")!),
    ]
}


/// Add-site sheet with its own field state. Keeping the text
/// fields in the sheet view (instead of parent @State captured
/// by the sheet closure) guarantees the disabled state of the
/// AI/add buttons tracks what is typed.
private struct AddSiteView: View {
    let existingURLs: [String]
    let onAdd: (String, String) -> Bool
    let onAnalyze: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AIFeatureSettings.enabledKey)
    private var aiEnabled = true
    @State private var name = ""
    @State private var url = ""
    @State private var addError: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var trimmedURL: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var isBlank: Bool {
        trimmedName.isEmpty || trimmedURL.isEmpty
    }
    private var validationMessage: String? {
        guard !trimmedURL.isEmpty else { return nil }
        guard let key = SiteURLValidation
            .canonicalKey(trimmedURL) else {
            return String(localized:
                "올바른 사이트 주소를 입력해 주세요.")
        }
        if existingURLs.contains(where: {
            SiteURLValidation.canonicalKey($0) == key
        }) {
            return String(localized:
                "이미 목록에 있는 사이트입니다.")
        }
        return nil
    }
    private var canSubmit: Bool {
        !isBlank && validationMessage == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("이름 (예: 내 카페)", text: $name)
                TextField("주소 (예: example.com)", text: $url)
                    .urlFieldStyle()
                Text("주소를 입력하면 https:// 가 자동으로 붙습니다.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let validationMessage {
                    Label(validationMessage,
                          systemImage:
                            "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else if let addError {
                    Label(addError,
                          systemImage:
                            "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if aiEnabled {
                Section("AI 사이트 설정") {
                    Button {
                        onAnalyze(trimmedName, trimmedURL)
                    } label: {
                        Label("AI로 분석 / 설정 가져오기", systemImage: "sparkles")
                    }
                    .disabled(!canSubmit)
                    Text("AI가 사이트 구조를 분석해 게시판 설정을 만들거나, 받은 .commuse.json 파일·링크·JSON을 가져올 수 있습니다. 설정을 적용할 때 사이트가 추가되며, 분석만 하고 닫으면 추가되지 않습니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                }
            }
            .navigationTitle("사이트 추가")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가") {
                        if onAdd(trimmedName, trimmedURL) {
                            dismiss()
                        } else {
                            addError = String(localized:
                                "사이트를 추가하지 못했습니다. 주소가 이미 있거나 올바르지 않은지 확인해 주세요.")
                        }
                    }.disabled(!canSubmit)
                }
            }
        }
        .mediumSheet()
    }
}

/// Edit sheet with field state initialized from the community.
/// Previously the fields lived in parent @State set just before
/// `sheet(item:)` presented; the sheet content could capture the
/// initial empty values and never refresh, leaving the AI and
/// save buttons permanently disabled.
private struct EditCommunityView: View {
    let community: Community
    let existingURLs: [String]
    let onSave: (Community) -> Void
    let onAnalyze: (Community) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AIFeatureSettings.enabledKey)
    private var aiEnabled = true
    @State private var name: String
    @State private var url: String
    @State private var description: String
    @State private var icon: String

    init(community: Community,
         existingURLs: [String],
         onSave: @escaping (Community) -> Void,
         onAnalyze: @escaping (Community) -> Void) {
        self.community = community
        self.existingURLs = existingURLs
        self.onSave = onSave
        self.onAnalyze = onAnalyze
        _name = State(initialValue: community.name)
        _url = State(initialValue: community.url)
        _description = State(initialValue: community.description)
        _icon = State(initialValue: community.icon)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var trimmedURL: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var isBlank: Bool {
        trimmedName.isEmpty || trimmedURL.isEmpty
    }
    private var validationMessage: String? {
        guard !trimmedURL.isEmpty else { return nil }
        guard let key = SiteURLValidation
            .canonicalKey(trimmedURL) else {
            return String(localized:
                "올바른 사이트 주소를 입력해 주세요.")
        }
        let originalKey = SiteURLValidation
            .canonicalKey(community.url)
        if key != originalKey,
           existingURLs.contains(where: {
               SiteURLValidation.canonicalKey($0) == key
           }) {
            return String(localized:
                "이미 목록에 있는 사이트입니다.")
        }
        return nil
    }
    private var canSubmit: Bool {
        !isBlank && validationMessage == nil
    }

    private func iconLabel(_ choice: String) -> String {
        switch choice {
        case "person.3.fill": return String(localized: "커뮤니티")
        case "desktopcomputer": return String(localized: "컴퓨터")
        case "sportscourt": return String(localized: "스포츠")
        case "gamecontroller": return String(localized: "게임")
        case "photo": return String(localized: "사진")
        case "tag": return String(localized: "태그")
        case "star": return String(localized: "별")
        case "newspaper": return String(localized: "뉴스")
        case "bubble.left.and.bubble.right":
            return String(localized: "대화")
        case "face.smiling": return String(localized: "얼굴")
        case "globe": return String(localized: "지구본")
        case "bookmark": return String(localized: "북마크")
        default: return choice
        }
    }

    private var edited: Community {
        var updated = Community(
            name: trimmedName,
            url: SiteURLValidation.normalizedURL(trimmedURL)?
                .absoluteString ?? trimmedURL,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon,
            isCustom: community.isCustom,
            isFavorite: community.isFavorite
        )
        updated.siteConfig = community.siteConfig
        return updated
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("이름", text: $name)
                TextField("주소", text: $url)
                    .urlFieldStyle()
                TextField("설명", text: $description)
                if let validationMessage {
                    Label(validationMessage,
                          systemImage:
                            "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Section("아이콘") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                        ForEach(ContentView.iconChoices, id: \.self) { choice in
                            Button(action: { icon = choice }) {
                                Image(systemName: choice)
                                    .font(.title3)
                                    .foregroundStyle(icon == choice ? .white : .blue)
                                    .frame(width: 44, height: 44)
                                    .background(icon == choice ? Color.blue : Color.blue.opacity(0.12))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                "\(iconLabel(choice)) 아이콘")
                            .accessibilityAddTraits(
                                icon == choice
                                ? .isSelected
                                : AccessibilityTraits())
                        }
                    }
                }
                if aiEnabled {
                Section("AI 사이트 설정") {
                    if community.siteConfig != nil {
                        Label("AI 설정 적용 중", systemImage: "checkmark.seal")
                            .foregroundStyle(.green)
                    }
                    if let generatedBy = community.siteConfig?.generatedBy,
                       !generatedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label("생성 AI: \(generatedBy)", systemImage: "sparkles")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        onAnalyze(edited)
                    } label: {
                        Label("AI로 분석 / 설정 가져오기", systemImage: "sparkles")
                    }
                    .disabled(!canSubmit)
                    if let config = community.siteConfig,
                       let link = SiteConfigDeepLink.makeURL(for: config) {
                        ShareLink(item: link.absoluteString) {
                            Label("설정 링크 공유", systemImage: "link")
                        }
                    }
                    if let config = community.siteConfig {
                        ShareLink(item: SiteConfigFile(config: config),
                                  preview: SharePreview(SiteConfigFile(config: config).fileName)) {
                            Label("설정 파일 내보내기 (.commuse.json)", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                }
            }
            .navigationTitle("커뮤니티 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { onSave(edited) }
                        .disabled(!canSubmit)
                }
            }
        }
        .mediumLargeSheet()
    }
}

/// "AI로 분석" sheet: summarize the site structure, ask an AI
/// (Apple Intelligence on-device or on Private Cloud Compute,
/// Muse via share sheet, or the user's own Anthropic/OpenAI
/// key), preview the generated config, and apply only after
/// the preview looks right. JSON paste and .json file import
/// are fallbacks; a v1 Muse reply comes back as a file or a
/// commuse://import deep link, a v2 script config as a file
/// (or pasted JSON) only — never a link. On-device Apple
/// Intelligence generates v1 only; the cloud model (32K
/// context) generates v1 and v2.
/// Generation progress shared with the service callback
/// (called off the main actor while streaming).
@MainActor
final class GenerationProgressModel: ObservableObject {
    @Published var progress: SiteConfigGenerationProgress? = nil
    @Published var startedAt: Date? = nil
}

struct SiteAnalysisView: View {
    let community: Community
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var summary: String? = nil
    @State private var boardSummary: String? = nil
    @State private var loadError: String? = nil
    @State private var provider: SiteConfigAIProvider = .Muse
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var isGenerating = false
    @StateObject private var generationProgress = GenerationProgressModel()
    @State private var generationTask: Task<Void, Never>? = nil
    /// Feedback-regeneration attempts for the current config.
    @State private var retryCount = 0
    @State private var configJSON: String = ""
    @State private var preview: SiteConfigPreview? = nil
    @State private var previewConfig: SiteConfig? = nil
    /// The exact JSON text the current preview was built
    /// from. Apply requires an exact match; edited or
    /// newly imported JSON must be previewed again.
    @State private var previewedJSON: String? = nil
    @State private var isPreviewing = false
    @State private var showFileImporter = false
    @State private var message: String? = nil
    @State private var applyError: String? = nil
    /// PCC readiness, checked when the cloud provider is
    /// picked and refreshed after a generation (quota moves).
    /// Nil until first checked; the generate button stays
    /// disabled for the cloud provider until it reports ready.
    @State private var pccStatus: PrivateCloudComputeStatus? = nil
    /// ChatGPT (웹) prototype sheet; fill text is the prompt,
    /// or preview-failure feedback for the same conversation.
    @State private var aiWebFill: AIWebFill? = nil
    /// JSON/structure blocks start collapsed; tap to expand.
    @State private var summaryExpanded = false
    @State private var jsonExpanded = false
    @AppStorage(AIProviderVisibility.storageKey)
    private var hiddenProvidersRaw = ""
    @State private var showAIProviderSettings = false
    @State private var showDeleteConfigConfirm = false
    @State private var showHostMismatchConfirm = false

    /// The preview is only valid for the exact JSON text
    /// it was built from. Any edit or file import after
    /// previewing makes it stale and disables Apply.
    private var previewIsCurrent: Bool {
        preview != nil && previewConfig != nil
            && previewedJSON == configJSON
    }
    private var previewIsStale: Bool {
        preview != nil && previewedJSON != configJSON
    }
    private var communityHost: String? {
        SiteURLValidation.normalizedURL(community.url)
            .flatMap { ThemeStore.hostKey(for: $0.absoluteString) }
    }
    private var previewConfigHost: String? {
        previewConfig.flatMap {
            SiteURLValidation.normalizedURL($0.baseURL)
        }.flatMap { ThemeStore.hostKey(for: $0.absoluteString) }
    }
    private var hostMismatch: Bool {
        guard let communityHost, let previewConfigHost
        else { return false }
        return communityHost != previewConfigHost
    }

    private var prompt: String {
        ForumService.shared.siteConfigPrompt(
            community: community, summary: summary ?? "",
            boardSummary: boardSummary, forChatReply: provider.isShareBased,
            compact: provider == .appleIntelligence)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("사이트 구조") {
                    if let loadError {
                        Text(LocalizedStringKey(loadError)).foregroundStyle(.red).font(.footnote)
                        Button {
                            Task { await loadSummary() }
                        } label: {
                            Label("다시 시도",
                                  systemImage: "arrow.clockwise")
                        }
                    } else if summary == nil {
                        HStack { ProgressView(); Text("구조를 분석하는 중…") }
                    } else {
                        DisclosureGroup("구조 요약 보기", isExpanded: $summaryExpanded) {
                            Text(summary ?? "").font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                        .font(.footnote)
                    }
                }
                Section("AI 선택") {
                    HStack {
                        Picker("AI", selection: $provider) {
                            ForEach(AIProviderVisibility
                                        .visibleProviders(hiddenProvidersRaw)) { provider in
                                Text(LocalizedStringKey(provider.rawValue)).tag(provider)
                            }
                        }
                        .themedPickerStyle()
                        Button {
                            showAIProviderSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("AI 제공자 표시 설정")
                    }
                    if provider == .appleIntelligence {
                        if !ForumService.shared.appleIntelligenceAvailable() {
                            Text("이 기기/버전에서 Apple Intelligence를 사용할 수 없습니다 (iOS/macOS 26+ 필요).")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text("Apple Intelligence는 v1 정규식 설정만 생성합니다. SPA/스크립트(v2) 설정은 Muse, 구독 앱, API 키를 이용해 주세요.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if provider == .appleIntelligenceCloud {
                        Text("Private Cloud Compute의 서버 모델(32K 컨텍스트)로 v1/v2 설정을 모두 생성합니다. 네트워크 연결이 필요하고 일일 사용 한도가 있습니다.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if let pccStatus, let statusMessage = pccStatus.message {
                            Text(LocalizedStringKey(statusMessage))
                                .font(.footnote)
                                .foregroundStyle(pccStatus.isReady ? Color.secondary : Color.orange)
                        }
                        if let diagnostic = pccStatus?.diagnostic {
                            Text(diagnostic)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    if provider.needsAPIKey {
                        SecureField("API 키 (Keychain에 저장)", text: $apiKey)
                        TextField("모델", text: $model)
                    }
                    if provider == .Muse {
                        ShareLink(item: prompt) {
                            Label("Muse에게 분석 요청 보내기", systemImage: "sparkles")
                        }
                        .disabled(summary == nil)
                        Text("Muse가 .commuse.json 파일로 답하면 그 파일을 Commuse로 공유/열어 주세요. commuse://import 링크로 답하면 링크를 탭하면 미리보기가 열립니다. 스크립트(v2) 설정은 파일로만 받을 수 있습니다(링크 불가).")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if provider == .subscriptionApps {
                        subscriptionAppsSection
                            .disabled(summary == nil)
                    } else if provider == .chatGPTWeb || provider == .geminiWeb {
                        let service: AIWebChatService =
                            provider == .geminiWeb ? .gemini : .chatGPT
                        Button {
                            aiWebFill = AIWebFill(service: service, text: prompt)
                        } label: {
                            Label("\(service.title) 열기 (프롬프트 자동 채움)",
                                  systemImage: "safari")
                        }
                        .disabled(summary == nil)
                        Text(LocalizedStringKey(provider == .geminiWeb
                             ? "앱 안 웹뷰로 Gemini를 열고 분석 요청을 입력란에 채웁니다. 전송은 직접 눌러 주세요. 답에 설정 JSON이나 파일 링크가 나타나면 자동으로 감지해 미리보기를 제안합니다. 로그인 세션은 유지됩니다. Google 로그인이 차단되면 프롬프트를 복사해 Safari나 Gemini 앱에 붙여넣어 주세요."
                             : "앱 안 웹뷰로 ChatGPT를 열고 분석 요청을 입력란에 채웁니다. 전송은 직접 눌러 주세요. 답에 설정 JSON이 나타나면 자동으로 감지해 미리보기를 제안합니다. 로그인 세션은 유지됩니다. Google 로그인이 차단되면 이메일 로그인이나 프롬프트 복사를 이용해 주세요."))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        if isGenerating {
                            HStack(spacing: 10) {
                                ProgressView()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(LocalizedStringKey(generationProgress.progress?.phase ?? String(localized: "생성 중…")))
                                    HStack(spacing: 6) {
                                        if let detail = generationProgress.progress?.detail {
                                            Text(LocalizedStringKey(detail))
                                        }
                                        if let startedAt = generationProgress.startedAt {
                                            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                                                Text("\(Int(context.date.timeIntervalSince(startedAt)))초 경과")
                                                    .monospacedDigit()
                                            }
                                        }
                                    }
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("취소", role: .destructive) {
                                    generationTask?.cancel()
                                }
                            }
                        } else {
                            Button {
                                retryCount = 0
                                generationTask = Task { await generate() }
                            } label: {
                                Label("설정 생성", systemImage: "wand.and.stars")
                            }
                            .disabled(summary == nil
                                      || (provider.needsAPIKey && apiKey.isEmpty)
                                      || (provider == .appleIntelligenceCloud
                                          && pccStatus?.isReady != true))
                        }
                    }
                }
                Section("설정 JSON") {
                    DisclosureGroup(configJSON.isEmpty ? "JSON 붙여넣기/편집" : "JSON 보기/편집 (\(configJSON.count)자)",
                                    isExpanded: $jsonExpanded) {
                        TextEditor(text: $configJSON)
                            .font(.caption.monospaced())
                            .jsonFieldStyle()
                            .frame(minHeight: 140)
                    }
                    .font(.footnote)
                    Button("파일에서 가져오기 (.json)") { showFileImporter = true }
                    if let config = try? SiteConfigDeepLink.parse(configJSON) {
                        ShareLink(item: SiteConfigFile(config: config),
                                  preview: SharePreview(SiteConfigFile(config: config).fileName)) {
                            Label("설정 파일 내보내기 (.commuse.json)", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        Task { await runPreview() }
                    } label: {
                        if isPreviewing {
                            HStack { ProgressView(); Text(String(localized: "미리보기 중…")) }
                        } else {
                            Text("미리보기 (게시판/샘플 글 확인)")
                        }
                    }
                    .disabled(configJSON.isEmpty || isPreviewing)
                    if previewIsStale {
                        Label("JSON이 미리보기 이후 바뀌었습니다. 적용하려면 다시 미리보기하세요.",
                              systemImage:
                                "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                if let preview {
                    Section("미리보기 결과") {
                        if let previewConfig {
                            SiteConfigPreviewView(preview: preview, config: previewConfig)
                            if preview.needsFeedback {
                                if !provider.isShareBased {
                                    Button {
                                        retryCount += 1
                                        let feedback = siteConfigFeedbackText(
                                            config: previewConfig, preview: preview)
                                        generationTask = Task {
                                            await generate(promptOverride: feedback
                                                + "\n\n위 피드백을 반영한 수정된 설정 JSON만 출력하세요. 파일/링크 안내 문구는 넣지 마세요.")
                                        }
                                    } label: {
                                        Label("피드백 보내고 \(provider.rawValue)로 다시 생성 (재시도 \(retryCount)회)",
                                              systemImage: "arrow.clockwise")
                                    }
                                    .font(.footnote.bold())
                                    .disabled(isGenerating
                                              || previewIsStale)
                                }
                                // Only the selected web provider's
                                // feedback button (not both).
                                if provider == .chatGPTWeb
                                    || provider == .geminiWeb {
                                    let service: AIWebChatService =
                                        provider == .geminiWeb
                                        ? .gemini : .chatGPT
                                    Button {
                                        aiWebFill = AIWebFill(
                                            service: service,
                                            text: siteConfigFeedbackText(
                                                config: previewConfig,
                                                preview: preview))
                                    } label: {
                                        Label("\(service.title) 대화에 피드백 채우기",
                                              systemImage: "safari")
                                    }
                                    .font(.footnote.bold())
                                    .disabled(previewIsStale)
                                }
                            }
                            if preview.error != nil
                                || preview.boardCount == 0 {
                                Button {
                                    Task { await runPreview() }
                                } label: {
                                    Label("미리보기 다시 시도",
                                          systemImage:
                                            "arrow.clockwise")
                                }
                                .disabled(configJSON.isEmpty
                                          || isPreviewing)
                            }
                            if previewIsStale {
                                Label("이 미리보기는 이전 JSON 기준입니다.",
                                      systemImage:
                                        "exclamationmark.triangle")
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                            if previewIsCurrent && hostMismatch {
                                Label("설정 호스트 \(previewConfigHost ?? "")가 이 커뮤니티 호스트 \(communityHost ?? "")와 다릅니다.",
                                      systemImage:
                                        "exclamationmark.triangle")
                                    .font(.footnote.bold())
                                    .foregroundStyle(.orange)
                            }
                            Button("이 설정 적용") { apply() }
                                .disabled(preview.boardCount == 0
                                          || !previewIsCurrent
                                          || isPreviewing)
                        } else if let error = preview.error {
                            // Parse failure: no config to preview.
                            // Show the error instead of an empty
                            // section (previously hidden entirely),
                            // plus feedback copy for the AI.
                            Text(error).foregroundStyle(.red).font(.footnote)
                            Button {
                                copyToPasteboard("""
                                Commuse 사이트 설정 미리보기 피드백입니다. 아래 설정 JSON을 앱에서 읽지 못했습니다. 원인을 고쳐 수정된 설정 파일을 다시 주세요.

                                [오류]
                                \(error)

                                [계약]
                                전체 계약(개정판 3): https://muse.ai/s/commuse-site-config-contract-xri6xq8xdxv3qxgxl/0TpcGoN7q26i3eypI6zcrvm7BYbzT7y3GJ-XxbpIPh8 — 앱 지원 상한은 개정판 3입니다.

                                [실패한 설정 전문]
                                \(configJSON)

                                [요청]
                                수정된 설정을 \(community.name).commuse.json 파일 첨부로 다시 주세요. 스크립트(v2) 설정은 commuse://import 링크로 받을 수 없습니다.
                                """)
                                message = String(localized: "피드백을 복사했습니다. AI 대화에 붙여넣으세요.")
                            } label: {
                                Label("AI에게 피드백 복사", systemImage: "doc.on.doc")
                            }
                            .font(.footnote.bold())
                            Button {
                                Task { await runPreview() }
                            } label: {
                                Label("미리보기 다시 시도",
                                      systemImage:
                                        "arrow.clockwise")
                            }
                            .disabled(configJSON.isEmpty
                                      || isPreviewing)
                        }
                    }
                }
                if let message {
                    Section { Text(LocalizedStringKey(message)).font(.footnote) }
                }
                if community.siteConfig != nil {
                    Section {
                        Button("현재 AI 설정 삭제", role: .destructive) {
                            showDeleteConfigConfirm = true
                        }
                    }
                }
            }
            .navigationTitle("\(community.name) AI 분석")
            .copyToast()
            .mediumLargeSheet()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .alert("설정을 적용하지 못했습니다", isPresented: Binding(
                get: { applyError != nil },
                set: { if !$0 { applyError = nil } }
            )) {
                Button("확인", role: .cancel) { applyError = nil }
            } message: {
                Text(LocalizedStringKey(applyError ?? ""))
            }
            .confirmationDialog(
                "현재 AI 설정을 삭제할까요?",
                isPresented: $showDeleteConfigConfirm,
                titleVisibility: .visible) {
                Button("현재 AI 설정 삭제", role: .destructive) {
                    store.setSiteConfig(nil, for: community)
                    message = String(localized: "AI 설정을 삭제했습니다. 기본 파서로 돌아갑니다.")
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("\(community.name)의 AI 사이트 설정이 삭제되고 기본 파서로 돌아갑니다.")
            }
            .confirmationDialog(
                "호스트가 다른 설정을 적용할까요?",
                isPresented: $showHostMismatchConfirm,
                titleVisibility: .visible) {
                Button("그래도 적용", role: .destructive) {
                    performApply()
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("설정 호스트 \(previewConfigHost ?? "")가 이 커뮤니티 호스트 \(communityHost ?? "")와 다릅니다. 다른 사이트의 설정이면 게시판과 글을 잘못 읽을 수 있습니다.")
            }
            .fileImporter(isPresented: $showFileImporter,
                          allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        configJSON = text
                        message = String(localized:
                            "파일을 가져왔습니다. 적용하려면 미리보기를 실행하세요.")
                        jsonExpanded = true
                    } else {
                        message = String(localized: "파일을 읽을 수 없습니다.")
                    }
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .sheet(isPresented: $showAIProviderSettings) {
                NavigationStack {
                    AIProviderToggleListView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("완료") {
                                    showAIProviderSettings = false
                                }
                            }
                        }
                }
                .mediumSheet()
            }
            .sheet(item: $aiWebFill) { fill in
                AIChatWebView(service: fill.service,
                              fillText: fill.text) { json in
                    configJSON = json
                    aiWebFill = nil
                    message = String(localized: "\(fill.service.title) 답에서 설정 JSON을 감지했습니다.")
                    Task { await runPreview() }
                }
            }
            .task {
                let visible = AIProviderVisibility
                    .visibleProviders(hiddenProvidersRaw)
                if !visible.contains(provider), let first = visible.first {
                    provider = first
                }
                await loadSummary()
            }
            .onChange(of: hiddenProvidersRaw) { _, raw in
                // Selected provider was just hidden: fall back
                // to the first visible one.
                let visible = AIProviderVisibility.visibleProviders(raw)
                if !visible.contains(provider), let first = visible.first {
                    provider = first
                }
            }
            .onChange(of: provider) { _, newProvider in
                retryCount = 0
                apiKey = AIKeychain.key(for: newProvider) ?? ""
                model = newProvider.defaultModel
                if newProvider == .appleIntelligenceCloud {
                    pccStatus = ForumService.shared.privateCloudComputeStatus()
                }
            }
        }
    }

    /// Subscription path: subscriptions (ChatGPT Plus, Claude
    /// Pro, Gemini Advanced…) give third-party apps no API, so
    /// the request goes to the user's own app via the share
    /// sheet, or copy-and-open for a detected app. The answer
    /// returns as a file to share/open into Commuse, or (v1
    /// only) a commuse://import link to tap — or copy and come
    /// back, and the clipboard banner offers the import. Script
    /// (v2) configs arrive as a file, never a link.
    /// Not automatic: one tap in the other app is required.
    @ViewBuilder
    private var subscriptionAppsSection: some View {
        ShareLink(item: prompt) {
            Label("구독 앱으로 분석 요청 보내기", systemImage: "sparkles")
        }
        Text("공유 시트에서 구독 중인 앱(ChatGPT, Claude, Gemini 등)을 고르세요. 답이 .commuse.json 파일이면 그 파일을 Commuse로 공유/열어 주세요. commuse://import 링크로 답하면 링크를 탭하면 미리보기가 열리고, 링크를 복사해 돌아오면 클립보드 배너가 가져오기를 제안합니다. 스크립트(v2) 설정은 파일로 받아 Commuse로 공유/열어 주세요(링크 불가).")
            .font(.footnote).foregroundStyle(.secondary)
        ForEach(SubscriptionAIApp.all) { app in
            if app.isInstalled {
                Button {
                    copyPrompt()
                    if let url = app.schemeURL { openURL(url) }
                    message = String(localized: "분석 요청을 복사했습니다. \(app.name)에 붙여넣어 보내세요.")
                } label: {
                    Label("요청 복사하고 \(app.name) 열기", systemImage: "arrow.up.forward.app")
                }
            }
        }
        Button {
            copyPrompt()
            message = String(localized: "분석 요청을 복사했습니다. 구독 앱/웹에 붙여넣어 보내세요.")
        } label: {
            Label("분석 요청 복사", systemImage: "doc.on.doc")
        }
        ForEach(SubscriptionAIApp.all) { app in
            Link(destination: app.webURL) {
                Label("\(app.name) 웹 열기 (\(app.subscriptionName))", systemImage: "safari")
            }
        }
        Text("구독은 제3자 앱 API를 제공하지 않아 자동 분석은 안 됩니다. 웹 링크는 브라우저로 열리며, 로그인된 구독 계정으로 직접 붙여넣어 보내야 합니다.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private func copyPrompt() {
        copyToPasteboard(prompt)
    }

    private func loadSummary() async {
        loadError = nil
        summary = nil
        boardSummary = nil
        // Do not overwrite JSON the user has already
        // typed/imported when retrying a failed load.
        if configJSON.isEmpty,
           let existing = community.siteConfig {
            configJSON = existing.jsonString
        }
        do {
            let menuURL = ForumService.shared.forumListFetchURL(for: community)
            let html = try await ForumService.shared.fetchHTML(urlString: menuURL)
            summary = ForumService.shared.structureSummary(urlString: menuURL, html: html)
            // Sample board: first board the current extraction finds.
            // A board fetch failure (뽐뿌 403s board pages) must not
            // hide the menu summary already loaded.
            let groups = ForumService.shared.extractForumGroups(community: community, html: html).groups
            if let firstBoard = groups.flatMap({ $0.forums }).first,
               let boardHTML = try? await ForumService.shared.fetchHTML(urlString: firstBoard.url) {
                boardSummary = ForumService.shared.structureSummary(
                    urlString: firstBoard.url, html: boardHTML)
            }
        } catch {
            loadError = String(localized: "홈페이지를 불러오지 못했습니다: \(error.localizedDescription)")
        }
    }

    private func generate(promptOverride: String? = nil) async {
        isGenerating = true
        message = nil
        generationProgress.progress = SiteConfigGenerationProgress(phase: String(localized: "요청 전송 중…"))
        generationProgress.startedAt = Date()
        defer {
            isGenerating = false
            generationTask = nil
            generationProgress.progress = nil
            generationProgress.startedAt = nil
        }
        if provider.needsAPIKey {
            AIKeychain.setKey(apiKey, for: provider)
        }
        let progressModel = generationProgress
        do {
            let config = try await ForumService.shared.generateSiteConfig(
                provider: provider, apiKey: apiKey,
                model: model.isEmpty ? provider.defaultModel : model,
                prompt: promptOverride ?? prompt,
                onProgress: { progress in
                    Task { @MainActor in progressModel.progress = progress }
                })
            configJSON = config.jsonString
            generationProgress.progress = SiteConfigGenerationProgress(phase: String(localized: "미리보기 중…"))
            await runPreview()
        } catch is CancellationError {
            message = String(localized: "생성을 취소했습니다.")
        } catch let error as URLError where error.code == .cancelled {
            message = String(localized: "생성을 취소했습니다.")
        } catch {
            message = String(localized: "생성 실패: \(error.localizedDescription)")
        }
        if provider == .appleIntelligenceCloud {
            // Quota/availability may have moved either way.
            pccStatus = ForumService.shared.privateCloudComputeStatus()
        }
    }

    private func runPreview() async {
        isPreviewing = true
        defer { isPreviewing = false }
        do {
            let config = try SiteConfigDeepLink.parse(configJSON)
            previewConfig = config
            previewedJSON = configJSON
            preview = await previewSiteConfig(config, community: community)
        } catch {
            // Clear any stale previewed config so the error shows
            // and apply cannot act on the previous preview.
            previewConfig = nil
            previewedJSON = configJSON
            preview = SiteConfigPreview(error: "JSON 오류: \(error.localizedDescription)")
        }
    }

    private func apply() {
        guard previewIsCurrent else {
            applyError = String(localized:
                "JSON이 미리보기 이후 바뀌었습니다. 다시 미리보기한 뒤 적용하세요.")
            return
        }
        if hostMismatch {
            showHostMismatchConfirm = true
            return
        }
        performApply()
    }

    private func performApply() {
        // Apply exactly the config that was previewed.
        // Edited/imported JSON never reaches here
        // without a fresh preview of that exact text.
        guard let config = previewConfig,
              previewedJSON == configJSON else {
            applyError = String(localized:
                "JSON이 미리보기 이후 바뀌었습니다. 다시 미리보기한 뒤 적용하세요.")
            return
        }
        let problems = config.validationProblems
        guard problems.isEmpty else {
            applyError = problems.joined(separator: "\n")
            return
        }
        // Draft from the add sheet: the community only enters
        // the store now, on apply — closing the analysis
        // without applying adds nothing.
        if !store.communities.contains(where: { $0.url == community.url }) {
            guard store.addCustom(name: community.name, urlString: community.url),
                  let saved = store.communities.first(where: { $0.url == community.url }) else {
                applyError = String(localized: "사이트를 추가하지 못했습니다. 이름/주소를 확인해 주세요.")
                return
            }
            store.setSiteConfig(config, for: saved)
        } else {
            store.setSiteConfig(config, for: community)
        }
        // Dismiss on success, like the import sheet: a message
        // section below the preview (possibly under the
        // keyboard) read as "the button does nothing".
        dismiss()
    }
}

/// Deep-link / file / clipboard import: preview first, apply on
/// confirmation. Matches an existing community by host, or adds
/// a new one from the config.
struct SiteConfigImportView: View {
    let config: SiteConfig
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @State private var preview: SiteConfigPreview? = nil
    @State private var message: String? = nil
    @State private var isPreviewing = false

    private var existingCommunity: Community? {
        let host = URL(string: config.baseURL)?.host
        return store.communities.first(where: {
            URL(string: $0.url)?.host == host
        })
    }

    private var targetCommunity: Community {
        let host = URL(string: config.baseURL)?.host
        if let existing = store.communities.first(where: { URL(string: $0.url)?.host == host }) {
            return existing
        }
        return Community(name: config.name.isEmpty ? (host ?? "새 사이트") : config.name,
                         url: config.baseURL, description: host ?? config.baseURL,
                         icon: "globe", isCustom: true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("가져온 설정") {
                    Text(config.name.isEmpty ? config.baseURL : config.name).bold()
                    Text(config.baseURL).font(.footnote).foregroundStyle(.secondary)
                    if config.hasScript {
                        Label("스크립트 포함 (v2)", systemImage: "scroll")
                            .font(.footnote.bold()).foregroundStyle(.orange)
                    }
                    if !config.boardLinkPattern.isEmpty {
                        Text("게시판 패턴: \(config.boardLinkPattern)").font(.caption.monospaced())
                    }
                    if !config.postLinkPattern.isEmpty {
                        Text("글 패턴: \(config.postLinkPattern)").font(.caption.monospaced())
                    }
                    if let existingCommunity {
                        if existingCommunity.siteConfig != nil {
                            Label("기존 커뮤니티 \(existingCommunity.name)의 AI 설정을 교체합니다.",
                                  systemImage:
                                    "exclamationmark.triangle")
                                .font(.footnote.bold())
                                .foregroundStyle(.orange)
                        } else {
                            Text("기존 커뮤니티 \(existingCommunity.name)에 적용됩니다.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("새 커뮤니티로 추가됩니다.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("미리보기") {
                    if isPreviewing {
                        HStack { ProgressView(); Text("확인 중…") }
                    } else if let preview {
                        SiteConfigPreviewView(preview: preview, config: config)
                        if preview.error != nil
                            || preview.boardCount == 0 {
                            Button {
                                Task { await runPreview() }
                            } label: {
                                Label("미리보기 다시 시도",
                                      systemImage:
                                        "arrow.clockwise")
                            }
                        }
                    } else {
                        HStack { ProgressView(); Text("확인 중…") }
                    }
                }
                if let message {
                    Section { Text(LocalizedStringKey(message)).font(.footnote) }
                }
            }
            .navigationTitle("사이트 설정 가져오기")
            .copyToast()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("적용") { apply() }
                        .disabled((preview?.boardCount ?? 0) == 0
                                  || isPreviewing)
                }
            }
            .task {
                await runPreview()
            }
        }
    }

    private func runPreview() async {
        isPreviewing = true
        defer { isPreviewing = false }
        preview = await previewSiteConfig(
            config, community: targetCommunity)
    }

    private func apply() {
        let target = targetCommunity
        if !store.communities.contains(where: { $0.url == target.url }) {
            _ = store.addCustom(name: target.name, urlString: target.url)
        }
        guard let saved = store.communities.first(where: { $0.url == target.url })
                ?? store.communities.first(where: {
                    URL(string: $0.url)?.host == URL(string: config.baseURL)?.host
                }) else {
            message = String(localized: "커뮤니티를 추가하지 못했습니다.")
            return
        }
        store.setSiteConfig(config, for: saved)
        dismiss()
    }
}


/// A SiteConfig as a shareable `사이트명.commuse.json` file, so a
/// config can move to another person/device as a file. Opening it
/// with Commuse lands in the same import preview as the deep link.
struct SiteConfigFile: Transferable {
    let config: SiteConfig

    var fileName: String {
        let base = config.name.isEmpty
            ? (URL(string: config.baseURL)?.host ?? "site")
            : config.name
        let cleaned = base.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? "site" : cleaned).commuse.json"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(file.fileName)
            try Data(file.config.jsonString.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
