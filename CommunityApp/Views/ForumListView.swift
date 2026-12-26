import SwiftUI

struct ForumListView: View {
    let community: Community
    @EnvironmentObject private var forumStore: ForumStore
    #if os(iOS)
    @Environment(\.editMode) private var editMode
    #else
    // `editMode` is iOS-only; on macOS the Edit button toggles this directly.
    @State private var macEditing = false
    #endif
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    // Set by load()/refresh() from the cache entry or the fresh fetch —
    // never inferred from the shown URLs, since curated boards are real
    // URLs extraction finds too.
    @State private var usedFallback = false
    @State private var showLoginSheet = false
    @State private var showCustomization = false
    @State private var showCompare = false
    @State private var showLogoutAlert = false
    @State private var showLogoutConfirmation = false
    @State private var logoutMessage = ""
    @State private var signedIn = false
    /// Initial load runs once while this screen is on the stack:
    /// returning from a post list must not refetch the board list
    /// under the user. Pull-to-refresh is the manual reload.
    @State private var hasAttemptedInitialLoad = false
    /// Inline note when a refresh failed but the cached list is
    /// still shown, so a stale list never looks freshly loaded.
    @State private var refreshNotice: String?
    @AppStorage(ForumListDisplaySettings.showIconKey)
    private var showIcon = true
    @AppStorage(ForumListDisplaySettings.iconStyleKey)
    private var iconStyle = ForumListDisplaySettings.defaultIconStyle
    @AppStorage(ForumListDisplaySettings.showStarKey)
    private var showStar = true
    @AppStorage(ForumListDisplaySettings.showChevronKey)
    private var showChevron = true
    // Observed so a theme switch re-renders the rows; the
    // effective theme itself is read from defaults because
    // this view's environment theme is the global one (the
    // site override wraps its content, below).
    @AppStorage(ThemeStore.selectedKey) private var themeID = "system"
    @AppStorage(ThemeStore.customKey) private var themeCustomJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var themeOverridesJSON = "{}"
    @AppStorage(GlobalTextStyleSettings.key)
    private var globalTextStylesJSON = "{}"
    @AppStorage(GlobalListStyleSettings.key)
    private var globalListStyleJSON = "{}"
    @AppStorage(GlobalTextOrderSettings.key)
    private var globalTextOrderJSON = "[]"
    private var theme: AppTheme {
        // Referenced so global customization edits in the
        // half sheet re-render the rows behind it live;
        // the value itself is read from defaults.
        _ = globalTextStylesJSON
        _ = globalListStyleJSON
        _ = globalTextOrderJSON
        return ThemeStore.effectiveFromDefaults(urlString: community.url)
    }
    private var effectiveShowIcon: Bool { theme.showForumIcon ?? showIcon }
    private var effectiveShowStar: Bool { theme.showFavoriteStar ?? showStar }
    private var effectiveShowChevron: Bool {
        theme.showListChevron ?? showChevron
    }
    @State private var editingForum: Forum?

    private var isEditing: Bool {
        #if os(iOS)
        editMode?.wrappedValue == .active
        #else
        macEditing
        #endif
    }

