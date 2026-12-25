import SwiftUI
import WebKit
#if os(iOS)
import SafariServices
#elseif os(macOS)
import AppKit
#endif

/// A link tapped in a post view, pushed onto the navigation stack:
/// another post (reader mode) or a same-site page (plain web view).
private struct PushedLink: Identifiable, Hashable {
    let url: URL
    let readerMode: Bool
    var id: String { url.absoluteString + (readerMode ? "#reader" : "#web") }
}

private struct SafariLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

#if os(iOS)
/// External link from a post view, shown in a Safari sheet.
private struct SafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
#endif

/// Push destination + Safari sheet for links tapped in a post view.
/// A separate modifier so the view body stays type-checkable in
/// preview builds (the inline chain timed out the type checker).
private struct LinkRoutingModifier: ViewModifier {
    @Binding var pushedLink: PushedLink?
    @Binding var safariLink: SafariLink?

    private var isPushed: Binding<Bool> {
        Binding(get: { pushedLink != nil },
                set: { if !$0 { pushedLink = nil } })
    }

    func body(content: Content) -> some View {
        content
            // isPresented, not item: — the item variant did not push
            // from a view already pushed by NavigationLink (macOS
            // test: content swapped in place, back went to the list).
            .navigationDestination(isPresented: isPushed) {
                if let link = pushedLink {
                    CommunityWebView(title: link.readerMode ? String(localized: "글") : (link.url.host ?? ""),
                                     urlString: link.url.absoluteString,
                                     readerMode: link.readerMode,
                                     recordHistory: link.readerMode)
                }
            }
            #if os(iOS)
            .sheet(item: $safariLink) { (link: SafariLink) -> SafariSheet in
                SafariSheet(url: link.url)
            }
            #endif
    }
}

/// Recoverable web-load state shown over the (otherwise
/// blank) web view: a hard failure, or a load still running
/// after the slow-loading threshold.
private struct WebLoadStateOverlay: View {
    let message: String
    let isFailure: Bool
    let onRetry: () -> Void
    let onOpenInBrowser: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: isFailure
                  ? "exclamationmark.triangle" : "hourglass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(isFailure
                 ? LocalizedStringKey("페이지를 불러오지 못했습니다")
                 : LocalizedStringKey("페이지가 아직 불러와지고 있습니다"))
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(LocalizedStringKey(message))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            HStack(spacing: 12) {
                Button(action: onRetry) {
                    Label("다시 시도", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
                .themedProminentButtonStyle()
                Button(action: onOpenInBrowser) {
                    Label("Safari에서 열기", systemImage: "safari")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(maxWidth: 420)
        .background(.regularMaterial,
                    in: RoundedRectangle(cornerRadius: 16))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(iOS)
        .background(Color(uiColor: .systemBackground).opacity(0.72))
        #else
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.72))
        #endif
    }
}

struct CommunityWebView: View {
    let titleText: String
    let urlString: String
    let community: Community?
    /// Post pages only: shows the share button in the bottom bar.
    let readerMode: Bool
    /// Record this post in visited/history once its title loads —
    /// set for posts reached by tapping a link inside another post
    /// (posts opened from a list are recorded by the list itself).
    let recordHistory: Bool
    @EnvironmentObject private var store: CommunityStore
    @StateObject private var model: WebViewModel
    @State private var pendingImport: SiteConfig?
    @State private var importError: String?
    @State private var pushedLink: PushedLink?
    @State private var safariLink: SafariLink?
    @State private var didRecordHistory = false
    @State private var showAskAI = false
    @State private var showCustomization = false
    @State private var showCompare = false
    @State private var showImageText = false
    @AppStorage(AIFeatureSettings.enabledKey)
    private var aiEnabled = true
    // Same keys as the Settings tab's reader-mode section, so
    // adjusting here and there stays in sync. WebViewModel
    // observes UserDefaults changes and re-applies the CSS to
    // the open post immediately.
    @AppStorage(ReaderFontSettings.fontKey)
    private var readerFont = "site"
    @AppStorage(ReaderFontSettings.sizeKey)
    private var readerFontSize = 0.0
    @AppStorage(ReaderFontSettings.lineHeightKey)
    private var readerLineHeight = 0.0

    /// Existing entry point: a whole community's main page.
    init(community: Community) {
        self.community = community
        self.readerMode = false
        self.recordHistory = false
        self.titleText = community.name
        self.urlString = community.url
        let url = URL(string: community.url) ?? URL(fileURLWithPath: "/")
        _model = StateObject(wrappedValue: WebViewModel(url: url))
    }

    /// Forum / post pages: a plain title + URL, no Community needed.
    /// readerMode is for post pages: hide site chrome, keep the post.
    init(title: String, urlString: String, readerMode: Bool = false,
         recordHistory: Bool = false, readerHideSelectors: [String] = []) {
        self.community = nil
        self.readerMode = readerMode
        self.recordHistory = recordHistory
        self.titleText = title
        // Canonicalize board/post URLs whose extracted shape 404s
        // as-is (뽐뿌 /new/view.php, 오늘의유머 www//board/ forms) —
        // this also repairs history entries recorded before the fix.
        self.urlString = ForumService.canonicalURLString(urlString)
        let url = URL(string: self.urlString) ?? URL(fileURLWithPath: "/")
        _model = StateObject(wrappedValue: WebViewModel(url: url, readerMode: readerMode, readerHideSelectors: readerHideSelectors))
    }

    var body: some View {
        content
            .themedScreen("postView")
            .siteTheme(urlString: urlString)
            .modifier(LinkRoutingModifier(pushedLink: $pushedLink,
                                          safariLink: $safariLink))
            .onAppear { wireLinkRouting() }
            .onChange(of: model.pageTitle) { _, _ in recordHistoryIfNeeded() }
    }

    private func wireLinkRouting() {
        model.onOpenLink = { destination in
            switch destination {
            case .post(let url):
                pushedLink = PushedLink(url: url, readerMode: true)
            case .webPage(let url):
                pushedLink = PushedLink(url: url, readerMode: false)
            case .external(let url):
                openExternal(url)
            case .importConfig(let url):
                handleImportLink(url)
            }
        }
    }

