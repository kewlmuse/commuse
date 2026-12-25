import SwiftUI

struct PostListView: View {
    let forum: Forum
    /// Sample rows for SwiftUI previews: when set, the view shows them
    /// as-is and never fetches (no load, no infinite scroll). Nil in
    /// the app, where page 1 loads from the network.
    private let previewPosts: [Post]?
    @State private var posts: [Post]
    @State private var isLoading: Bool
    @State private var errorMessage: String?
    /// Inline note when a refresh failed but existing rows are
    /// still shown (the full-screen error is only for an empty
    /// list), so good rows are never discarded by a failure.
    @State private var refreshError: String?
    @State private var isRefreshing = false
    // Pagination state: page 1 is loaded by load(); loadMore() fetches
    // the next page and appends it, until a page yields no new posts.
    @State private var page = 1
    @State private var isLoadingMore = false
    @State private var hasMore: Bool
    @State private var loadMoreError: String?
    // Damoang's JSON API has its own page counter, separate from the
    // HTML `page` above: it starts at API page 1 (see loadMore).
    @State private var damoangApiPage = 0
    @AppStorage("postList.hideNotices") private var hideNotices = false
    @AppStorage("postList.showViews") private var showViews = true
    @AppStorage("postList.showLikes") private var showLikes = true
    @AppStorage("postList.showComments") private var showComments = true
    @AppStorage("postList.showAvatar") private var showAvatar = true
    @AppStorage("postList.showAuthor") private var showAuthor = true
    @AppStorage("postList.showDate") private var showDate = true
    @State private var showCustomization = false
    @State private var showCompare = false
    // Write-post button: only for signed-in sites. The URL is the
    // write link discovered in the board HTML when there is one,
    // else SiteAuth's per-host pattern.
    @State private var signedIn = false
    @State private var discoveredWriteURL: String?
    private var writeURL: String? {
        discoveredWriteURL ?? SiteAuth.writeURL(for: forum)
    }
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
        return ThemeStore.effectiveFromDefaults(urlString: forum.url)
    }
    @State private var visited: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: "postList.visited") ?? [])

    private func markVisited(_ post: Post) {
        visited.insert(post.url)
        UserDefaults.standard.set(Array(visited), forKey: "postList.visited")
        var history = HistoryEntry.load()
        history.removeAll { $0.url == post.url }
        history.insert(HistoryEntry(title: post.title, url: post.url,
                                    community: forum.communityName, forum: forum.name, visitedAt: Date()), at: 0)
        HistoryEntry.save(history)
    }

    private var visiblePosts: [Post] {
        (theme.hideNotices ?? hideNotices)
            ? posts.filter { !$0.isNotice } : posts
    }

    init(forum: Forum, previewPosts: [Post]? = nil) {
        self.forum = forum
        self.previewPosts = previewPosts
        _posts = State(initialValue: previewPosts ?? [])
        _isLoading = State(initialValue: previewPosts == nil)
        // hasMore=false also makes loadMore() a no-op in previews.
        _hasMore = State(initialValue: previewPosts == nil)
    }

    var body: some View {
        Group {
            if isLoading && posts.isEmpty {
                PostSkeletonList()
            } else if let errorMessage, posts.isEmpty {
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
                            Button("다시 시도") { Task { await load() } }
                                .themedProminentButtonStyle()
                            NavigationLink(destination: CommunityWebView(title: forum.name, urlString: forum.url)) {
                                Label("게시판 웹으로 보기", systemImage: "globe")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }
                .refreshable { await load() }
            } else if posts.isEmpty {
                List {
                    Section {
                        VStack(spacing: 12) {
                            Text("글을 찾지 못했습니다. 로그인이 필요한 게시판일 수 있습니다.")
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                            Button("다시 시도") { Task { await load() } }
                                .themedProminentButtonStyle()
                            NavigationLink(destination: CommunityWebView(title: forum.name, urlString: forum.url)) {
                                Label("게시판 웹으로 보기", systemImage: "globe")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }
                .refreshable { await load() }
            } else {
                List {
                    if let refreshError {
                        Section {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Label(refreshError,
                                      systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("다시 시도") {
                                    Task { await load(preservingExisting: true) }
                                }
                                .font(.footnote)
                            }
                        }
                    }
                    if visiblePosts.isEmpty {
                        // Every loaded post is a notice and
                        // 공지 숨기기 is on: explain instead of
                        // showing a blank list, and offer the
                        // way out plus the next page (there is
                        // no last row to trigger infinite scroll).
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("불러온 글이 모두 공지라 숨겨졌습니다.")
                                    .foregroundStyle(.secondary)
                                if theme.hideNotices == true {
                                    Text("테마에서 공지 숨기기가 켜져 있습니다.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Button("공지 보기") { hideNotices = false }
                                        .buttonStyle(.bordered)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    ForEach(visiblePosts) { post in
                        // 목록 꺾쇠 follows the shared list toggle;
                        // the link carries title + meta (+ 읽음
                        // as its value) for VoiceOver.
                        ListChevronNavigationLink(
                            destination: CommunityWebView(title: post.title, urlString: post.url, readerMode: true, readerHideSelectors: forum.siteConfig?.readerHideSelectors ?? []).onAppear { markVisited(post) },
                            accessibilityLabel: postAccessibilityLabel(post),
                            accessibilityValue: visited.contains(post.url)
                                ? String(localized: "읽음") : nil) {
                            postRow(post)
                        }
                        .themedListRow()
                        .opacity(visited.contains(post.url) ? 0.65 : 1)
                        .onAppear {
                            // Last row coming on screen = user scrolled to
                            // the bottom: fetch the next page.
                            if post.id == visiblePosts.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                    // Infinite-scroll footer: loading spinner, a retry
                    // row on failure, a manual 더 불러오기 (the way
                    // forward when no row can trigger the next page,
                    // e.g. all notices hidden), or the end note.
                    Section {
                        if isLoadingMore {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("더 불러오는 중…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let loadMoreError {
                            VStack(spacing: 8) {
                                Text(loadMoreError)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Button("다시 시도") { Task { await loadMore() } }
                                    .buttonStyle(.bordered)
                            }
                        } else if hasMore {
                            Button("더 불러오기") {
                                Task { await loadMore() }
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Text("더 이상 글이 없습니다")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .refreshable { await load(preservingExisting: true) }
            }
        }
        // themedList must sit INSIDE siteTheme so it reads the
        // site-override theme from the environment, not the global.
        .themedList()
        .themedScreen("postList")
        .siteTheme(urlString: forum.url)
            .navigationTitle(forum.name)
        .inlineTitleDisplayMode()
        .toolbar {
            // Write a post on the site itself (plain web view, so
            // the site's editor, attachments, and captcha all work).
            // Shown only when signed in to this site and a write
            // page is known for this board.
            if signedIn, let writeURL {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(destination: CommunityWebView(title: "글쓰기", urlString: writeURL)) {
                        Label("글쓰기", systemImage: "square.and.pencil")
                    }
                }
            }
            // Everything except write lives behind the dots
            // button (user direction): view as web, compare
            // with the original, and list customization.
            // .primaryAction works on both iOS and macOS.
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    NavigationLink(destination: CommunityWebView(title: forum.name, urlString: forum.url)) {
                        Label("웹으로 보기", systemImage: "globe")
                    }
                    Button { showCompare = true } label: {
                        Label("웹 원본과 비교",
                              systemImage: "rectangle.split.1x2")
                    }
                    Button { showCustomization = true } label: {
                        Label("목록 커스터마이징",
                              systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("더 보기")
            }
        }
        .sheet(isPresented: $showCompare) {
            CompareWebSheet(
                title: forum.name,
                urlString: forum.url,
                nativeSummary: compareSummary)
        }
        .sheet(isPresented: $showCustomization) {
            PostListCustomizationSheet(urlString: forum.url)
                .customizationHalfSheet()
        }
        .task {
            // Previews show their sample rows as-is; only the app fetches.
            // .task reruns when this view reappears (e.g. back from a
            // post), so only load when there is nothing to show yet —
            // returning to the list must keep the existing rows,
            // pagination, and scroll position instead of reloading
            // page 1. An empty list (first load failed or found no
            // posts) still loads, so retry is never blocked.
            // Pull-to-refresh remains the manual reload path.
            // Signed-in check runs alongside the load so the
            // 글쓰기 button does not pop in late and shift the
            // toolbar after the list appears.
            async let signedInCheck = SiteAuth.isSignedIn(urlString: forum.url)
            if previewPosts == nil, posts.isEmpty { await load() }
            signedIn = await signedInCheck
        }
    }

    /// VoiceOver label for a post row: title plus the meta the
    /// row shows (respecting the same toggles), with counts
    /// named (조회/공감/댓글) instead of bare numbers. 읽음 is
    /// the link's accessibility value, 공지 is spoken here.
    private func postAccessibilityLabel(_ post: Post) -> String {
        var parts: [String] = []
        if post.isNotice { parts.append(String(localized: "공지")) }
        parts.append(post.title)
        if theme.showPostAuthor ?? showAuthor,
           let author = post.author, !author.isEmpty {
            parts.append(author)
        }
        if let memo = post.memo, !memo.isEmpty {
            parts.append(String(localized: "메모 \(memo)"))
        }
        if theme.showPostDate ?? showDate,
           let date = post.dateText, !date.isEmpty {
            parts.append(date)
        }
        if theme.showPostViews ?? showViews,
           let views = post.viewsText, !views.isEmpty {
            parts.append(String(localized: "조회 \(views)"))
        }
        if theme.showPostLikes ?? showLikes, let likes = post.likes {
            parts.append(String(localized: "공감 \(likes)"))
        }
        if theme.showPostComments ?? showComments,
           let comments = post.commentCount {
            parts.append(String(localized: "댓글 \(comments)"))
        }
        return parts.joined(separator: ", ")
    }

    private var compareSummary: String {
        let first = visiblePosts.prefix(5).map { $0.title }
            .joined(separator: " / ")
        return String(localized: "글 목록 · 글 \(visiblePosts.count)개 · 처음: \(first)")
    }

    /// Load page 1. With preservingExisting (pull-to-refresh),
    /// the current rows, scroll position, and pagination stay
    /// on screen while fetching and survive a failure (inline
    /// note instead); they are replaced only on success. The
    /// skeleton is only for an empty list.
    @MainActor
    private func load(preservingExisting: Bool = false) async {
        let preserving = preservingExisting && !posts.isEmpty
        if preserving {
            isRefreshing = true
        } else {
            isLoading = true
            errorMessage = nil
            page = 1
            damoangApiPage = 0
            hasMore = true
            isLoadingMore = false
            loadMoreError = nil
        }
        do {
            // A v2 script may route page 1 elsewhere (API-first
            // sites); fetching stays native either way.
            let fetchURL: String
            switch ForumService.shared.scriptFetchTarget(
                config: forum.siteConfig, boardURL: forum.url, page: 1,
                boardName: forum.name) {
            case .url(let url): fetchURL = url
            case .useDefault, .noMorePages: fetchURL = forum.url
            }
            let html = try await ForumService.shared.fetchHTML(urlString: fetchURL)
            // The board page's own 글쓰기 link, when present, is the
            // write URL; SiteAuth patterns are the fallback.
            discoveredWriteURL = SiteAuth.discoveredWriteURL(html: html, boardURL: forum.url)
            posts = ForumService.shared.extractPosts(
                forumURL: fetchURL, html: html,
                ownLabels: ForumService.shared.ownBoardLabels(for: forum),
                config: forum.siteConfig,
                page: 1, boardName: forum.name, boardURL: forum.url
            )
            page = 1
            damoangApiPage = 0
            hasMore = true
            isLoadingMore = false
            loadMoreError = nil
            errorMessage = nil
            refreshError = nil
        } catch {
            if preserving {
                refreshError = String(localized: "새로고침하지 못해 기존 목록을 보여줍니다.")
            } else {
                errorMessage = String(localized: "글 목록을 불러오지 못했습니다. 인터넷 연결을 확인하거나, 웹으로 직접 보기를 이용해 주세요.")
                posts = []
            }
            isLoading = false
            isRefreshing = false
            return
        }
        isLoading = false
        isRefreshing = false
        // Page 1 is already on screen at this point; the enrichment
        // below only fills in fields the HTML parse missed (e.g. views
        // on /new) and never blocks the list.
        Task { await enrichPageOneWithDamoangAPI() }
        Task { await enrichMemos() }
    }

    /// Fill in fields the HTML page-1 parse missed, from Damoang's
    /// JSON API page 1 — the same page the HTML came from. The API
    /// knows views (wr_hit), author, and date for every post, while
    /// the HTML parse drops them on some boards (e.g. /new shows no
    /// views/likes/comments, though the API returns wr_hit for the
    /// same posts). Only fields that are missing are filled — never
    /// overwrites anything the HTML parse already provided, and never
    /// touches likes/comments (the API has none). One exception:
    /// a views value shaped like a date ("12.10") is not a real view
    /// count — the old parser mistook the date token for views on
    /// older /new rows — so it IS overwritten with the API's wr_hit.
    /// A failed API call leaves the HTML rows exactly as they are;
    /// this is enrichment, not the main load, so there is no error
    /// state here.
    /// Attach the signed-in user's member memos (Damoang) to rows.
    @MainActor
    private func enrichMemos(boardSlug: String? = nil, apiPage: Int = 1) async {
        if let boardSlug {
            let authorIDs = await ForumService.shared.fetchDamoangAuthorIDs(boardSlug: boardSlug, page: apiPage)
            for index in posts.indices where posts[index].authorID == nil {
                if let id = ForumService.shared.damoangPostID(from: posts[index].url) {
                    posts[index].authorID = authorIDs[id]
                }
            }
        }
        let ids = posts.compactMap(\.authorID)
        guard !ids.isEmpty else { return }
        let memos = await ForumService.shared.fetchDamoangMemos(authorIDs: ids)
        guard !memos.isEmpty else { return }
        for index in posts.indices {
            guard let id = posts[index].authorID, let memo = memos[id] else { continue }
            posts[index].memo = memo.content
            posts[index].memoColor = memo.color
        }
    }

    @MainActor
    private func enrichPageOneWithDamoangAPI() async {
        guard let slug = ForumService.shared.damoangBoardSlug(for: forum.url),
              !posts.isEmpty else { return }
        // Aggregate rows (공감글/새글/모아보기) carry no author in
        // the HTML at all — no author segment, no postsData — and
        // the aggregate slug 404s on the boards API. Leave the
        // author blank there; do not fetch it from each post's own
        // board.
        guard !ForumService.shared.isDamoangAggregateSlug(slug) else { return }
        guard let apiPosts = await ForumService.shared.fetchDamoangPosts(boardSlug: slug, page: 1) else { return }
        var byID: [String: Post] = [:]
        for api in apiPosts {
            guard let id = ForumService.shared.damoangPostID(from: api.url) else { continue }
            byID[id] = api
        }
        guard !byID.isEmpty else { return }
        var changed = false
        var enriched = posts
        for index in enriched.indices {
            guard let id = ForumService.shared.damoangPostID(from: enriched[index].url),
                  let api = byID[id] else { continue }
            let currentViews = enriched[index].viewsText ?? ""
            if (currentViews.isEmpty || ForumService.shared.isDateShaped(currentViews)),
               let views = api.viewsText, !views.isEmpty {
                enriched[index].viewsText = views
                changed = true
            }
            if (enriched[index].dateText ?? "").isEmpty, let date = api.dateText, !date.isEmpty {
                enriched[index].dateText = date
                changed = true
            }
            if ((enriched[index].author ?? "").isEmpty || (enriched[index].author ?? "").contains("<")),
               let author = api.author, !author.isEmpty {
                enriched[index].author = author
                changed = true
            }
            // A title identical to the author is a parse artifact
            // (photo-avatar rows put the author segment where the
            // title detector looked) — the API subject is the truth.
            if enriched[index].title == (enriched[index].author ?? ""),
               api.title != enriched[index].title {
                enriched[index].title = api.title
                changed = true
            }
        }
        if changed {
            posts = enriched
        }
    }

    /// Fetch the next page and append its posts. Does nothing while a
    /// load is in progress or when the previous page already came back
    /// empty (hasMore == false). A failure keeps the posts already
    /// shown and surfaces an inline retry in the footer.
    ///
    /// Damoang boards use Damoang's JSON API (its HTML ?page= is
    /// ignored and returns homepage/widget posts); if the API call
    /// fails (nil), the HTML page is tried as a fallback. Page 1
    /// (load()) stays HTML-only — it carries the 공지 rows, likes, and
    /// comment counts the API list does not provide.
    ///
    /// The Damoang API has its own page counter (`damoangApiPage`)
    /// that starts at API page 1, not 2: HTML page 1 shows fewer posts
    /// than the API's limit of 30, so API page 1 holds posts HTML
    /// page 1 missed, and fetching it first (appending only posts not
    /// already shown) closes that gap. The counter advances on every
    /// successful API fetch — API page 1 mostly duplicates HTML page 1,
    /// so an all-duplicate page must NOT end the scroll; only a short
    /// API page (fewer than 30 items) means the board ran out of posts.
    @MainActor
    private func loadMore() async {
        guard !isLoading, !isRefreshing, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        loadMoreError = nil
        do {
            if forum.siteConfig?.hasScript == true {
                try await loadMoreScriptPage()
            } else if let slug = ForumService.shared.damoangBoardSlug(for: forum.url) {
                // An all-duplicate API page appends nothing, so
                // no new last row appears to retrigger loadMore:
                // keep fetching (bounded) until a page yields
                // new posts or the board runs out, instead of
                // stalling the scroll permanently.
                var fetchedNewPosts = false
                for _ in 0..<5 {
                    let apiPage = damoangApiPage + 1
                    guard let apiPosts = await ForumService.shared.fetchDamoangPosts(boardSlug: slug, page: apiPage) else {
                        if !fetchedNewPosts {
                            try await loadMoreHTMLPage()
                        }
                        break
                    }
                    damoangApiPage = apiPage
                    let knownIDs = Set(posts.map { $0.id })
                    let newPosts = apiPosts.filter { !knownIDs.contains($0.id) }
                    if !newPosts.isEmpty {
                        posts.append(contentsOf: newPosts)
                        fetchedNewPosts = true
                        Task { await enrichMemos(boardSlug: slug, apiPage: apiPage) }
                    }
                    if apiPosts.count < 30 {
                        hasMore = false
                        break
                    }
                    if fetchedNewPosts { break }
                }
            } else {
                try await loadMoreHTMLPage()
            }
        } catch {
            loadMoreError = String(localized: "다음 페이지를 불러오지 못했습니다.")
        }
        isLoadingMore = false
    }

    /// HTML page path (every site except Damoang's API, and Damoang
    /// when the API call fails): fetch page `page + 1` via pageURL,
    /// append its posts, advance `page` only when at least one new
    /// post was appended, and end the scroll when a page yields no
    /// new posts.
    @MainActor
    private func loadMoreHTMLPage() async throws {
        let nextPage = page + 1
        let nextPageURL = ForumService.shared.pageURL(for: forum.url, page: nextPage, config: forum.siteConfig)
        let html = try await ForumService.shared.fetchHTML(urlString: nextPageURL)
        let fetched = ForumService.shared.extractPosts(
            forumURL: nextPageURL, html: html,
            ownLabels: ForumService.shared.ownBoardLabels(for: forum),
            config: forum.siteConfig,
            page: nextPage, boardName: forum.name, boardURL: forum.url
        )
        let knownIDs = Set(posts.map { $0.id })
        let newPosts = fetched.filter { !knownIDs.contains($0.id) }
        if newPosts.isEmpty {
            hasMore = false
        } else {
            posts.append(contentsOf: newPosts)
            page += 1
            Task { await enrichPageOneWithDamoangAPI() }
        }
    }

    /// Next page for a v2 script config: the script's fetchURL
    /// chooses where page N comes from (null = no more pages),
    /// its posts() parses the response. A page that only
    /// duplicates rows already shown (e.g. an API page 1 fetched
    /// after a shorter HTML page 1) advances and retries, up to
    /// a few pages per load-more, instead of ending the scroll.
    @MainActor
    private func loadMoreScriptPage() async throws {
        for _ in 0..<3 {
            let nextPage = page + 1
            let fetchURL: String
            switch ForumService.shared.scriptFetchTarget(
                config: forum.siteConfig, boardURL: forum.url,
                page: nextPage, boardName: forum.name) {
            case .url(let url):
                fetchURL = url
            case .noMorePages:
                hasMore = false
                return
            case .useDefault:
                // No fetchURL: normal page-URL path.
                try await loadMoreHTMLPage()
                return
            }
            let html = try await ForumService.shared.fetchHTML(urlString: fetchURL)
            let fetched = ForumService.shared.extractPosts(
                forumURL: fetchURL, html: html,
                ownLabels: ForumService.shared.ownBoardLabels(for: forum),
                config: forum.siteConfig,
                page: nextPage, boardName: forum.name, boardURL: forum.url
            )
            page = nextPage
            if fetched.isEmpty {
                hasMore = false
                return
            }
            let knownIDs = Set(posts.map { $0.id })
            let newPosts = fetched.filter { !knownIDs.contains($0.id) }
            if !newPosts.isEmpty {
                posts.append(contentsOf: newPosts)
                return
            }
            // All duplicates: try the following page.
        }
    }

    private func postRow(_ post: Post) -> some View {
        PostRowView(post: post,
                    showViews: theme.showPostViews ?? showViews,
                    showLikes: theme.showPostLikes ?? showLikes,
                    showComments: theme.showPostComments ?? showComments,
                    showAvatar: theme.showPostAvatar ?? showAvatar,
                    showAuthor: theme.showPostAuthor ?? showAuthor,
                    showDate: theme.showPostDate ?? showDate)
    }
}

/// One post-list row (avatar, title, meta line), shared by the
/// board post list and the site-config import preview so the
/// preview shows exactly what applying the config would list.
struct PostRowView: View {
    let post: Post
    var showViews = true
    var showLikes = true
    var showComments = true
    var showAvatar = true
    var showAuthor = true
    var showDate = true
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var alignment: VerticalAlignment {
        theme.rowAlignment == "center" ? .center : .top
    }

    var body: some View {
        HStack(alignment: alignment, spacing: theme.widgetSpacing) {
            if showAvatar, theme.avatarPosition != "trailing" {
                avatar(for: post)
            }
            content
            if showAvatar, theme.avatarPosition == "trailing" {
                avatar(for: post)
            }
        }
        .padding(.vertical, theme.rowVerticalPadding == nil ? 4 : 0)
    }

    @ViewBuilder
    private var content: some View {
        switch theme.postLayout {
        case "oneLine":
            HStack(alignment: .firstTextBaseline,
                   spacing: theme.widgetSpacing) {
                titleLine(lineLimit: 1)
                Spacer(minLength: 8)
                metaLine(for: post)
            }
        case "metaAbove":
            VStack(alignment: .leading, spacing: 4) {
                metaLine(for: post)
                titleLine(lineLimit: theme.titleLineLimit ?? 2)
            }
        case "metaTrailing":
            HStack(alignment: alignment,
                   spacing: theme.widgetSpacing) {
                titleLine(lineLimit: theme.titleLineLimit ?? 2)
                Spacer(minLength: 8)
                metaColumn(for: post)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                titleLine(lineLimit: theme.titleLineLimit ?? 2)
                metaLine(for: post)
            }
        }
    }

    private func titleLine(lineLimit: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if post.isNotice,
               theme.noticeBadgePosition == nil
                || theme.noticeBadgePosition == "beforeTitle" {
                noticeBadge
            }
            Text(post.title)
                .themedText("title", base: theme.titleBaseStyle,
                            baseWeight: .semibold)
                .lineLimit(lineLimit)
            if post.isNotice,
               theme.noticeBadgePosition == "afterTitle" {
                noticeBadge
            }
            if post.isNotice,
               theme.noticeBadgePosition == "trailing" {
                Spacer(minLength: 8)
                noticeBadge
            }
        }
    }

    @ViewBuilder
    private var noticeBadge: some View {
        let color = theme.badgeColor ?? theme.accent ?? Color.secondary
        switch theme.badgeStyle {
        case "plain":
            Text("공지")
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
        case "rounded":
            Text("공지")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(color.opacity(0.15))
                .foregroundStyle(color)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        default:
            Text("공지")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(color.opacity(0.15))
                .foregroundStyle(
                    theme.badgeColor == nil && theme.accent == nil
                        ? Color.secondary : color)
                .clipShape(Capsule())
        }
    }

    /// Avatar: site image or initials, sized/shaped by theme.
    private func avatar(for post: Post) -> some View {
        let size = CGFloat(theme.avatarSize ?? 36)
        let initial = post.author?.first.map(String.init) ?? "?"
        return Group {
            if let avatarURL = post.avatarURL,
               let url = URL(string: avatarURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        initialsShape(initial: initial,
                                      author: post.author, size: size)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(avatarClipShape)
            } else {
                initialsShape(initial: initial,
                              author: post.author, size: size)
            }
        }
        .accessibilityHidden(true)
    }

    private var avatarClipShape: AnyShape {
        switch theme.avatarShape {
        case "rounded":
            return AnyShape(RoundedRectangle(
                cornerRadius: theme.cornerRadius, style: .continuous))
        case "square":
            return AnyShape(Rectangle())
        default:
            return AnyShape(Circle())
        }
    }

    private func initialsShape(initial: String, author: String?,
                               size: CGFloat) -> some View {
        ZStack {
            avatarClipShape
                .fill(avatarColor(for: author))
                .frame(width: size, height: size)
            Text(initial)
                .font(.system(size: size * 0.42, design: theme.design))
                .fontWeight(.bold)
                .foregroundStyle(.white)
        }
    }

    private static let avatarPalette: [Color] = [
        .blue, .green, .orange, .purple, .pink, .teal, .indigo, .brown,
    ]

    private func avatarColor(for author: String?) -> Color {
        guard let author, !author.isEmpty else { return .gray }
        let hash = author.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let index = ((hash % Self.avatarPalette.count)
                     + Self.avatarPalette.count) % Self.avatarPalette.count
        return Self.avatarPalette[index]
    }

    private struct MetaItem {
        let kind: String
        let icon: String?
        let label: String?
        let text: String
    }

    /// Meta widgets in theme order; each only when the site
    /// provided it and its toggle is on. No invented values.
    private func metaItems(for post: Post) -> [MetaItem] {
        var byKind: [String: MetaItem] = [:]
        if showAuthor, let author = post.author, !author.isEmpty {
            byKind["author"] = MetaItem(kind: "author", icon: nil,
                                        label: nil, text: author)
        }
        if let memo = post.memo, !memo.isEmpty {
            byKind["memo"] = MetaItem(kind: "memo", icon: "note.text",
                                      label: "메모", text: memo)
        }
        if showDate, let date = post.dateText, !date.isEmpty {
            byKind["date"] = MetaItem(kind: "date", icon: nil,
                                      label: nil, text: date)
        }
        if showViews, let views = post.viewsText, !views.isEmpty {
            byKind["views"] = MetaItem(kind: "views", icon: "eye",
                                       label: "조회", text: views)
        }
        if showLikes, let likes = post.likes {
            byKind["likes"] = MetaItem(kind: "likes", icon: "heart",
                                       label: "공감", text: "\(likes)")
        }
        if showComments, let comments = post.commentCount {
            byKind["comments"] = MetaItem(kind: "comments",
                                          icon: "message",
                                          label: "댓글",
                                          text: "\(comments)")
        }
        return theme.metaOrder.compactMap { byKind[$0] }
            .filter { !theme.isTextHidden(
                metaElement(for: $0.kind)) }
    }

    @ViewBuilder
    private func metaWidget(_ item: MetaItem) -> some View {
        // Explicit Image + Text, never Label: a Label in a List
        // row renders icon-only on iOS, dropping the count.
        // The icon is decorative; VoiceOver hears the named
        // count (조회/공감/댓글/메모 + value) as one element.
        HStack(spacing: 2) {
            switch theme.metaIconStyle {
            case "text":
                if let label = item.label {
                    Text(LocalizedStringKey(label))
                        .accessibilityHidden(true)
                }
            case "none":
                EmptyView()
            default:
                if let icon = item.icon {
                    Image(systemName: icon)
                        .accessibilityHidden(true)
                }
            }
            Text(item.text)
                .accessibilityHidden(item.label != nil)
        }
        .themedText(metaElement(for: item.kind),
                    base: theme.metaBaseStyle)
        .lineLimit(item.kind == "author" || item.kind == "memo" ? 2 : 1)
        .truncationMode(.tail)
        // Counts stay whole; author/memo/date may shrink/wrap
        // instead of pushing the counts off the row.
        .fixedSize(horizontal: ["views", "likes", "comments"].contains(item.kind),
                   vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.label.map {
            "\(NSLocalizedString($0, comment: "Post meta")) \(item.text)"
        } ?? item.text))
    }

    /// Meta line: one line at regular sizes; at accessibility
    /// sizes it wraps into a stack so the author and counts
    /// are not truncated to nothing.
    @ViewBuilder
    private func metaLine(for post: Post) -> some View {
        let items = metaItems(for: post)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(items, id: \.kind) { item in
                    metaWidget(item)
                }
            }
            .font(theme.metaFont)
            .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 6) {
                ForEach(items.indices, id: \.self) { index in
                    if index > 0, let separator = metaSeparatorText {
                        Text(separator)
                            .themedText("meta", base: theme.metaBaseStyle)
                            .accessibilityHidden(true)
                    }
                    metaWidget(items[index])
                }
            }
            .lineLimit(1)
            .font(theme.metaFont)
            .foregroundStyle(.secondary)
        }
    }

    private func metaColumn(for post: Post) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            ForEach(metaItems(for: post), id: \.kind) { item in
                metaWidget(item)
            }
        }
        .font(theme.metaFont)
        .foregroundStyle(.secondary)
    }

    /// Text element for a meta widget kind: author/date keep
    /// their own, counts share "count", memo is general meta.
    private func metaElement(for kind: String) -> String {
        switch kind {
        case "author": return "author"
        case "date": return "date"
        case "views", "likes", "comments": return "count"
        default: return "meta"
        }
    }

    private var metaSeparatorText: String? {
        switch theme.metaSeparator {
        case "dot": return "·"
        case "bar": return "|"
        default: return nil
        }
    }
}

#if DEBUG
/// Sample rows for the preview below — one per shape the parsers
/// produce, so the row layout (single-line meta, counts next to
/// icons, author truncation, notice badge) can be checked in Xcode
/// without navigating a Simulator. Offline: no avatar URLs.
private extension Post {
    static let previewSamples: [Post] = [
        // Notice row (Clien /annonce/ shape): badge + author + date.
        Post(title: "클리앙 공식 앱 출시 안내 -1.2.0 업데이트",
             url: "https://www.clien.net/service/board/annonce/1",
             commentCount: nil, author: "운영자", dateText: "09-30",
             isNotice: true),
        // Clien mobile row, every field present.
        Post(title: "이탈표 8표에 지도부 '당혹'‥'후폭풍 우려' 내부 목소리도",
             url: "https://www.clien.net/service/board/park/2",
             commentCount: 5, author: "루다나리에", dateText: "15:25",
             viewsText: "609", likes: 1),
        // Clien row with no likes/comments shown by the site.
        Post(title: "된장의 제조법에 대해서 얼마전에 알게 됐어요",
             url: "https://www.clien.net/service/board/park/3",
             commentCount: nil, author: "무엇이라도", dateText: "15:26",
             viewsText: "230"),
        // Damoang row: compact view count from the site's HTML.
        Post(title: "앤트로픽, 업무용 AI '클로드 듀엣' 한국 출시",
             url: "https://www.damoang.net/new/4",
             commentCount: 2, author: "아름다운별", dateText: "10:20",
             viewsText: "1.6k", likes: 4),
        // Long title (two lines) + long author (must truncate, and the
        // date/counts must stay whole on the single meta line).
        Post(title: "메타 '뮤즈', 한국 출시…지마켓·11번가·무신사 등 연동, 개인 에이전트 경쟁 본격화",
             url: "https://www.damoang.net/new/5",
             commentCount: 9, author: "아주긴닉네임을가진사용자입니다",
             dateText: "12.10", viewsText: "2.9k", likes: 5),
        // Damoang API row (infinite scroll): author/date/views only.
        Post(title: "피클의 장점",
             url: "https://www.damoang.net/free/6",
             commentCount: nil, author: "누군가", dateText: "12.11 14:47",
             viewsText: "218"),
        // No meta at all: title only, "?" avatar.
        Post(title: "메타 정보가 없는 글 제목 예시",
             url: "https://www.damoang.net/free/7",
             commentCount: nil),
    ]
}

#Preview {
    NavigationStack {
        PostListView(
            forum: Forum(name: "모두의공원",
                         url: "https://www.clien.net/service/board/park",
                         communityName: "클리앙"),
            previewPosts: Post.previewSamples
        )
    }
}
#endif

// MARK: - Skeleton placeholders
//
// Shown while a forum/post list loads, in place of a spinner: grey
// shapes mimicking the real rows, gently pulsing. Purely visual —
// no data, no interaction.

private struct SkeletonPulse: ViewModifier {
    @State private var dimmed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 0.75 : (dimmed ? 0.45 : 0.9))
            .animation(reduceMotion
                       ? nil
                       : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                       value: dimmed)
            .onAppear { if !reduceMotion { dimmed = true } }
    }
}

private struct SkeletonBar: View {
    var width: CGFloat
    var height: CGFloat = 13
    var body: some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(Color.secondary.opacity(0.28))
            .frame(width: width, height: height)
    }
}

struct PostSkeletonList: View {
    // Varied title widths so rows don't look stamped out.
    private let titleWidths: [CGFloat] = [230, 180, 255, 150, 210, 240, 170, 225]
    var body: some View {
        List {
            ForEach(titleWidths.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(Color.secondary.opacity(0.28))
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBar(width: titleWidths[i], height: 15)
                        SkeletonBar(width: 130, height: 11)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .modifier(SkeletonPulse())
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("글 목록을 불러오는 중")
    }
}

struct ForumSkeletonList: View {
    private let nameWidths: [CGFloat] = [90, 130, 75, 110, 95, 140, 80, 105]
    var body: some View {
        List {
            Section {
                ForEach(nameWidths.indices, id: \.self) { i in
                    HStack {
                        SkeletonBar(width: nameWidths[i], height: 15)
                        Spacer()
                    }
                    .padding(.vertical, 5)
                    .listRowSeparator(.hidden)
                }
            } header: {
                SkeletonBar(width: 60, height: 12)
            }
        }
        .modifier(SkeletonPulse())
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("게시판을 불러오는 중")
    }
}

/// Post-list display toggles in a half sheet over the live
/// post list. Same AppStorage keys the list reads; a
/// theme-specified axis shows its effective value and is
/// disabled here.
struct PostListCustomizationSheet: View {
    let urlString: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("postList.hideNotices") private var hideNotices = false
    @AppStorage("postList.showViews") private var showViews = true
    @AppStorage("postList.showLikes") private var showLikes = true
    @AppStorage("postList.showComments") private var showComments = true
    @AppStorage("postList.showAvatar") private var showAvatar = true
    @AppStorage("postList.showAuthor") private var showAuthor = true
    @AppStorage("postList.showDate") private var showDate = true
    @AppStorage(ListDisplaySettings.showChevronKey)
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
                                     elements: ["title"]),
                     TextWidgetGroup(
                        title: "메타",
                        elements: ["meta", "author",
                                   "date", "count"])],
            reorderDisabledGroups:
                theme.postMetaOrder != nil ? ["메타"] : []) {
                Section("글 목록") {
                    Toggle("공지 숨기기", isOn: Binding(
                        get: { theme.hideNotices ?? hideNotices },
                        set: { hideNotices = $0 }))
                        .disabled(theme.hideNotices != nil)
                    Toggle("아바타 표시", isOn: Binding(
                        get: { theme.showPostAvatar ?? showAvatar },
                        set: { showAvatar = $0 }))
                        .disabled(theme.showPostAvatar != nil)
                    Toggle("작성자 표시", isOn: Binding(
                        get: { theme.showPostAuthor ?? showAuthor },
                        set: { showAuthor = $0 }))
                        .disabled(theme.showPostAuthor != nil)
                    Toggle("날짜 표시", isOn: Binding(
                        get: { theme.showPostDate ?? showDate },
                        set: { showDate = $0 }))
                        .disabled(theme.showPostDate != nil)
                    Toggle("조회수", isOn: Binding(
                        get: { theme.showPostViews ?? showViews },
                        set: { showViews = $0 }))
                        .disabled(theme.showPostViews != nil)
                    Toggle("공감수", isOn: Binding(
                        get: { theme.showPostLikes ?? showLikes },
                        set: { showLikes = $0 }))
                        .disabled(theme.showPostLikes != nil)
                    Toggle("댓글수", isOn: Binding(
                        get: { theme.showPostComments ?? showComments },
                        set: { showComments = $0 }))
                        .disabled(theme.showPostComments != nil)
                    Toggle("목록 꺾쇠 표시", isOn: Binding(
                        get: { theme.showListChevron ?? showChevron },
                        set: { showChevron = $0 }))
                        .disabled(theme.showListChevron != nil)
                }
        }
    }
}