    /// Displayed groups (cached extraction + hidden/rename/order
    /// overrides), filtered by the search text. Groups are kept even
    /// when empty (header hidden then), so a section never
    /// appears/disappears in the same update that changes row counts.
    /// Edit mode uses `unfilteredGroups` instead, so a reorder always
    /// operates on the group's complete list.
    private var groups: [ForumGroup] {
        let all = forumStore.displayGroups(for: community)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all }
        return all.map { group in
            // A group-name match keeps the whole group, so searching
            // a category shows its boards instead of nothing.
            if group.name.localizedCaseInsensitiveContains(query) { return group }
            return ForumGroup(name: group.name, forums: group.forums.filter { $0.name.localizedCaseInsensitiveContains(query) })
        }
    }
    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var unfilteredGroups: [ForumGroup] {
        forumStore.displayGroups(for: community)
    }
    private var allDisplayedForums: [Forum] {
        groups.flatMap { $0.forums }
    }
    // Favorites section, like the community list: favorites filtered by
    // the search text, so the section can stay in the List (possibly
    // empty) instead of appearing/disappearing while the other section's
    // row count also changes — that combination crashed the iOS list
    // with "invalid number of items in section 0".
    private var visibleFavorites: [Forum] {
        allDisplayedForums.filter { forumStore.isFavorite($0) }
    }
    /// Hidden forums matching the search text, for the restore
    /// section at the bottom of the list.
    private var visibleHiddenForums: [Forum] {
        let hidden = forumStore.hiddenForums(for: community)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return hidden }
        return hidden.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        Group {
            if isLoading {
                ForumSkeletonList()
            } else if let errorMessage {
                List {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(errorMessage)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                            Button("다시 시도") { Task { await load(force: true) } }
                                .themedProminentButtonStyle()
                            NavigationLink(destination: CommunityWebView(community: community)) {
                                Label("사이트 전체 보기 (웹)", systemImage: "globe")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    hiddenForumsSection
                }
                .refreshable { await refresh() }
            } else if unfilteredGroups.flatMap({ $0.forums }).isEmpty {
                List {
                    Section {
                        VStack(spacing: 12) {
                            Text(visibleHiddenForums.isEmpty
                                 ? LocalizedStringKey("게시판을 찾지 못했습니다.")
                                 : LocalizedStringKey("모든 게시판이 숨겨져 있습니다."))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                            Button("다시 시도") { Task { await load(force: true) } }
                                .themedProminentButtonStyle()
                            NavigationLink(destination: CommunityWebView(community: community)) {
                                Label("사이트 전체 보기 (웹)", systemImage: "globe")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    hiddenForumsSection
                }
                .refreshable { await refresh() }
            } else {
                Group {
                    if isEditing {
                        editList
                    } else {
                        lazyForumList
                    }
                }
                #if os(iOS)
                // Always visible: with the default placement the field
                // hides until the list is pulled down, so the board
                // list looked like it had no search at all.
                .searchable(text: $searchText,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "게시판 검색")
                #else
                .searchable(text: $searchText, prompt: "게시판 검색")
                #endif
                .refreshable { await refresh() }
            }
        }
        // themedList must sit INSIDE siteTheme so it reads the
        // site-override theme from the environment, not the global.
        .themedList()
        .themedScreen("forum")
        .siteTheme(urlString: community.url)
            .navigationTitle(community.name)
        .inlineTitleDisplayMode()
        .toolbar {
            // `.topBarLeading` / `.topBarTrailing` are iOS-only; on macOS
            // the same items use `.navigation` / `.primaryAction`.
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
                    .themedEditButtonStyle()
            }
            ToolbarItem(placement: .topBarTrailing) {
                compareButton
            }
            ToolbarItem(placement: .topBarTrailing) {
                authMenu
            }
            ToolbarItem(placement: .topBarTrailing) {
                displayMenu
            }
            #else
            ToolbarItem(placement: .navigation) {
                Button(macEditing ? LocalizedStringKey("완료") : LocalizedStringKey("편집")) { macEditing.toggle() }
            }
            ToolbarItem(placement: .primaryAction) {
                compareButton
            }
            ToolbarItem(placement: .primaryAction) {
                authMenu
            }
            ToolbarItem(placement: .primaryAction) {
                displayMenu
            }
            #endif
        }
        .sheet(isPresented: $showCompare) {
            CompareWebSheet(
                title: community.name,
                urlString: community.url,
                nativeSummary: compareSummary)
        }
        .sheet(isPresented: $showCustomization) {
            ForumListCustomizationSheet(urlString: community.url)
                .customizationHalfSheet()
        }
        .sheet(isPresented: $showLoginSheet, onDismiss: { Task { signedIn = await SiteAuth.isSignedIn(community: community) } }) {
            LoginSheetView(community: community)
        }
        .sheet(item: $editingForum) { forum in
            // Own-state sheet: parent @State set just before
            // presentation was captured empty by sheet(item:),
            // leaving 저장 disabled with the name filled in.
            EditForumView(
                forum: forum,
                isFavorite: forumStore.isFavorite(forum),
                icon: forumStore.iconOverride(for: forum) ?? "default"
            ) { name, isFavorite, icon in
                forumStore.rename(forum, to: name)
                forumStore.setFavorite(forum, isFavorite: isFavorite)
                forumStore.setIcon(
                    icon == "default" ? nil : icon, for: forum)
            }
            .mediumSheet()
        }
        .alert("로그아웃", isPresented: $showLogoutAlert) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(logoutMessage))
        }
        .confirmationDialog("로그아웃할까요?",
                            isPresented: $showLogoutConfirmation,
                            titleVisibility: .visible) {
            Button("로그아웃", role: .destructive) {
                Task {
                    await SiteAuth.logout(community: community)
                    // Report what the signed-in check actually
                    // sees afterwards, not an assumed success.
                    signedIn = await SiteAuth.isSignedIn(community: community)
                    logoutMessage = signedIn
                        ? String(localized: "로그아웃을 시도했지만 로그인 상태로 보입니다. 사이트에서 직접 확인해 주세요.")
                        : String(localized: "로그아웃했습니다.")
                    showLogoutAlert = true
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("이 사이트의 로그인 정보와 웹 데이터가 이 기기에서 지워집니다.")
        }
        .task { await load() }
    }

    /// Edit mode keeps a real List: reorder (onMove) and
    /// delete-to-hide (onDelete) need it. Same groups, one
    /// section per group, so reorder/delete stay WITHIN a
    /// group. Uses unfiltered groups so a reorder operates
    /// on the group's complete list.
    private var editList: some View {
        List {
            ForEach(unfilteredGroups) { group in
                Section {
                    ForEach(group.forums) { forum in
                        rowContent(forum, navigate: false,
                                   lazy: false)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map {
                            group.forums[$0] }
                        for target in targets {
                            forumStore.hide(target)
                        }
                    }
                    .onMove {
                        forumStore.move(
                            inGroup: group.forums,
                            from: $0, to: $1,
                            for: community)
                    }
                } header: {
                    ThemedSectionHeader(title: group.name)
                }
            }
            hiddenForumsSection
        }
    }

    /// Non-edit board list as ScrollView+LazyVStack: only
    /// visible rows are built/measured. A List measured all
    /// 117 다모앙 rows during the push transition, stalling
    /// tap→transition for seconds on device even in Release
    /// (bisect: plain destination and 3-rows/group were
    /// instant; chunked expansion froze scrolling).
    /// Swipe actions do not exist outside List; the context
    /// menu keeps favorite/edit/icon/hide.
    private var lazyForumList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let refreshNotice {
                    HStack(alignment: .firstTextBaseline,
                           spacing: 8) {
                        Label(refreshNotice,
                              systemImage:
                                "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("다시 시도") {
                            Task { await refresh() }
                        }
                        .font(.footnote)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                if isSearching && allDisplayedForums.isEmpty
                    && visibleHiddenForums.isEmpty {
                    Text("검색 결과가 없습니다.")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                if usedFallback {
                    Text("일부 게시판은 사이트에서 직접 추출하지 못해 기본 목록으로 보여줍니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                if !visibleFavorites.isEmpty {
                    lazySectionHeader("즐겨찾기")
                    ForEach(visibleFavorites) { forum in
                        rowContent(forum, navigate: true,
                                   lazy: true)
                    }
                }
                ForEach(groups) { group in
                    if !group.forums.isEmpty {
                        lazySectionHeader(group.name)
                        ForEach(group.forums) { forum in
                            rowContent(forum, navigate: true,
                                       lazy: true)
                        }
                    }
                }
                if !visibleHiddenForums.isEmpty {
                    lazySectionHeader("숨긴 게시판")
                    ForEach(visibleHiddenForums) { forum in
                        hiddenForumRow(forum, lazy: true)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func lazySectionHeader(
        _ title: String) -> some View {
        ThemedSectionHeader(title: title)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity,
                   alignment: .leading)
    }

    private func hiddenForumRow(
        _ forum: Forum, lazy: Bool) -> some View {
        let row = HStack(spacing: theme.widgetSpacing) {
            Image(systemName: "eye.slash")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(forum.name)
                .themedText("forumName",
                            base: theme.titleBaseStyle,
                            baseColor: .secondary)
            Spacer()
            Button("복원") { forumStore.unhide(forum) }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    Text("\(forum.name) 복원"))
        }
        return Group {
            if lazy {
                row.themedLazyRow()
            } else {
                row.themedListRow()
            }
        }
    }

    /// 숨긴 게시판 restore rows. The section itself is always
    /// present (header hidden when empty) so hiding/restoring a
    /// forum never adds/removes a section in the same update
    /// that changes row counts.
    @ViewBuilder
    private var hiddenForumsSection: some View {
        Section {
            ForEach(visibleHiddenForums) { forum in
                hiddenForumRow(forum, lazy: false)
            }
        } header: {
            if !visibleHiddenForums.isEmpty {
                ThemedSectionHeader(title: "숨긴 게시판")
            }
        }
    }

    /// Half-sheet original site over the native board list,
    /// for side-by-side comparison and issue reports.
    private var compareButton: some View {
        Button { showCompare = true } label: {
            Image(systemName: "rectangle.split.1x2")
        }
        .accessibilityLabel("웹 원본과 비교")
    }

    private var compareSummary: String {
        let forums = unfilteredGroups.flatMap { $0.forums }
        let first = forums.prefix(5).map { $0.name }
            .joined(separator: ", ")
        return String(localized: "게시판 목록 · 게시판 \(forums.count)개 · 처음: \(first)")
    }

    /// Opens the customization half sheet over the live
    /// board list, so display toggles preview in place.
    private var displayMenu: some View {
        Button { showCustomization = true } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .accessibilityLabel("목록 커스터마이징")
    }

    /// Sign in / sign out menu (person). Login opens the site's
    /// login page in a sheet WebView (shared data store, so the login
    /// persists); logout clears this site's cookies and web data only.
    private var authMenu: some View {
        Menu {
            if signedIn {
                Button("로그아웃", role: .destructive) {
                    showLogoutConfirmation = true
                }
            } else {
                Button("로그인") { showLoginSheet = true }
            }
        } label: {
            Image(systemName: signedIn ? "person.fill" : "person")
        }
        .accessibilityLabel("계정")
        .accessibilityValue(Text(signedIn
                                 ? LocalizedStringKey("로그인됨")
                                 : LocalizedStringKey("로그인 안 됨")))
        .task { signedIn = await SiteAuth.isSignedIn(community: community) }
    }

    /// This forum's icon symbol: its own override when set,
    /// otherwise the global style; nil hides the icon (the
    /// "none" override, or icons turned off globally/theme).
    private func iconSymbol(for forum: Forum) -> String? {
        guard effectiveShowIcon else { return nil }
        switch forumStore.iconOverride(for: forum) {
        case "none": return nil
        case let symbol?: return ForumListDisplaySettings.symbol(for: symbol)
        case nil: return ForumListDisplaySettings.symbol(for: iconStyle)
        }
    }

    /// The forum icon; the dot style renders small so it
    /// reads as a bullet, not a filled circle.
    @ViewBuilder
    private func forumIcon(_ forum: Forum) -> some View {
        if let symbol = iconSymbol(for: forum) {
            Image(systemName: symbol)
                .font(symbol == "circle.fill" ? .caption2 : nil)
                .foregroundStyle(theme.accent ?? Color.accentColor)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func rowLabel(_ forum: Forum) -> some View {
        HStack(spacing: theme.widgetSpacing) {
            if theme.forumIconPosition != "trailing" {
                forumIcon(forum)
            }
            Text(forum.name)
                .themedText("forumName", base: theme.titleBaseStyle)
            if theme.forumIconPosition == "trailing" {
                forumIcon(forum)
            }
        }
    }

    private func startEditing(_ forum: Forum) {
        editingForum = forum
    }

    @ViewBuilder
    private func starButton(_ forum: Forum) -> some View {
        let isFavorite = forumStore.isFavorite(forum)
        Button(action: { forumStore.toggleFavorite(forum) }) {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .foregroundStyle(isFavorite ? .yellow : .secondary)
                // 44pt tap target around the small glyph, so a
                // near-miss does not open the board instead.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "\(forum.name) 즐겨찾기")))
        .accessibilityValue(Text(isFavorite
                                 ? LocalizedStringKey("켜짐")
                                 : LocalizedStringKey("꺼짐")))
        .accessibilityAddTraits(isFavorite ? .isSelected : [])
    }

    private func rowContent(_ forum: Forum, navigate: Bool,
                            lazy: Bool) -> some View {
        Group {
            if navigate {
                // The link carries the board name as its label
                // (one VoiceOver element); the star stays a
                // separate button outside the link, and the
                // 목록 꺾쇠 is decorative. The system disclosure
                // indicator is hidden so the chevron is ours to
                // show or hide.
                HStack(spacing: theme.widgetSpacing) {
                    if effectiveShowStar,
                       theme.forumStarPosition == "leading" {
                        starButton(forum)
                    }
                    rowLabel(forum)
                        .accessibilityHidden(true)
                    Spacer(minLength: 8)
                    if effectiveShowStar,
                       theme.forumStarPosition != "leading" {
                        starButton(forum)
                    }
                    if effectiveShowChevron {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .background {
                    // Background link, not a label-wrapping
                    // link: see ListChevronNavigationLink
                    // for the tap-stall measurement.
                    NavigationLink(destination:
                        LazyDestination {
                            PostListView(forum: forum)
                        }) {
                        // Fill the row: an EmptyView label
                        // collapses the link's hit frame to
                        // the chevron, so center taps miss.
                        Color.clear
                            .frame(maxWidth: .infinity,
                                   maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .opacity(0.01)
                    .accessibilityLabel(Text(forum.name))
                }
            } else {
                rowLabel(forum)
            }
        }
        .modifier(LazyOrListRow(lazy: lazy))
        .contextMenu {
            Button(action: { forumStore.toggleFavorite(forum) }) {
                Label(forumStore.isFavorite(forum)
                      ? LocalizedStringKey("즐겨찾기 해제")
                      : LocalizedStringKey("즐겨찾기"),
                      systemImage: forumStore.isFavorite(forum)
                      ? "star.slash" : "star")
            }
            Button(action: { startEditing(forum) }) {
                Label("게시판 편집", systemImage: "pencil")
            }
            Menu {
                Button(action: { forumStore.setIcon(nil, for: forum) }) {
                    Label("기본", systemImage: ForumListDisplaySettings.symbol(for: iconStyle))
                }
                ForEach(ForumListDisplaySettings.individualIcons,
                        id: \.symbol) { style in
                    Button(action: { forumStore.setIcon(style.symbol, for: forum) }) {
                        Label(LocalizedStringKey(style.label),
                              systemImage: style.symbol)
                    }
                }
                Button(action: { forumStore.setIcon("none", for: forum) }) {
                    Label("숨김", systemImage: "eye.slash")
                }
            } label: {
                Label("아이콘 선택", systemImage: "photo.on.rectangle")
            }
            Button(role: .destructive,
                   action: { forumStore.hide(forum) }) {
                Label("게시판 숨기기", systemImage: "eye.slash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button(action: { forumStore.toggleFavorite(forum) }) {
                Label(forumStore.isFavorite(forum) ? LocalizedStringKey("즐겨찾기 해제") : LocalizedStringKey("즐겨찾기"), systemImage: "star")
            }.tint(.yellow)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: { startEditing(forum) }) {
                Label("편집", systemImage: "pencil")
            }.tint(.blue)
            Button(action: { forumStore.hide(forum) }) {
                Label("숨기기", systemImage: "eye.slash")
            }.tint(.gray)
        }
    }

    /// Show the cached list immediately when one exists. The
    /// initial load runs once while this screen is on the stack
    /// (returning from a post list does not refetch), and a
    /// cache younger than five minutes is not refreshed on
    /// re-entry either; pull-to-refresh / 다시 시도 pass
    /// force and always fetch. With no cache, fetch as before
    /// (loading state, then error on failure).
    @MainActor
    private func load(force: Bool = false) async {
        if !force, hasAttemptedInitialLoad {
            isLoading = false
            return
        }
        hasAttemptedInitialLoad = true
        // An empty cached entry (stored by an older build whose
        // extraction found nothing) must not count as a list: it
        // showed "게시판을 찾지 못했습니다" while the refresh fetch
        // hung, with no way out. DCInside's index fetch can stall
        // indefinitely, so seed the curated groups up front and let
        // the refresh replace them if it ever returns.
        if ForumService.shared.isDCInside(community),
           forumStore.displayGroups(for: community).flatMap({ $0.forums }).isEmpty {
            forumStore.setCache(ForumService.shared.curatedDCInsideGroups(community: community),
                                usedFallback: true, for: community)
            usedFallback = true
            isLoading = false
            errorMessage = nil
            await refresh()
        } else if let entry = forumStore.cachedEntry(for: community),
                  !entry.groups.flatMap({ $0.forums }).isEmpty {
            usedFallback = entry.usedFallback
            isLoading = false
            errorMessage = nil
            if force || Date().timeIntervalSince(entry.fetchedAt) > 300 {
                // Let the push animation and first list
                // render finish before the background
                // refresh competes for the main thread.
                if !force {
                    try? await Task.sleep(
                        for: .milliseconds(800))
                }
                await refresh()
            }
        } else {
            isLoading = true
            errorMessage = nil
            await refresh()
            isLoading = false
        }
    }

    /// Fresh fetch (also used by pull-to-refresh). On success the
    /// cache is replaced; on failure the cached list stays with
    /// an inline notice, unless there is nothing cached at all,
    /// which is the full-screen error.
    @MainActor
    private func refresh() async {
        do {
            let html = try await ForumService.shared.fetchHTML(
                urlString: ForumService.shared.forumListFetchURL(for: community))
            // Extraction is regex work over a large page;
            // running it on the main actor froze the list
            // for seconds in debug builds.
            let result = await Task.detached(
                priority: .userInitiated) {
                ForumService.shared.extractForumGroups(
                    community: community, html: html)
            }.value
            forumStore.setCache(result.groups, usedFallback: result.usedFallback, for: community)
            usedFallback = result.usedFallback
            errorMessage = nil
            refreshNotice = nil
        } catch {
            // DCInside's index fetch is stubbed for some IPs/UAs;
            // the curated grouped list stands in instead of an
            // error (or a stale single-board fallback cache).
            if ForumService.shared.isDCInside(community) {
                let groups = ForumService.shared.curatedDCInsideGroups(community: community)
                forumStore.setCache(groups, usedFallback: true, for: community)
                usedFallback = true
                errorMessage = nil
                refreshNotice = nil
                return
            }
            if let entry = forumStore.cachedEntry(for: community),
               !entry.groups.flatMap({ $0.forums }).isEmpty {
                refreshNotice = String(localized: "새로고침하지 못해 저장된 목록을 보여줍니다.")
            } else {
                errorMessage = String(localized: "게시판을 불러오지 못했습니다. 인터넷 연결을 확인하거나, 웹으로 직접 보기를 이용해 주세요.")
                usedFallback = false
            }
        }
    }
}

/// Forum edit sheet with its own state initialized from the
/// forum being edited. Icon selection is "default" (global
/// style), "none" (hidden), or an SF Symbol name.
private struct EditForumView: View {
    let forum: Forum
    let onSave: (String, Bool, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var isFavorite: Bool
    @State private var icon: String

    init(forum: Forum, isFavorite: Bool, icon: String,
         onSave: @escaping (String, Bool, String) -> Void) {
        self.forum = forum
        self.onSave = onSave
        _name = State(initialValue: forum.name)
        _isFavorite = State(initialValue: isFavorite)
        _icon = State(initialValue: icon)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("이름", text: $name)
                Toggle("즐겨찾기", isOn: $isFavorite)
                Section("게시판 아이콘") {
                    ForumIconGridPicker(selection: $icon)
                }
            }
            .navigationTitle("게시판 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        onSave(name, isFavorite, icon)
                        dismiss()
                    }.disabled(name.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// Forum list row display toggles (toolbar menu),
/// persisted in UserDefaults; all default to shown.
enum ForumListDisplaySettings {
    static let showIconKey = "forumList.showIcon"
    static let iconStyleKey = "forumList.iconStyle"
    static let showStarKey = "forumList.showStar"
    static let showChevronKey = ListDisplaySettings.showChevronKey

    /// Forum row icon choices (SF Symbol name, label key).
    /// The stored value is the symbol name itself, so an
    /// unknown value (older/newer build) falls back to the
    /// default instead of rendering a missing symbol.
    static let defaultIconStyle = "list.bullet"
    static let iconStyles: [(symbol: String, label: String)] = [
        ("list.bullet", "목록 모양"),
        ("folder", "폴더"),
        ("bubble.left", "말풍선"),
        ("number", "해시"),
        ("circle.fill", "점"),
    ]
    /// Wider choices for a single forum's own icon (edit sheet
    /// grid and the row context menu). Includes the global
    /// styles first, so a per-forum pick can match them.
    static let individualIcons: [(symbol: String, label: String)] = iconStyles + [
        ("star", "별"),
        ("heart", "하트"),
        ("flame", "불꽃"),
        ("megaphone", "확성기"),
        ("questionmark.circle", "물음표"),
        ("book", "책"),
        ("gamecontroller", "게임"),
        ("music.note", "음악"),
        ("photo", "사진"),
        ("video", "영상"),
        ("cart", "장바구니"),
        ("briefcase", "가방"),
        ("graduationcap", "학사모"),
        ("cpu", "칩"),
        ("leaf", "잎"),
        ("globe", "지구본"),
        ("person.2", "사람"),
        ("calendar", "달력"),
        ("bell", "종"),
        ("wrench.and.screwdriver", "도구"),
    ]
    static func symbol(for style: String) -> String {
        individualIcons.contains { $0.symbol == style }
            ? style : defaultIconStyle
    }
}

/// Forum icon picker shared by the forum-list half sheet
/// (eye tab) and Settings → 게시판 목록. Bound to the same
/// AppStorage key the rows read, so the list behind the
/// half sheet updates as the choice changes.
struct ForumIconStylePicker: View {
    @Binding var selection: String

    var body: some View {
        Picker("게시판 아이콘", selection: Binding(
            get: { ForumListDisplaySettings.symbol(for: selection) },
            set: { selection = $0 })) {
            ForEach(ForumListDisplaySettings.iconStyles,
                    id: \.symbol) { style in
                Label(LocalizedStringKey(style.label),
                      systemImage: style.symbol)
                    .tag(style.symbol)
            }
        }
        .themedPickerStyle()
    }
}

/// Per-forum icon grid for the forum edit sheet. Selection is
/// "default" (global style), "none" (hidden), or a symbol name;
/// the chosen cell is ringed in the accent color.
struct ForumIconGridPicker: View {
    @Binding var selection: String

    private var choices: [(value: String, symbol: String, label: String)] {
        [("default", "arrow.uturn.backward", "기본")]
            + ForumListDisplaySettings.individualIcons
                .map { ($0.symbol, $0.symbol, $0.label) }
            + [("none", "eye.slash", "숨김")]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)],
                  spacing: 8) {
            ForEach(choices, id: \.value) { choice in
                Button { selection = choice.value } label: {
                    VStack(spacing: 4) {
                        Image(systemName: choice.symbol)
                            .font(choice.symbol == "circle.fill"
                                  ? .caption2 : .title3)
                        Text(LocalizedStringKey(choice.label))
                            .font(.caption2)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(selection == choice.value
                                  ? Color.accentColor.opacity(0.15)
                                  : Color.clear)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(selection == choice.value
                                    ? Color.accentColor : Color.clear,
                                    lineWidth: 2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(LocalizedStringKey(choice.label))
                .accessibilityAddTraits(selection == choice.value
                                        ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// List display settings shared by every list. The key keeps
/// its original forum-list name so an existing choice carries
/// over to the other lists.
enum ListDisplaySettings {
    static let showChevronKey = "forumList.showChevron"
}

/// Navigation row whose trailing 목록 꺾쇠 follows the shared
/// toggle. The link sits in the row background (hidden,
/// EmptyView label) rather than wrapping the label: a real
/// NavigationLink wrapping the label, combined with the
/// row's context menu and swipe actions, stalled tap
/// recognition for seconds on device (measured tap→body
/// 19.9s, body itself 4ms; see tap-delay review doc).
/// VoiceOver still gets one labeled link: callers pass an
/// explicit accessibilityLabel/value, applied to the
/// background link, and the visible label is hidden from
/// accessibility in that case.
struct ListChevronNavigationLink<Destination: View,
                                 Label: View>: View {
    @AppStorage(ListDisplaySettings.showChevronKey)
    private var showChevron = true
    @Environment(\.appTheme) private var theme
    let destination: Destination
    let accessibilityLabel: String?
    let accessibilityValue: String?
    let label: Label

    init(destination: Destination,
         accessibilityLabel: String? = nil,
         accessibilityValue: String? = nil,
         @ViewBuilder label: () -> Label) {
        self.destination = destination
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityValue = accessibilityValue
        self.label = label()
    }

    var body: some View {
        HStack(spacing: 8) {
            label
                .accessibilityHidden(
                    accessibilityLabel != nil)
            Spacer(minLength: 8)
            if theme.showListChevron ?? showChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .background {
            NavigationLink(destination: destination) {
                Color.clear
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .opacity(0.01)
            .modifier(RowLinkAccessibility(
                label: accessibilityLabel,
                value: accessibilityValue))
        }
    }
}

/// Applies an explicit VoiceOver label/value to a row link
/// only when the caller supplied one; otherwise the link
/// keeps the label view's combined text.
private struct RowLinkAccessibility: ViewModifier {
    let label: String?
    let value: String?
    func body(content: Content) -> some View {
        var view = AnyView(content)
        if let label {
            view = AnyView(view.accessibilityLabel(Text(label)))
        }
        if let value {
            view = AnyView(view.accessibilityValue(Text(value)))
        }
        return view
    }
}

/// Login page in a sheet, using the shared web data store (via
/// CommunityWebView) so the login persists for the post and web views.
private struct LoginSheetView: View {
    let community: Community
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CommunityWebView(title: "로그인", urlString: SiteAuth.loginURL(for: community))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("완료") { dismiss() }
                    }
                }
        }
        .mediumLargeSheet()
    }
}

/// Forum-list display toggles in a half sheet over the live
/// board list. Same AppStorage keys the list reads, so the
/// background updates as toggles change. A theme-specified
/// axis shows its effective value and is disabled here;
/// edit it in the theme.
struct ForumListCustomizationSheet: View {
    let urlString: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ForumListDisplaySettings.showIconKey)
    private var showIcon = true
    @AppStorage(ForumListDisplaySettings.iconStyleKey)
    private var iconStyle = ForumListDisplaySettings.defaultIconStyle
    @AppStorage(ForumListDisplaySettings.showStarKey)
    private var showStar = true
    @AppStorage(ForumListDisplaySettings.showChevronKey)
    private var showChevron = true
    @AppStorage(ThemeStore.selectedKey) private var themeID = "system"
    @AppStorage(ThemeStore.customKey) private var themeCustomJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var themeOverridesJSON = "{}"
    @AppStorage(GlobalTextStyleSettings.key)
    private var globalTextStylesJSON = "{}"
    @AppStorage(GlobalListStyleSettings.key)
    private var globalListStyleJSON = "{}"
    @AppStorage(GlobalTextOrderSettings.key)
    private var globalTextOrderJSON = "[]"
    private var theme: AppTheme {
        _ = globalTextStylesJSON
        _ = globalListStyleJSON
        _ = globalTextOrderJSON
        return ThemeStore.effectiveFromDefaults(urlString: urlString)
    }

    var body: some View {
        ListCustomizationSheetScaffold(
            theme: theme,
            groups: [TextWidgetGroup(title: "행",
                                     elements: ["forumName"]),
                     TextWidgetGroup(title: "섹션",
                                     elements: ["sectionHeader"])]) {
                Section("게시판 목록") {
                    Toggle("아이콘 표시", isOn: Binding(
                        get: { theme.showForumIcon ?? showIcon },
                        set: { showIcon = $0 }))
                        .disabled(theme.showForumIcon != nil)
                    ForumIconStylePicker(selection: $iconStyle)
                    Toggle("즐겨찾기 별 표시", isOn: Binding(
                        get: { theme.showFavoriteStar ?? showStar },
                        set: { showStar = $0 }))
                        .disabled(theme.showFavoriteStar != nil)
                    Toggle("목록 꺾쇠 표시", isOn: Binding(
                        get: { theme.showListChevron ?? showChevron },
                        set: { showChevron = $0 }))
                        .disabled(theme.showListChevron != nil)
                }
        }
    }
}


/// Defers building the destination view until the link
/// is actually pushed. List rows otherwise construct a
/// full destination view (with its property wrappers)
/// for every row on every render.
struct LazyDestination<Content: View>: View {
    let build: () -> Content
    init(@ViewBuilder build: @escaping () -> Content) {
        self.build = build
    }
    var body: some View { build() }
}