    private var content: some View {
        // Progress overlays the web view (see CompareWebSheet):
        // no mid-load resize from inserting/removing it.
        ZStack(alignment: .top) {
            ZStack {
                WebView(model: model)
                // Cover the web view until first load finishes:
                // cold-start WebKit paints white before the page.
                // Fade out so the reveal isn't a hard cut.
                #if os(iOS)
                Color(uiColor: .systemBackground)
                    .opacity(model.hasLoaded ? 0 : 1)
                    .animation(.easeOut(duration: 0.25), value: model.hasLoaded)
                    .allowsHitTesting(false)
                #else
                Color(nsColor: .windowBackgroundColor)
                    .opacity(model.hasLoaded ? 0 : 1)
                    .animation(.easeOut(duration: 0.25), value: model.hasLoaded)
                    .allowsHitTesting(false)
                #endif
            }
            if model.isLoading {
                ProgressView().progressViewStyle(.linear)
            }
            if let loadError = model.loadError {
                WebLoadStateOverlay(
                    message: loadError, isFailure: true,
                    onRetry: { model.reload() },
                    onOpenInBrowser: { openInBrowser() })
            } else if model.isSlowLoading && !model.hasLoaded {
                WebLoadStateOverlay(
                    message: String(localized: "네트워크가 느리거나 사이트 응답이 없습니다. 계속 기다리거나 다시 시도해 주세요."),
                    isFailure: false,
                    onRetry: { model.reload() },
                    onOpenInBrowser: { openInBrowser() })
            }
        }
        .navigationTitle(model.pageTitle.isEmpty ? titleText : model.pageTitle)
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .inlineTitleDisplayMode()
        .sheet(isPresented: $showCustomization) {
            PostViewCustomizationSheet(
                urlString: urlString,
                readerEnabled: Binding(
                    get: { model.readerEnabled },
                    set: { model.setReaderEnabled($0) }))
                .customizationHalfSheet()
        }
        .sheet(isPresented: $showCompare) {
            CompareWebSheet(
                title: shareTitle,
                urlString: model.currentURL.absoluteString,
                nativeSummary: String(localized: "Reader 모드 글 보기"))
                .themedSheet()
        }
        .sheet(isPresented: $showImageText) {
            ImageTextSheet(
                extract: { await model.extractPostImageOCR() })
        }
        .sheet(isPresented: $showAskAI) {
            AskAISheet(postTitle: shareTitle, postURL: model.currentURL,
                       extractBody: { await model.extractPostText() },
                       extractImages: { await model.extractPostImages() })
                .themedSheet()
        }
        .sheet(item: $pendingImport) { config in
            SiteConfigImportView(config: config)
                .environmentObject(store)
        }
        .alert("설정을 가져오지 못했습니다", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("확인", role: .cancel) { importError = nil }
        } message: {
            Text(LocalizedStringKey(importError ?? ""))
        }
        #if os(iOS)
        .toolbar {
            // iOS: navigation controls in the bottom bar, as before.
            ToolbarItemGroup(placement: .bottomBar) { navigationButtons }
        }
        #else
        .toolbar {
            // macOS: no .bottomBar placement; default toolbar placement.
            ToolbarItemGroup { navigationButtons }
        }
        #endif
    }

    /// commuse://import link tapped inside the web view: same
    /// parse → validate → preview path as the clipboard/file/
    /// deep-link entry points in ContentView. Nothing applies
    /// until the user confirms in the preview.
    private func handleImportLink(_ url: URL) {
        // Bundle / theme links tapped in a post preview on
        // the running app, like the deep-link entry points.
        if url.host == "bundle" || url.host == "sitepack"
            || url.host == "skinpack" {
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
            return
        }
        if url.host == "theme" {
            if let theme = ThemeDeepLink.parse(url.absoluteString) {
                ThemeStore.beginPreview(theme)
            } else {
                importError = String(localized: "테마 링크를 해독할 수 없습니다.")
            }
            return
        }
        do {
            let config = try SiteConfigDeepLink.parse(url.absoluteString)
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

    /// External link: Safari view controller sheet on iOS (web URLs
    /// only — tel:/mailto:/app schemes go to their handler app),
    /// default browser on macOS.
    private func openExternal(_ url: URL) {
        #if os(iOS)
        if url.scheme == "http" || url.scheme == "https" {
            safariLink = SafariLink(url: url)
        } else {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        _ = NSWorkspace.shared.open(url)
        #endif
    }

    private static let boardNames: [String: String] = [
        "free": "자유게시판", "qa": "질문과 답변", "new": "새로운 소식",
        "economy": "알뜰구매", "lecture": "강좌/팁", "tutorial": "사용기",
        "giving": "나눔", "gallery": "갤러리", "car": "굴러간당",
        "stock": "주식한당", "ai": "AI당",
    ]

    /// A post reached from a link inside another post joins visited
    /// + history like one opened from the list, once its real title
    /// is known. Forum name is the board slug's known name, else
    /// the slug itself — never invented beyond that.
    private func recordHistoryIfNeeded() {
        guard recordHistory, !didRecordHistory, !model.pageTitle.isEmpty else { return }
        didRecordHistory = true
        var visited = Set(UserDefaults.standard.stringArray(forKey: "postList.visited") ?? [])
        visited.insert(urlString)
        UserDefaults.standard.set(Array(visited), forKey: "postList.visited")
        let url = URL(string: urlString)
        let slug = url?.path.split(separator: "/").first.map(String.init) ?? ""
        var history = HistoryEntry.load()
        history.removeAll { $0.url == urlString }
        history.insert(HistoryEntry(
            title: model.pageTitle, url: urlString,
            community: WebViewModel.isDamoangHost(url?.host) ? "다모앙" : nil,
            forum: Self.boardNames[slug] ?? slug, visitedAt: Date()), at: 0)
        HistoryEntry.save(history)
    }

    @ViewBuilder
    private var navigationButtons: some View {
        Button(action: { model.goBack() }) { Image(systemName: "chevron.left") }
            .disabled(!model.canGoBack)
            .accessibilityLabel("뒤로")
        Button(action: { model.goForward() }) { Image(systemName: "chevron.right") }
            .disabled(!model.canGoForward)
            .accessibilityLabel("앞으로")
        Spacer()
        if !readerMode {
            Button(action: { model.reload() }) { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("새로고침")
        }
        if readerMode {
            Button(action: { model.setReaderEnabled(!model.readerEnabled) }) {
                Image(systemName: model.readerEnabled
                      ? "text.book.closed.fill" : "text.book.closed")
                    .foregroundStyle(model.readerEnabled ? Color.accentColor : Color.secondary)
            }
            .accessibilityLabel("Reader 모드")
            .accessibilityValue(Text(LocalizedStringKey(model.readerEnabled ? "켜짐" : "꺼짐")))
            if aiEnabled {
                Button(action: { showAskAI = true }) {
                    Image(systemName: "sparkles")
                }
                .accessibilityLabel("AI에게 묻기")
            }
            // Share + Safari live in an explicit menu, not as
            // trailing toolbar items: with seven items the system
            // collapsed them into its own overflow (…) button,
            // which did not present anything when tapped
            // (simulator + phone, iOS 27). An explicit Menu is
            // the dots button and opens reliably. Reload moved
            // into the menu for the same reason: back / forward /
            // spacer / reload / reader / sparkles / menu was
            // seven items again and the sparkles button folded
            // away on the phone (it stayed visible on the wider
            // simulator). Ask AI is duplicated in the menu so it
            // stays reachable even if a narrow width or large
            // Dynamic Type folds the bar again.
            Menu {
                if aiEnabled {
                    Button { showAskAI = true } label: {
                        Label("AI에게 묻기", systemImage: "sparkles")
                    }
                }
                Button { model.reload() } label: {
                    Label("새로고침", systemImage: "arrow.clockwise")
                }
                Button { showCompare = true } label: {
                    Label("웹 원본과 비교", systemImage: "rectangle.split.1x2")
                }
                Button { showImageText = true } label: {
                    Label("이미지 텍스트 읽기",
                          systemImage: "text.viewfinder")
                }
                Button { showCustomization = true } label: {
                    Label("글 보기 커스터마이징",
                          systemImage: "slider.horizontal.3")
                }
                // Quick reader typography, same values as
                // Settings → 리더 모드, split into one submenu
                // per axis (size / spacing / family) so the
                // long size list does not flatten into this
                // menu. Checkmark buttons, not Pickers: a
                // Picker inside a Menu adds its own submenu
                // level. Changes apply to the open post right
                // away (defaults observer).
                Menu {
                    ForEach(ReaderFontSettings.sizeOptions,
                            id: \.value) { option in
                        Button(action: { readerFontSize = option.value }) {
                            if readerFontSize == option.value {
                                Label(LocalizedStringKey(option.label), systemImage: "checkmark")
                            } else {
                                Text(LocalizedStringKey(option.label))
                            }
                        }
                    }
                } label: {
                    Label("글자 크기 (최소)", systemImage: "textformat.size")
                }
                Menu {
                    Button(action: { readerLineHeight = 0.0 }) {
                        if readerLineHeight == 0.0 {
                            Label("사이트 기본", systemImage: "checkmark")
                        } else {
                            Text("사이트 기본")
                        }
                    }
                    ForEach([1.4, 1.6, 1.8, 2.0],
                            id: \.self) { height in
                        Button(action: { readerLineHeight = height }) {
                            if readerLineHeight == height {
                                Label(String(format: "%.1f", height),
                                      systemImage: "checkmark")
                            } else {
                                Text(String(format: "%.1f", height))
                            }
                        }
                    }
                } label: {
                    Label("줄간격",
                          systemImage: "arrow.up.and.down.text.horizontal")
                }
                Menu {
                    ForEach(ReaderFontSettings.fonts,
                            id: \.raw) { font in
                        Button(action: { readerFont = font.raw }) {
                            if readerFont == font.raw {
                                Label(LocalizedStringKey(font.label), systemImage: "checkmark")
                            } else {
                                Text(LocalizedStringKey(font.label))
                            }
                        }
                    }
                } label: {
                    Label("글꼴", systemImage: "textformat")
                }
                ShareLink(item: model.currentURL,
                          subject: Text(shareTitle),
                          message: Text(shareTitle)) {
                    Label("공유", systemImage: "square.and.arrow.up")
                }
                Button(action: { openInBrowser() }) {
                    Label("Safari에서 열기", systemImage: "safari")
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("더 보기")
        } else {
            Button(action: { openInBrowser() }) { Image(systemName: "safari") }
                .accessibilityLabel("Safari에서 열기")
        }
    }

    /// Post title for the share sheet: the loaded page's title once
    /// known (it follows in-web-view navigation), else the title the
    /// list handed us.
    private var shareTitle: String {
        model.pageTitle.isEmpty ? titleText : model.pageTitle
    }

    private func openInBrowser() {
        // The page actually on screen (in-web navigation,
        // redirects, SPA routes), not the original URL.
        let u = model.currentURL
        #if os(iOS)
        UIApplication.shared.open(u)
        #elseif os(macOS)
        _ = NSWorkspace.shared.open(u)
        #endif
    }
}


/// "Ask AI" sheet for the current post: a question (typed or a
/// preset chip) plus the post title, URL, and — by default —
/// the post body text extracted from the loaded web view,
/// sent to the AI provider the user picks — the same
/// share-based providers as site analysis (Muse via the share
/// sheet, subscription apps via share / copy-and-open,
/// ChatGPT / Gemini web in an embedded web view with the
/// composer filled, never auto-sent). The body rides along
/// because the receiving AI often cannot fetch the post URL
/// itself (no browsing, or the site blocks its datacenter
/// IP); the toggle drops it for users who would rather send
/// only the link. In-process providers (Apple Intelligence,
/// PCC, API keys) are not offered here: they would need an
/// answer view, which this sheet is not.
private struct AskAISheet: View {
    let postTitle: String
    let postURL: URL
    /// Extracts visible post text from the live web view;
    /// nil falls back to title + URL only.
    let extractBody: () async -> String?
    /// Body images + OCR text, for capture-series posts.
    let extractImages: () async -> (images: [Data], ocr: String)
    @State private var question = ""
    @State private var bodyText: String? = nil
    @State private var extractingBody = false
    @State private var bodyExtractionAttempted = false
    @State private var bodyExtractionTask: Task<Void, Never>?
    @AppStorage("ai.askIncludeBody")
    private var includeBody = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @FocusState private var questionFocused: Bool
    @AppStorage(AIProviderVisibility.storageKey)
    private var hiddenProvidersRaw = ""
    /// Last provider picked here, remembered across posts.
    @AppStorage("ai.askProvider")
    private var providerRaw = SiteConfigAIProvider.Muse.rawValue
    @State private var aiWebFill: AIWebFill? = nil
    @State private var copied = false
    @State private var imageData: [Data] = []
    @State private var ocrText = ""
    @State private var extractingImages = false
    @State private var imageExtractionAttempted = false
    @State private var imageExtractionTask: Task<Void, Never>?
    @State private var showShare = false
    @AppStorage("ai.askIncludeImages")
    private var includeImages = true
    @AppStorage(AskAIPromptPresets.storageKey)
    private var presetsRaw = ""
    @State private var showPresetEditor = false

    /// User-customizable suggested prompts (Settings → AI,
    /// or the edit button beside the chips); the built-in
    /// defaults localize until the list is edited.
    private var presets: [String] {
        AskAIPromptPresets.presets(from: presetsRaw)
    }

    @ViewBuilder
    private var presetChips: some View {
        ForEach(Array(presets.enumerated()), id: \.offset) { _, preset in
            Button {
                // Never silently discard a typed question:
                // a chip fills an empty field, otherwise it
                // appends as a new line.
                let trimmed = question.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    question = preset
                } else if !trimmed.contains(preset) {
                    question = trimmed + "\n" + preset
                }
            } label: {
                Text(preset)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        Button {
            showPresetEditor = true
        } label: {
            Label("편집", systemImage: "pencil")
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().strokeBorder(
                    Color.secondary.opacity(0.4)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("제안 프롬프트 편집")
    }

    /// Share-based providers the user has not hidden in
    /// Settings; Muse as the fallback if all four are hidden
    /// (the visibility list only guarantees one of the full
    /// provider list stays visible).
    private var providers: [SiteConfigAIProvider] {
        let visible = AIProviderVisibility
            .visibleProviders(hiddenProvidersRaw)
            .filter(\.isShareBased)
        return visible.isEmpty ? [.Muse] : visible
    }

    private var provider: SiteConfigAIProvider {
        get {
            let picked = SiteConfigAIProvider(rawValue: providerRaw)
            return picked.flatMap { providers.contains($0) ? $0 : nil }
                ?? providers[0]
        }
        nonmutating set { providerRaw = newValue.rawValue }
    }

    /// Question + title + URL, plus the extracted body when
    /// included: the AI may not be able to open the URL, so
    /// the prompt tells it to answer from the text provided.
    /// An empty question falls back to a default ask so the
    /// sheet can be sent as-is.
    private var composedText: String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let ask = trimmed.isEmpty
            ? String(localized: "이 글에 대해 알려줘")
            : trimmed
        var text: String
        if includeBody, let bodyText, !bodyText.isEmpty {
            text = """
            \(ask)

            아래 글 본문을 근거로 답해줘. URL에 직접 접근하지 못할 수 있으니 본문을 우선해줘.

            제목: \(postTitle)
            URL: \(postURL.absoluteString)

            [글 본문]
            \(bodyText)
            """
        } else {
            text = "\(ask)\n\n\(postTitle)\n\(postURL.absoluteString)"
        }
        if includeImages, !imageData.isEmpty {
            // Share providers get the images attached; web
            // providers only get text, so OCR rides along and
            // the note says images exist either way.
            text += "\n\n[첨부 이미지 \(imageData.count)장 — 캡처 위주 글이면 이미지를 우선 봐줘]"
            if !ocrText.isEmpty {
                text += "\n\n\(ocrText)"
            }
        }
        return text
    }

    private var bodyStatusText: String {
        if !includeBody {
            return LanguageSettings.localized("본문 포함이 꺼져 있어 추출하지 않습니다.")
        }
        if extractingBody {
            return LanguageSettings.localized("글 본문 추출 중…")
        }
        if let bodyText {
            return LanguageSettings.localized("본문 %lld자 — AI가 URL에 접근하지 못해도 답할 수 있습니다.", bodyText.count)
        }
        if bodyExtractionAttempted {
            return LanguageSettings.localized("본문을 추출하지 못해 제목과 URL만 보냅니다.")
        }
        return LanguageSettings.localized("글 본문을 아직 추출하지 않았습니다.")
    }

    private func startBodyExtraction() {
        guard includeBody, !extractingBody else { return }
        extractingBody = true
        bodyExtractionTask?.cancel()
        bodyExtractionTask = Task { @MainActor in
            let text = await extractBody()
            guard !Task.isCancelled else { return }
            bodyText = text
            bodyExtractionAttempted = true
            extractingBody = false
            copied = false
        }
    }

    private func cancelBodyExtraction() {
        bodyExtractionTask?.cancel()
        bodyExtractionTask = nil
        extractingBody = false
    }

    private func startImageExtraction() {
        guard includeImages, !extractingImages else { return }
        extractingImages = true
        imageExtractionTask?.cancel()
        imageExtractionTask = Task { @MainActor in
            let result = await extractImages()
            guard !Task.isCancelled else { return }
            imageData = result.images
            ocrText = result.ocr
            imageExtractionAttempted = true
            extractingImages = false
            copied = false
        }
    }

    private func cancelImageExtraction() {
        imageExtractionTask?.cancel()
        imageExtractionTask = nil
        extractingImages = false
    }

    var body: some View {
        NavigationStack {
            // Scrollable: at large Dynamic Type the fixed VStack
            // overflowed the sheet, clipping the title/chips and
            // hiding the send button behind the keyboard.
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(postTitle)
                    .font(.headline)
                    .lineLimit(2)
                TextField("이 글에 대해 무엇을 물어볼까요?",
                          text: $question, axis: .vertical)
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                    .focused($questionFocused)
                // Wrap instead of horizontal scroll so chips are
                // never clipped at large text sizes.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { presetChips }
                    VStack(alignment: .leading, spacing: 8) { presetChips }
                }
                Toggle("글 본문 포함", isOn: $includeBody)
                HStack(spacing: 10) {
                    if extractingBody { ProgressView() }
                    Text(bodyStatusText)
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    if extractingBody {
                        Button("취소") { cancelBodyExtraction() }
                            .frame(minHeight: 44)
                    } else if includeBody, bodyText == nil {
                        Button(bodyExtractionAttempted
                               ? LocalizedStringKey("다시 시도")
                               : LocalizedStringKey("본문 추출")) {
                            startBodyExtraction()
                        }
                        .frame(minHeight: 44)
                    }
                }
                Toggle("본문 이미지 포함", isOn: $includeImages)
                if !includeImages {
                    Text("이미지 포함이 꺼져 있어 추출하지 않습니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if extractingImages {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("본문 이미지 추출 중…")
                            .font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button("취소") { cancelImageExtraction() }
                            .frame(minHeight: 44)
                    }
                } else if imageData.isEmpty {
                    HStack(spacing: 10) {
                        Text(imageExtractionAttempted
                             ? LocalizedStringKey("본문 이미지를 찾지 못했습니다.")
                             : LocalizedStringKey("본문 이미지를 아직 추출하지 않았습니다."))
                            .font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button(imageExtractionAttempted
                               ? LocalizedStringKey("다시 시도")
                               : LocalizedStringKey("이미지 추출")) {
                            startImageExtraction()
                        }
                        .frame(minHeight: 44)
                    }
                } else {
                    Text("이미지 \(imageData.count)장 첨부 — 캡처 위주 글도 AI가 볼 수 있습니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if includeImages {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(imageData.enumerated()),
                                        id: \.offset) { index, data in
                                    thumbnail(data, index: index)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Provider + send stay pinned above the keyboard.
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("AI 선택", selection: Binding(
                        get: { provider },
                        set: { provider = $0 })) {
                        ForEach(providers) { provider in
                            Text(LocalizedStringKey(provider.rawValue))
                                .tag(provider)
                        }
                    }
                    .themedPickerStyle()
                    .pickerStyle(.menu)
                    providerActions
                        .disabled((extractingBody && includeBody)
                                  || (extractingImages && includeImages))
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("AI에게 묻기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
            }
            .onAppear {
                questionFocused = true
                copied = false
                if includeBody, bodyText == nil,
                   !bodyExtractionAttempted {
                    startBodyExtraction()
                }
                if includeImages, imageData.isEmpty,
                   !imageExtractionAttempted {
                    startImageExtraction()
                }
            }
            .onDisappear {
                cancelBodyExtraction()
                cancelImageExtraction()
            }
            .onChange(of: question) { _, _ in copied = false }
            .onChange(of: providerRaw) { _, _ in copied = false }
            .onChange(of: includeBody) { _, included in
                copied = false
                if included {
                    if bodyText == nil { startBodyExtraction() }
                } else {
                    cancelBodyExtraction()
                }
            }
            .onChange(of: includeImages) { _, included in
                copied = false
                if included {
                    if imageData.isEmpty { startImageExtraction() }
                } else {
                    cancelImageExtraction()
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showShare) {
                ActivityShareSheet(items: shareItems)
            }
            #else
            .onChange(of: showShare) { _, shown in
                if shown {
                    showShare = false
                    shareOnMac()
                }
            }
            #endif
            .sheet(isPresented: $showPresetEditor) {
                NavigationStack {
                    AskAIPromptPresetsEditorView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("완료") {
                                    showPresetEditor = false
                                }
                            }
                        }
                }
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 360)
                #endif
            }
            .sheet(item: $aiWebFill) { fill in
                AIChatWebView(service: fill.service,
                              fillText: fill.text,
                              detectConfig: false) { _ in
                    aiWebFill = nil
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    /// Text + attached body images, shared together so
    /// Muse / ChatGPT / Claude receive the captures.
    private var shareItems: [Any] {
        var items: [Any] = [composedText]
        if includeImages {
            for data in imageData {
                #if os(iOS)
                if let image = UIImage(data: data) { items.append(image) }
                #else
                if let image = NSImage(data: data) { items.append(image) }
                #endif
            }
        }
        return items
    }

    @ViewBuilder
    private func thumbnail(_ data: Data, index: Int) -> some View {
        #if os(iOS)
        if let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("첨부 이미지 \(index + 1)")
        }
        #else
        if let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("첨부 이미지 \(index + 1)")
        }
        #endif
    }

    #if os(macOS)
    private func shareOnMac() {
        guard let view = NSApp.keyWindow?.contentView else { return }
        NSSharingServicePicker(items: shareItems)
            .show(relativeTo: view.bounds, of: view,
                  preferredEdge: .minY)
    }
    #endif

    @ViewBuilder
    private var providerActions: some View {
        switch provider {
        case .Muse:
            Button { showShare = true } label: {
                Label("Muse에게 보내기", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .themedProminentButtonStyle()
            Text("공유 시트에서 Muse를 고르면 질문이 입력란에 채워집니다.")
                .font(.footnote).foregroundStyle(.secondary)
        case .subscriptionApps:
            Button { showShare = true } label: {
                Label("구독 앱으로 보내기", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .themedProminentButtonStyle()
            ForEach(SubscriptionAIApp.all) { app in
                if app.isInstalled {
                    Button {
                        copyToPasteboard(composedText)
                        copied = true
                        if let url = app.schemeURL { openURL(url) }
                    } label: {
                        Label("질문 복사하고 \(app.name) 열기",
                              systemImage: "arrow.up.forward.app")
                    }
                }
            }
            Button {
                copyToPasteboard(composedText)
                copied = true
            } label: {
                Label(copied ? LocalizedStringKey("복사됨")
                             : LocalizedStringKey("질문 복사"),
                      systemImage: copied ? "checkmark.circle" : "doc.on.doc")
            }
            Text("공유 시트에서 구독 중인 앱(ChatGPT, Claude, Gemini 등)을 고르거나, 질문을 복사해 앱에 붙여넣어 보내세요.")
                .font(.footnote).foregroundStyle(.secondary)
        case .chatGPTWeb, .geminiWeb:
            let service: AIWebChatService =
                provider == .geminiWeb ? .gemini : .chatGPT
            Button {
                aiWebFill = AIWebFill(service: service, text: composedText)
            } label: {
                Label("\(service.title) 열기 (프롬프트 자동 채움)",
                      systemImage: "safari")
                    .frame(maxWidth: .infinity)
            }
            .themedProminentButtonStyle()
            Text(LocalizedStringKey(provider == .geminiWeb
                 ? "앱 안 웹뷰로 Gemini를 열고 질문을 입력란에 채웁니다. 전송은 직접 눌러 주세요. 로그인 세션은 유지됩니다. Google 로그인이 차단되면 질문을 복사해 Safari나 Gemini 앱에 붙여넣어 주세요."
                 : "앱 안 웹뷰로 ChatGPT를 열고 질문을 입력란에 채웁니다. 전송은 직접 눌러 주세요. 로그인 세션은 유지됩니다. Google 로그인이 차단되면 이메일 로그인이나 질문 복사를 이용해 주세요."))
                .font(.footnote).foregroundStyle(.secondary)
        default:
            // In-process providers are filtered out of the
            // picker; this only satisfies exhaustiveness.
            EmptyView()
        }
    }
}

#if DEBUG
extension CommunityWebView {
    /// Preview-only: post view over the offline fixture, whose body
    /// carries another-post / board / external links for routing.
    init(fixtureModel: WebViewModel) {
        self.community = nil
        self.readerMode = true
        self.recordHistory = false
        self.titleText = "글"
        self.urlString = "https://www.damoang.net/free/0"
        _model = StateObject(wrappedValue: fixtureModel)
    }
}

#Preview("Post link routing — fixture") {
    NavigationStack {
        CommunityWebView(fixtureModel: WebViewModel(
            fixtureHTML: WebViewModel.damoangPostFixture(adLoaded: true)))
    }
    .environmentObject(CommunityStore())
}

#Preview("Post view in tab shell") {
    TabView {
        NavigationStack {
            CommunityWebView(title: "글", urlString: "https://www.damoang.net/free/7902558", readerMode: true)
        }
        .tabItem { Label("커뮤니티", systemImage: "person.3.fill") }
    }
    .environmentObject(CommunityStore())
}
#endif

/// Post-view customization in a half sheet over the live
/// post: reader mode and typography. Font/size/spacing
/// write the same defaults the open post observes, so the
/// background post re-renders as they change. A
/// theme-specified axis shows its effective value and is
/// disabled here.
struct PostViewCustomizationSheet: View {
    let urlString: String
    @Binding var readerEnabled: Bool
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ReaderFontSettings.fontKey)
    private var readerFont = "site"
    @AppStorage(ReaderFontSettings.customFontNameKey)
    private var readerCustomFontName: String?
    @AppStorage(ReaderFontSettings.sizeKey)
    private var readerFontSize = 0.0
    @AppStorage(ReaderFontSettings.lineHeightKey)
    private var readerLineHeight = 0.0
    @AppStorage(ReaderFontSettings.customCSSKey)
    private var readerCustomCSS = ""
    @AppStorage(ThemeStore.selectedKey) private var themeID = "system"
    @AppStorage(ThemeStore.customKey) private var themeCustomJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var themeOverridesJSON = "{}"
    private var theme: AppTheme {
        ThemeStore.effectiveFromDefaults(urlString: urlString)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("글 보기") {
                    Toggle("Reader 모드", isOn: $readerEnabled)
                    Picker("글꼴", selection: Binding(
                        get: { theme.readerFont ?? readerFont },
                        set: { readerFont = $0 })) {
                        ForEach(ReaderFontSettings.fonts,
                                id: \.raw) { font in
                            Text(LocalizedStringKey(font.label))
                                .tag(font.raw)
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerFont != nil || !readerEnabled)
                    CustomFontPicker(
                        label: "리더 커스텀 폰트",
                        selection: Binding(
                            get: { theme.readerFontName
                                ?? readerCustomFontName },
                            set: { readerCustomFontName = $0 }))
                    .disabled(theme.readerFontName != nil || !readerEnabled)
                    Picker("글자 크기 (최소)", selection: Binding(
                        get: { theme.readerFontSize ?? readerFontSize },
                        set: { readerFontSize = $0 })) {
                        ForEach(ReaderFontSettings.sizeOptions,
                                id: \.value) { option in
                            Text(LocalizedStringKey(option.label))
                                .tag(option.value)
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerFontSize != nil || !readerEnabled)
                    Picker("줄간격", selection: Binding(
                        get: { theme.readerLineHeight ?? readerLineHeight },
                        set: { readerLineHeight = $0 })) {
                        Text("사이트 기본").tag(0.0)
                        ForEach([1.4, 1.6, 1.8, 2.0], id: \.self) { height in
                            Text(String(format: "%.1f", height))
                                .tag(height)
                        }
                    }
                    .themedPickerStyle()
                    .disabled(theme.readerLineHeight != nil || !readerEnabled)
                    ListChevronNavigationLink(
                        destination: ReaderCustomCSSEditView()) {
                        HStack {
                            Label("사용자 지정 CSS",
                                  systemImage: "curlybraces")
                            Spacer()
                            Text(readerCustomCSS
                                .trimmingCharacters(
                                    in: .whitespacesAndNewlines)
                                .isEmpty
                                 ? LocalizedStringKey("없음")
                                 : LocalizedStringKey("사용 중"))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if theme.readerFont != nil
                        || theme.readerFontName != nil
                        || theme.readerFontSize != nil
                        || theme.readerLineHeight != nil {
                        Label("테마 지정 항목은 테마에서 정한 값을 사용합니다.",
                              systemImage: "paintpalette")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !readerEnabled {
                        Label("Reader 모드가 꺼져 있어 글꼴 설정은 Reader 모드를 켤 때 적용됩니다.",
                              systemImage: "text.book.closed")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .themedList()
            .navigationTitle("글 보기 커스터마이징")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Image text (OCR) reading sheet

/// Readable text from the post's body images: many posts
/// are a series of captures (notice screenshots, video
/// frames) whose text is small, unselectable, and invisible
/// to Dynamic Type. This runs the same on-device Vision
/// OCR Ask AI uses (Korean + English) and shows each
/// image's text as selectable body text next to a thumbnail
/// of the image it came from, so a misread can be checked
/// against the original. Nothing leaves the device.
private struct ImageTextSheet: View {
    let extract: () async -> [PostImageOCR]
    @State private var results: [PostImageOCR] = []
    @State private var isLoading = true
    @State private var loadTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    private var allText: String {
        results.enumerated().compactMap { index, result in
            result.text.isEmpty ? nil
                : "[이미지 \(index + 1)]\n\(result.text)"
        }.joined(separator: "\n\n")
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("이미지에서 텍스트 읽는 중…")
                            .foregroundStyle(.secondary)
                        Button("취소") { cancelLoad() }
                            .frame(minHeight: 44)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("본문 이미지를 찾지 못했습니다.")
                            .foregroundStyle(.secondary)
                        Button {
                            startLoad()
                        } label: {
                            Label("다시 시도", systemImage: "arrow.clockwise")
                                .frame(minHeight: 44)
                        }
                        .themedProminentButtonStyle()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(Array(results.enumerated()),
                                    id: \.element.id) { index, result in
                                imageSection(index: index,
                                             result: result)
                            }
                            Text("기기 안에서 읽은 텍스트입니다. 캡처 화질에 따라 오인식이 있을 수 있습니다.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("이미지 텍스트 읽기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyToPasteboard(allText)
                    } label: {
                        Label("전체 복사", systemImage: "doc.on.doc")
                    }
                    .disabled(allText.isEmpty)
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: allText) {
                        Label("공유", systemImage: "square.and.arrow.up")
                    }
                    .disabled(allText.isEmpty)
                }
            }
            .onAppear { startLoad() }
            .onDisappear { cancelLoad() }
        }
        .mediumLargeSheet()
        .copyToast()
    }

    private func startLoad() {
        guard !isLoading || loadTask == nil else { return }
        isLoading = true
        loadTask?.cancel()
        loadTask = Task { @MainActor in
            let extracted = await extract()
            guard !Task.isCancelled else { return }
            results = extracted
            isLoading = false
            loadTask = nil
        }
    }

    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        if isLoading { isLoading = false }
    }

    @ViewBuilder
    private func imageSection(index: Int,
                              result: PostImageOCR) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("이미지 \(index + 1)")
                    .font(.headline)
                Spacer()
                if !result.text.isEmpty {
                    Button {
                        copyToPasteboard(result.text)
                    } label: {
                        Label("복사", systemImage: "doc.on.doc")
                            .font(.subheadline)
                            .frame(minHeight: 44)
                    }
                }
            }
            thumbnail(result.imageData, index: index)
            if result.text.isEmpty {
                Text("읽을 수 있는 텍스트가 없습니다.")
                    .foregroundStyle(.secondary)
            } else {
                Text(result.text)
                    .font(.body)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ data: Data, index: Int) -> some View {
        #if os(iOS)
        if let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 220)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("본문 이미지 \(index + 1)")
        }
        #else
        if let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 220)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("본문 이미지 \(index + 1)")
        }
        #endif
    }
}

// MARK: - Compare with web + issue report

/// Half-sheet web view of the same page the native view is
/// showing, so the two can be compared side by side (native
/// list visible above, original site below; drag up for more
/// web). Plain web view — no reader hiding — because the
/// point is seeing what the site actually serves. The report
/// button shares a ready-made issue report (screen, URL,
/// native summary, description, web snapshot) through the
/// share sheet, e.g. straight to Muse.
struct CompareWebSheet: View {
    let title: String
    let urlString: String
    /// What the native view shows, for the report (counts and
    /// first rows), so a parsing mismatch is visible in text.
    let nativeSummary: String
    @StateObject private var model: WebViewModel
    @State private var showReport = false
    @Environment(\.dismiss) private var dismiss

    init(title: String, urlString: String, nativeSummary: String) {
        self.title = title
        self.urlString = urlString
        self.nativeSummary = nativeSummary
        let url = URL(string: ForumService.canonicalURLString(urlString))
            ?? URL(fileURLWithPath: "/")
        _model = StateObject(wrappedValue: WebViewModel(url: url))
    }

    /// The page this sheet was opened to compare. Issue
    /// reports stay pinned to it even after following links
    /// in the sheet; the current page is reported separately.
    private var comparedURL: URL {
        URL(string: ForumService.canonicalURLString(urlString))
            ?? model.currentURL
    }

    private func openInBrowser() {
        #if os(iOS)
        UIApplication.shared.open(model.currentURL)
        #elseif os(macOS)
        _ = NSWorkspace.shared.open(model.currentURL)
        #endif
    }

    var body: some View {
        NavigationStack {
            // Progress overlays the web view instead of
            // sitting in a VStack above it: inserting/removing
            // it resized the web view mid-load, one more
            // bounds change while the page commits.
            ZStack(alignment: .top) {
                ZStack {
                    WebView(model: model)
                    // Cover until the first load reveals (same
                    // as the post view): without it a page
                    // that commits at the 980pt viewport is
                    // shown shrunk while the shrink corrector
                    // re-asserts the meta or reloads.
                    #if os(iOS)
                    Color(uiColor: .systemBackground)
                        .opacity(model.hasLoaded ? 0 : 1)
                        .animation(.easeOut(duration: 0.25),
                                   value: model.hasLoaded)
                        .allowsHitTesting(false)
                    #else
                    Color(nsColor: .windowBackgroundColor)
                        .opacity(model.hasLoaded ? 0 : 1)
                        .animation(.easeOut(duration: 0.25),
                                   value: model.hasLoaded)
                        .allowsHitTesting(false)
                    #endif
                }
                if model.isLoading {
                    ProgressView().progressViewStyle(.linear)
                }
                if let loadError = model.loadError {
                    WebLoadStateOverlay(
                        message: loadError, isFailure: true,
                        onRetry: { model.reload() },
                        onOpenInBrowser: { openInBrowser() })
                } else if model.isSlowLoading && !model.hasLoaded {
                    WebLoadStateOverlay(
                        message: String(localized: "네트워크가 느리거나 사이트 응답이 없습니다. 계속 기다리거나 다시 시도해 주세요."),
                        isFailure: false,
                        onRetry: { model.reload() },
                        onOpenInBrowser: { openInBrowser() })
                }
            }
            .navigationTitle(title)
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!model.canGoBack)
                    .accessibilityLabel("뒤로")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!model.canGoForward)
                    .accessibilityLabel("앞으로")
                }
                if model.currentURL != comparedURL {
                    ToolbarItem(placement: .primaryAction) {
                        Button { model.load(comparedURL) } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .accessibilityLabel("비교 페이지로 돌아가기")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("새로고침")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showReport = true } label: {
                        Label("문제 보고", systemImage: "flag")
                    }
                }
            }
            .sheet(isPresented: $showReport) {
                IssueReportSheet(title: title,
                                 url: comparedURL,
                                 currentURL: model.currentURL,
                                 nativeSummary: nativeSummary,
                                 webView: model.webView)
                    .mediumLargeSheet()
            }
        }
        .mediumLargeSheet()
    }
}

/// Issue report form: a description plus everything needed to
/// reproduce — screen, URL, native summary, app/OS version,
/// and a snapshot of the web view — shared as text + image.
private struct IssueReportSheet: View {
    let title: String
    /// Compared page the report is about (pinned).
    let url: URL
    /// Page currently shown in the compare sheet, when the
    /// user followed a link away from the compared page.
    var currentURL: URL? = nil
    let nativeSummary: String
    let webView: WKWebView
    @State private var description = ""
    @State private var includeSnapshot = true
    @State private var snapshot: PlatformImage?
    @State private var snapshotFailed = false
    @State private var capturingSnapshot = false
    @State private var showShare = false
    @Environment(\.dismiss) private var dismiss

    #if os(iOS)
    typealias PlatformImage = UIImage
    #else
    typealias PlatformImage = NSImage
    #endif

    private var reportText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"]
            as? String ?? "?"
        #if os(iOS)
        let os = "iOS \(UIDevice.current.systemVersion)"
        #else
        let os = "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        #endif
        var lines = [
            "[Commuse 문제 보고]",
            "화면: \(title)",
            "URL: \(url.absoluteString)",
            "네이티브: \(nativeSummary)",
        ]
        if let currentURL, currentURL != url {
            lines.append("현재 웹 URL: \(currentURL.absoluteString)")
        }
        let trimmed = description.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { lines.append("설명: \(trimmed)") }
        lines.append("앱: \(version) (\(build)) · \(os)")
        return lines.joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("무엇이 다른가요?") {
                    TextEditor(text: $description)
                        .frame(minHeight: 90)
                    Toggle("웹 화면 캡처 포함", isOn: $includeSnapshot)
                    if includeSnapshot, capturingSnapshot {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("웹 화면 캡처 중…")
                                .foregroundStyle(.secondary)
                        }
                    } else if includeSnapshot, snapshotFailed {
                        HStack(spacing: 10) {
                            Label("웹 화면을 캡처하지 못했습니다.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("다시 캡처") {
                                Task { await captureSnapshot() }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    if includeSnapshot, let snapshot {
                        #if os(iOS)
                        Image(uiImage: snapshot)
                            .resizable().scaledToFit()
                            .frame(maxHeight: 180)
                        #else
                        Image(nsImage: snapshot)
                            .resizable().scaledToFit()
                            .frame(maxHeight: 180)
                        #endif
                    }
                }
                Section("보고 내용") {
                    Text(reportText)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("문제 보고")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyReport()
                    } label: {
                        Label("복사", systemImage: "doc.on.doc")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showShare = true } label: {
                        Label("공유", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .task { await captureSnapshot() }
            .copyToast()
            #if os(iOS)
            .sheet(isPresented: $showShare) {
                ActivityShareSheet(items: shareItems)
            }
            #else
            .onChange(of: showShare) { _, shown in
                if shown {
                    showShare = false
                    shareOnMac()
                }
            }
            #endif
        }
    }

    private var shareItems: [Any] {
        var items: [Any] = [reportText]
        if includeSnapshot, let snapshot { items.append(snapshot) }
        return items
    }

    private func copyReport() {
        copyToPasteboard(reportText)
    }

    @MainActor
    private func captureSnapshot() async {
        capturingSnapshot = true
        snapshotFailed = false
        defer { capturingSnapshot = false }
        let config = WKSnapshotConfiguration()
        do {
            snapshot = try await webView.takeSnapshot(
                configuration: config)
            snapshotFailed = snapshot == nil
        } catch {
            snapshot = nil
            snapshotFailed = true
        }
    }

    #if os(macOS)
    private func shareOnMac() {
        guard let view = NSApp.keyWindow?.contentView else { return }
        NSSharingServicePicker(items: shareItems)
            .show(relativeTo: view.bounds, of: view,
                  preferredEdge: .minY)
    }
    #endif
}

#if os(iOS)
/// UIActivityViewController wrapper so the report text and
/// the snapshot image share together in one sheet.
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context)
        -> UIActivityViewController {
        UIActivityViewController(activityItems: items,
                                 applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController,
                                context: Context) {}
}
#endif
