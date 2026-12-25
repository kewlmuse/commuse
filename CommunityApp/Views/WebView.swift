import Combine
import ImageIO
import SwiftUI
import Vision
import WebKit
#if os(macOS)
import AppKit
#endif

/// One body image plus the text Vision read from it on
/// device (empty when nothing was recognized). Shared by
/// Ask AI (attachment + OCR for text-only providers) and
/// the post view's "이미지 텍스트 읽기" sheet, which shows
/// the same OCR as selectable, readable text.
struct PostImageOCR: Identifiable {
    let id: Int
    let imageData: Data
    let text: String
}

/// WKWebView that holds its initial load until the view is
/// attached to a window with stable, non-zero bounds.
/// Loading earlier lets WebKit commit the page with the
/// default 980pt viewport; the page then stays scaled to
/// ~40% width (393/980) with a grey band beside it until a
/// scroll forces the zoom to recalculate.
///
/// Non-zero bounds alone (bb17842) were not enough: during
/// sheet presentation SwiftUI/UIKit can run a layout pass at
/// the final width before the view joins the window, and a
/// cached page commits fast enough to lock in the 980pt
/// viewport before attachment. After attachment the bounds
/// do not change, so nothing triggers a viewport recalc —
/// the shrink came back intermittently, mostly on repeat
/// (cached) opens. So the gate is: in a window, non-zero
/// bounds, and the same size seen again on a later pass (or
/// after a short settle delay), which also rides out
/// measurement passes at a provisional size.
final class LayoutNotifyingWebView: WKWebView {
    /// Frame to create the view with: the screen size on iOS,
    /// so even a load that somehow starts before layout
    /// commits against a device-width viewport instead of
    /// the 980pt default. SwiftUI re-sizes the view on its
    /// first layout pass either way.
    static var initialFrame: CGRect {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.bounds
            ?? CGRect(x: 0, y: 0, width: 390, height: 844)
        #else
        return CGRect(x: 0, y: 0, width: 1024, height: 768)
        #endif
    }

    private var pendingInitialURL: URL?
    private var candidateSize: CGSize?
    private var pendingSince: Date?
    private var settleCheckScheduled = false

    /// Called when the bounds size actually changes after
    /// layout. The viewport-shrink corrector listens: a
    /// sheet detent resize (medium ↔ large) or rotation can
    /// leave a committed page at the old layout viewport,
    /// long after didFinish, with no navigation event to
    /// re-check from. Set by the owning model; the closure
    /// must not retain the model (weak capture), or the
    /// model → web view → closure cycle leaks both.
    var onBoundsSizeChanged: ((CGSize) -> Void)?
    private var lastNotifiedSize: CGSize?

    private func notifyBoundsSizeIfChanged() {
        guard bounds.width > 0, bounds.height > 0,
              bounds.size != lastNotifiedSize else { return }
        lastNotifiedSize = bounds.size
        onBoundsSizeChanged?(bounds.size)
    }

    /// Load `url` once the view is window-attached with
    /// stable bounds. Skipped if something already loaded
    /// into the view (fixture previews load HTML right after
    /// init), so the pending URL never overwrites it.
    func loadWhenAttachedAndSized(_ url: URL) {
        pendingInitialURL = url
        pendingSince = Date()
        candidateSize = nil
        tryStartPendingLoad()
    }

    private func tryStartPendingLoad() {
        guard let url = pendingInitialURL else { return }
        guard window != nil,
              bounds.width > 0, bounds.height > 0 else {
            candidateSize = nil
            return
        }
        // A size that keeps changing (sheet drag, window
        // resize) must not hold the load forever.
        let waitedLong = pendingSince
            .map { Date().timeIntervalSince($0) > 1.5 } ?? false
        guard candidateSize == bounds.size || waitedLong else {
            candidateSize = bounds.size
            scheduleSettleCheck()
            return
        }
        pendingInitialURL = nil
        candidateSize = nil
        pendingSince = nil
        guard self.url == nil, !isLoading else { return }
        load(URLRequest(url: url))
    }

    /// Re-check after a beat: if the size held, it was the
    /// final one and the load starts even if no further
    /// layout pass runs.
    private func scheduleSettleCheck() {
        guard !settleCheckScheduled else { return }
        settleCheckScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            [weak self] in
            self?.settleCheckScheduled = false
            self?.tryStartPendingLoad()
        }
    }

    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        tryStartPendingLoad()
        notifyBoundsSizeIfChanged()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { tryStartPendingLoad() }
    }
    #else
    override func layout() {
        super.layout()
        tryStartPendingLoad()
        notifyBoundsSizeIfChanged()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { tryStartPendingLoad() }
    }
    #endif
}

/// Belt-and-braces for the 980pt-viewport shrink, shared by
/// every web view that loads a remote page (post/compare via
/// WebViewModel, ChatGPT/Gemini via AIChatWebView): if a page
/// that declares `width=device-width` still commits with a
/// layout viewport far wider than the view (zoomed out to
/// ~40% with a grey band beside it), replace its viewport
/// meta to force a recalc, and reload if that does not take.
/// Pages without a device-width meta (desktop layouts that
/// legitimately render at 980) and pages that declare a
/// small initial-scale are left exactly as served.
///
/// Why the b2d1cca version still let the compare sheet stay
/// shrunk: one counter capped BOTH the meta attempt and the
/// reload (meta = 1, reload = 2), so after the reload the
/// guard returned before probing — a page that shrank again
/// on reload could never be corrected. The probe also
/// required `scrollView.zoomScale < 0.9`, but the initial
/// page scale is not reliably reflected in the scroll view's
/// zoomScale, so the probe could miss a real shrink
/// entirely. And checks ran only at didCommit/didFinish, so
/// a shrink appearing later (sheet detent resize after a
/// cached page finished, SPA hydration rewriting the meta)
/// was never seen. Hence: separate meta/reload budgets,
/// innerWidth alone as the shrink signal, and re-checks on
/// a delay after finish and after bounds-size changes.
@MainActor
final class ViewportShrinkCorrector {
    private weak var webView: WKWebView?
    /// Called just before a corrective reload, so the owner
    /// can put its loading cover back up.
    var onWillReload: (() -> Void)?

    /// Budgets are per committed URL and independent: meta
    /// re-asserts never consume the reload budget and a
    /// reload never blocks later meta attempts, so a page
    /// that shrinks again after reloading is corrected
    /// again — but both caps together bound the loop for a
    /// page that stays mismatched no matter what.
    private var budgetURL: String?
    private var metaAttempts = 0
    private var reloadAttempts = 0
    private static let maxMetaAttempts = 6
    private static let maxReloadAttempts = 2

    /// In-flight correction, joined by overlapping callers
    /// (didCommit reveal, didFinish, delayed and resize
    /// checks) instead of dropping their check: a dropped
    /// didFinish check used to reveal the page while the
    /// didCommit correction was still running.
    private var checkTask: Task<Bool, Never>?
    private var delayedCheckTask: Task<Void, Never>?
    private var resizeCheckTask: Task<Void, Never>?

    init(webView: WKWebView) {
        self.webView = webView
    }

    /// Probe and, if shrunk, correct. Returns true when it
    /// reloaded the page (the reload's own commit/finish
    /// re-runs the check and the reveal).
    @discardableResult
    func correctIfNeeded() async -> Bool {
        #if os(iOS)
        if let checkTask { return await checkTask.value }
        let task = Task { @MainActor in
            await self.performCorrection()
        }
        checkTask = task
        let reloaded = await task.value
        if checkTask == task { checkTask = nil }
        return reloaded
        #else
        return false
        #endif
    }

    /// Re-check a few times after a load finishes: a cached
    /// page can finish before the sheet reaches its detent,
    /// and an SPA can rewrite its viewport meta during
    /// hydration — both shrink the page after didFinish,
    /// where the old code never looked again. Each check is
    /// one JS probe unless the page is actually shrunk.
    func scheduleDelayedChecks() {
        #if os(iOS)
        delayedCheckTask?.cancel()
        delayedCheckTask = Task { @MainActor [weak self] in
            for delay in [0.5, 1.0, 1.5] {
                try? await Task.sleep(
                    nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                await self.correctIfNeeded()
            }
        }
        #endif
    }

    /// Bounds-size change (detent drag, rotation, split
    /// view): debounce until the size settles, then check.
    /// A resize WebKit handles correctly probes clean and
    /// costs one JS evaluation.
    func boundsSizeChanged() {
        #if os(iOS)
        resizeCheckTask?.cancel()
        resizeCheckTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let self, !Task.isCancelled else { return }
            await self.correctIfNeeded()
        }
        #endif
    }

    private func performCorrection() async -> Bool {
        #if os(iOS)
        guard let webView, webView.bounds.width > 0,
              await viewportIsShrunk(webView) else { return false }
        let urlString = webView.url?.absoluteString ?? ""
        if urlString != budgetURL {
            budgetURL = urlString
            metaAttempts = 0
            reloadAttempts = 0
        }
        if metaAttempts < Self.maxMetaAttempts {
            metaAttempts += 1
            // Replace the meta element instead of toggling
            // its content and restoring the site's value
            // 60ms later: the restore could land before
            // WebKit recalculated, coalescing both writes
            // into no net change. The asserted value keeps
            // viewport-fit (safe-area insets) when the site
            // declared it; other parameters (maximum-scale,
            // user-scalable) are dropped only on a page
            // already rendering broken.
            _ = try? await webView.evaluateJavaScript("""
            (function(){var metas=document.querySelectorAll(
              'meta[name="viewport" i]');
              var fit='';
              metas.forEach(function(m){
                if(/viewport-fit\\s*=\\s*cover/i.test(
                     m.getAttribute('content')||''))
                  fit=', viewport-fit=cover';
                m.remove();});
              var m=document.createElement('meta');
              m.setAttribute('name','viewport');
              m.setAttribute('content',
                'width=device-width, initial-scale=1'+fit);
              (document.head||document.documentElement)
                .appendChild(m);
              void document.documentElement.offsetWidth;})()
            """)
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard await viewportIsShrunk(webView) else {
                return false
            }
        }
        // Still shrunk: reload, now that the view is
        // definitely attached and sized. The reload's own
        // commit/finish checks run with the meta budget
        // intact, so a re-shrink is corrected again; the
        // reload cap stops the loop.
        guard reloadAttempts < Self.maxReloadAttempts else {
            return false
        }
        reloadAttempts += 1
        onWillReload?()
        webView.reload()
        return true
        #else
        return false
        #endif
    }

    /// True when the committed page's layout viewport is far
    /// wider than the view despite a device-width meta — the
    /// 980pt-default shrink, not an intentional scale.
    /// innerWidth alone is the signal: pinch zoom does not
    /// change the layout viewport, and content overflow does
    /// not widen it either, so a wide innerWidth with a
    /// device-width meta cannot be a legitimate state.
    /// (scrollView.zoomScale was also required before, but
    /// the initial page scale is not reliably reflected
    /// there, so real shrinks were missed.)
    private func viewportIsShrunk(_ webView: WKWebView) async -> Bool {
        #if os(iOS)
        let probe = """
        (function(){var metas=[];
          document.querySelectorAll('meta').forEach(
            function(m){
              if((m.getAttribute('name')||'')
                   .toLowerCase()==='viewport')
                metas.push(m.getAttribute('content')||'');
            });
          return JSON.stringify({w:window.innerWidth,
            metas:metas});})()
        """
        guard let raw = try? await webView
                .evaluateJavaScript(probe) as? String,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization
                .jsonObject(with: data) as? [String: Any],
              let innerWidth = (object["w"] as? NSNumber)?
                .doubleValue,
              let metas = object["metas"] as? [String]
        else { return false }
        // Any viewport meta declaring device-width counts;
        // sites occasionally ship more than one.
        let deviceWidthMeta = metas
            .map { $0.lowercased().filter { !$0.isWhitespace } }
            .first { $0.contains("width=device-width") }
        guard let compact = deviceWidthMeta else { return false }
        // A declared small initial-scale is the site's own
        // choice, not the shrink bug.
        if let range = compact.range(of: "initial-scale=") {
            let rest = compact[range.upperBound...]
            let number = rest.prefix {
                $0.isNumber || $0 == "."
            }
            if let scale = Double(number), scale < 0.9 {
                return false
            }
        }
        return innerWidth > Double(webView.bounds.width) * 1.3
        #else
        return false
        #endif
    }
}

/// WKUserContentController retains its handlers; this proxy keeps
/// the model from retaining itself through its own web view.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var owner: WebViewModel?
    init(owner: WebViewModel) { self.owner = owner }
    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        owner?.handleLinkMessage(message)
    }
}

/// Where a link tapped inside a post view should go.
enum PostLinkDestination {
    /// Another post on the same site: push a new reader post view.
    case post(URL)
    /// Same site but not a post (board list, author page…): push a
    /// plain web view so back returns to the post.
    case webPage(URL)
    /// Another site (or a non-web scheme): Safari view controller
    /// on iOS, the default browser / handler app on macOS.
    case external(URL)
    /// Our own commuse://import deep link tapped inside the web
    /// view: open the import preview in-app. Handing it to the
    /// system (UIApplication.open of our own scheme) does not
    /// deliver onOpenURL, so the tap looked dead.
    case importConfig(URL)
}

/// Reader-mode typography override, set in the Settings tab
/// and persisted in UserDefaults. Each axis defaults to the
/// site's own styling ("site" font, 0 size, 0 line height),
/// so nothing changes until the user picks something. The
/// CSS is injected only while reader mode is on for the site;
/// toggling reader mode off restores the original page.
enum ReaderFontSettings {
    static let fontKey = "reader.font"
    static let sizeKey = "reader.fontSize"
    static let lineHeightKey = "reader.lineHeight"
    static let customCSSKey = "reader.customCSS"
    static let customFontNameKey = "reader.customFontName"

    /// Picker choices: raw value stored, label shown.
    static let fonts: [(raw: String, label: String)] = [
        ("site", "사이트 기본"),
        ("system", "시스템"),
        ("serif", "명조"),
        ("sans", "고딕"),
    ]

    private static func fontFamily(_ raw: String) -> String? {
        switch raw {
        case "system":
            return "-apple-system,BlinkMacSystemFont,sans-serif"
        case "serif":
            return "\"AppleMyungjo\",\"Nanum Myeongjo\",Georgia,serif"
        case "sans":
            return "\"Apple SD Gothic Neo\",\"Malgun Gothic\",sans-serif"
        default:
            return nil
        }
    }

    /// Apple Dynamic Type steps with their body-text point
    /// sizes, used as the minimum-size floor. Stored value
    /// is -(index + 1); -100 means follow the system setting.
    static let dynamicTypeSteps: [(label: String, px: Int)] = [
        ("xSmall", 14), ("Small", 15), ("Medium", 16),
        ("Large", 17), ("xLarge", 19), ("xxLarge", 21),
        ("xxxLarge", 23), ("AX1", 28), ("AX2", 33),
        ("AX3", 40), ("AX4", 47), ("AX5", 53),
    ]
    static let followSystemValue = -100.0

    /// Size picker choices shared by Settings and the post
    /// view's more menu: site default, follow system,
    /// Dynamic Type steps, then plain px values.
    static var sizeOptions: [(value: Double, label: String)] {
        [(0.0, "사이트 기본"),
         (followSystemValue, "시스템 설정 따르기")]
            + dynamicTypeSteps.enumerated().map {
                (Double(-($0.offset + 1)),
                 "Dynamic Type \($0.element.label)")
            }
            + [14.0, 15.0, 16.0, 17.0, 18.0, 20.0, 22.0].map {
                ($0, "\(Int($0))")
            }
    }

    /// Resolve a stored size value to px, or nil for the
    /// site default. Positive = px as-is, negative =
    /// Dynamic Type step / follow system.
    static func resolvedSize(_ value: Double) -> Int? {
        if value > 0 {
            return Int(min(max(value, 12), 60).rounded())
        }
        if value == followSystemValue {
            return systemDynamicTypePx()
        }
        let index = Int(-value) - 1
        guard dynamicTypeSteps.indices.contains(index) else {
            return nil
        }
        return dynamicTypeSteps[index].px
    }

    /// The device's current Dynamic Type body size.
    /// macOS has no Dynamic Type setting; Large (17) there.
    private static func systemDynamicTypePx() -> Int {
        #if os(iOS)
        switch UIApplication.shared.preferredContentSizeCategory {
        case .extraSmall: return 14
        case .small: return 15
        case .medium: return 16
        case .large: return 17
        case .extraLarge: return 19
        case .extraExtraLarge: return 21
        case .extraExtraExtraLarge: return 23
        case .accessibilityMedium: return 28
        case .accessibilityLarge: return 33
        case .accessibilityExtraLarge: return 40
        case .accessibilityExtraExtraLarge: return 47
        case .accessibilityExtraExtraExtraLarge: return 53
        default: return 17
        }
        #else
        return 17
        #endif
    }

    /// Minimum font size in px, or nil at the site default.
    /// Applied by JS measurement (see WebViewModel), not CSS:
    /// a stylesheet cannot reference an element's original
    /// size — `max(px, 1em)` compares against the parent, so
    /// a large title paragraph would still shrink. Measuring
    /// computed sizes and only raising the ones below the
    /// floor keeps headings and large text untouched.
    static func minFontSize(defaults: UserDefaults = .standard,
                            theme: AppTheme? = nil) -> Int? {
        resolvedSize(theme?.readerFontSize
                     ?? defaults.double(forKey: sizeKey))
    }

    /// The effective custom font for the reader: theme's
    /// readerFontName wins, else the global reader
    /// setting when the theme does not specify a reader
    /// font at all.
    private static func readerFont(
        defaults: UserDefaults,
        theme: AppTheme?)
        -> CustomFontStore.ReaderFontCSS? {
        let customName = theme?.readerFontName
            ?? (theme?.readerFont == nil
                ? defaults.string(
                    forKey: customFontNameKey) : nil)
        return CustomFontStore.readerCSS(
            name: customName, embedded: theme?.fonts)
    }

    /// JS that registers an imported/embedded font with
    /// the page through the FontFace API. The WebContent
    /// process cannot see fonts registered in the app
    /// process by name, and handing it the bytes directly
    /// avoids MIME/format negotiation and any page CSP
    /// font-src restriction on data: URLs. Nil for
    /// system/missing fonts, which need no registration.
    /// The guard key keeps reapplies from re-adding the
    /// same face; a changed font file changes the key.
    static func fontFaceScript(
        defaults: UserDefaults = .standard,
        theme: AppTheme? = nil) -> String? {
        guard let readerFont = readerFont(
                defaults: defaults, theme: theme),
              let family = readerFont.faceFamily,
              let base64 = readerFont.faceDataBase64
        else { return nil }
        let key = family + "|" + String(base64.count)
            + "|" + String(base64.prefix(24))
            + String(base64.suffix(24))
        return "(function(){try{"
            + "var k=" + WebViewModel.jsStringLiteral(key)
            + ";if(window.__commuseReaderFontKey===k)return;"
            + "window.__commuseReaderFontKey=k;"
            + "var b=atob('" + base64 + "');"
            + "var u=new Uint8Array(b.length);"
            + "for(var i=0;i<b.length;i++)"
            + "u[i]=b.charCodeAt(i);"
            + "var f=new FontFace("
            + WebViewModel.jsStringLiteral(family)
            + ",u.buffer,{weight:'normal',style:'normal'});"
            + "document.fonts.add(f);f.load();"
            + "}catch(e){}})();"
    }

    /// CSS for the current settings, or nil when every axis is
    /// at the site default. Family and line height apply
    /// broadly (icon fonts excluded). Size is not here — it
    /// is a floor applied by measurement, above. An
    /// imported/embedded font's data travels separately
    /// (fontFaceScript); this only names the family.
    static func css(defaults: UserDefaults = .standard,
                    theme: AppTheme? = nil) -> String? {
        let family = readerFont(defaults: defaults,
                                theme: theme)?.family
            ?? fontFamily(theme?.readerFont
                ?? defaults.string(forKey: fontKey)
                ?? "site")
        let lineHeight = theme?.readerLineHeight
            ?? defaults.double(forKey: lineHeightKey)
        var rules: [String] = []
        if family != nil || lineHeight > 0 {
            var decls: [String] = []
            if let family { decls.append("font-family:\(family)!important") }
            if lineHeight > 0 {
                let lh = min(max(lineHeight, 1.2), 2.4)
                decls.append("line-height:\(String(format: "%.2f", lh))!important")
            }
            rules.append("body,body *:not(i):not([class*=\"icon\"])"
                + ":not([class*=\"fa-\"]){"
                + decls.joined(separator: ";") + "}")
        }
        // User-authored CSS, appended last so it wins over the
        // font rules above. Injected as a style element's text
        // (never parsed as HTML), reader mode only.
        let custom = (defaults.string(forKey: customCSSKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            rules.append(String(custom.prefix(20_000)))
        }
        // Theme CSS last, so a theme can override the global
        // custom CSS; shown in the import preview.
        let themeCSS = (theme?.readerCSS ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !themeCSS.isEmpty {
            rules.append(String(themeCSS.prefix(20_000)))
        }
        return rules.isEmpty ? nil : rules.joined()
    }
}

final class WebViewModel: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    /// This view is a post page, so reader mode is available.
    let readerMode: Bool
    /// Reader hiding currently applied. A persisted preference
    /// per site (default on): turning it off for one community
    /// leaves every other site's posts in reader mode. Link
    /// routing stays active either way — only the visual hiding
    /// toggles.
    @Published private(set) var readerEnabled: Bool
    /// UserDefaults key for this post's site, e.g.
    /// "postView.readerMode.damoang.net". Host-based, so paths
    /// without a community context (import preview, history,
    /// pushed links) share the same per-site setting.
    private let readerEnabledKey: String
    private let pageURLString: String
    /// Effective theme (site override or global), re-read on
    /// every apply so theme switches hit the open post via
    /// the defaults-change observer below.
    private var theme: AppTheme {
        ThemeStore.effectiveFromDefaults(urlString: pageURLString)
    }

    /// Per-site preference key. www./m. prefixes are stripped so
    /// a site's desktop and mobile hosts (www.ppomppu.co.kr /
    /// m.ppomppu.co.kr) share one setting.
    static func readerEnabledKey(for url: URL) -> String {
        var host = url.host?.lowercased() ?? ""
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
            break
        }
        return host.isEmpty ? "postView.readerMode"
            : "postView.readerMode.\(host)"
    }
    /// Sanitized AI-config hide CSS, re-applied on toggle.
    private let readerHideCSS: String?
    /// Set by the hosting view; called for link taps in reader mode
    /// that should not navigate this web view in place.
    var onOpenLink: ((PostLinkDestination) -> Void)?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var pageTitle = ""
    @Published var hasLoaded = false
    /// Last main-frame load failure, shown as a recoverable
    /// overlay instead of a blank page. Cancelled navigations
    /// (a newer load superseding this one) never set it.
    @Published private(set) var loadError: String?
    /// True when a load is taking unusually long and the
    /// loading cover is still up, so the UI can offer retry /
    /// Safari instead of an indefinite blank cover.
    @Published private(set) var isSlowLoading = false
    private var slowLoadingTask: Task<Void, Never>?
    private var loadGeneration = 0
    /// Current page URL, following in-web-view navigation (share sheet).
    @Published var currentURL: URL
    /// 980pt-viewport shrink corrector (see
    /// ViewportShrinkCorrector): separate meta/reload
    /// budgets per URL, checks at commit/finish, delayed
    /// after finish, and after bounds-size changes.
    private var viewportCorrector: ViewportShrinkCorrector?
    private var cancellables = Set<AnyCancellable>()
    /// Last typography payload sent to the page, so the
    /// defaults-change observer does not re-send an
    /// unchanged stylesheet — with an embedded custom
    /// font that stylesheet carries megabytes of base64.
    private var lastReaderCSS: String?
    private var lastReaderMinSize: Int?
    private var lastReaderFaceHash: Int?

    /// readerMode: post pages only — inject CSS/JS that hides site
    /// chrome (header/footer/nav/sidebar, board lists below the post)
    /// keeping post metadata, content, comments, and ads.
    init(url: URL, readerMode: Bool = false, readerHideSelectors: [String] = []) {
        self.currentURL = url
        self.pageURLString = url.absoluteString
        self.readerMode = readerMode
        self.readerEnabledKey = Self.readerEnabledKey(for: url)
        // The old global "postView.readerMode" value is not
        // migrated: it never shipped to the phone, and per-site
        // keys default to on.
        let initialReaderEnabled = readerMode
            && (UserDefaults.standard.object(forKey: readerEnabledKey) as? Bool ?? true)
        self.readerEnabled = initialReaderEnabled
        let safeSelectors = readerMode ? readerHideSelectors.filter {
            !$0.isEmpty && $0.count <= 120
                && $0.range(of: "^[A-Za-z0-9_#\\.\\- >+~:()\\[\\]=\"']+$", options: .regularExpression) != nil
        } : []
        let initialReaderHideCSS = safeSelectors.isEmpty
            ? nil
            : safeSelectors.joined(separator: ",") + "{display:none!important}"
        self.readerHideCSS = initialReaderHideCSS
        let theme = ThemeStore.effectiveFromDefaults(
            urlString: url.absoluteString)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        // Paint the page background before first render: some sites
        // apply their dark theme late (JS/localStorage), flashing
        // white even though the web view itself is dark.
        let paint = WKUserScript(source: readerMode ? Self.readerBackgroundScript : Self.backgroundScript,
                                 injectionTime: .atDocumentStart,
                                 forMainFrameOnly: true)
        if readerMode {
            // Seed the toggle state before the paint script reads
            // it; in-place navigations after a toggle are re-synced
            // in didCommit (this script re-seeds the initial value).
            let flagScript = WKUserScript(
                source: "window.__commuseReaderEnabled=\(initialReaderEnabled ? "true" : "false");",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true)
            config.userContentController.addUserScript(flagScript)
        }
        config.userContentController.addUserScript(paint)
        if readerMode {
            // AI site config: extra reader-mode hide selectors,
            // sanitized above. Tagged so the toggle can remove it.
            if let css = initialReaderHideCSS {
                let hideScript = WKUserScript(
                    source: "(function(){if(window.__commuseReaderEnabled===false)return;"
                        + "var st=document.createElement('style');st.id='commuse-ai-hide';st.textContent="
                        + Self.jsStringLiteral(css)
                        + ";(document.head||document.documentElement).appendChild(st);})();",
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: true)
                config.userContentController.addUserScript(hideScript)
            }
            // Imported/embedded reader font: register its
            // bytes with the page (FontFace API) from the
            // first paint. The typography CSS below only
            // names the family.
            if let faceScript = ReaderFontSettings
                .fontFaceScript(theme: theme) {
                let faceUserScript = WKUserScript(
                    source: "if(window.__commuseReaderEnabled!==false){"
                        + faceScript + "}",
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: true)
                config.userContentController
                    .addUserScript(faceUserScript)
            }
            // Reader typography override, applied from the first
            // paint so text doesn't reflow after reveal. Tagged
            // so the toggle / settings change can swap it live.
            if let css = ReaderFontSettings.css(theme: theme) {
                let fontScript = WKUserScript(
                    source: "(function(){if(window.__commuseReaderEnabled===false)return;"
                        + "var st=document.createElement('style');st.id='commuse-reader-font';st.textContent="
                        + Self.jsStringLiteral(css)
                        + ";(document.head||document.documentElement).appendChild(st);})();",
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: true)
                config.userContentController.addUserScript(fontScript)
            }
            // Minimum font size floor: needs a parsed body to
            // measure, so documentEnd; the observer inside
            // catches later SPA content.
            if let minSize = ReaderFontSettings.minFontSize(theme: theme) {
                let minScript = WKUserScript(
                    source: Self.minFontScript
                        + "if(window.__commuseReaderEnabled!==false)"
                        + "window.__commuseMinFont(\(minSize));",
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true)
                config.userContentController.addUserScript(minScript)
            }
            let script = WKUserScript(source: Self.readerScript,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: true)
            config.userContentController.addUserScript(script)
            // Damoang is an SPA: its router intercepts same-site link
            // clicks and navigates via pushState, so no
            // WKNavigationAction ever fires for them (verified on
            // macOS: bug/referral links swapped content in place,
            // while external links routed fine). Catch the click in
            // JS before the router and hand the URL to native.
            let linkScript = WKUserScript(source: Self.linkInterceptScript,
                                          injectionTime: .atDocumentEnd,
                                          forMainFrameOnly: true)
            config.userContentController.addUserScript(linkScript)
        }
        self.webView = LayoutNotifyingWebView(
            frame: LayoutNotifyingWebView.initialFrame,
            configuration: config)
        // Match the system background so dark mode doesn't flash white
        // while the page loads.
        #if os(iOS)
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.underPageBackgroundColor = .systemBackground
        #elseif os(macOS)
        webView.underPageBackgroundColor = .windowBackgroundColor
        #endif
        super.init()
        webView.navigationDelegate = self
        observeWebViewState()
        if readerMode {
            // Typography settings changed (Settings tab, or the
            // reader toggle writing its own key): re-apply live
            // so an open post reflects the new font immediately.
            NotificationCenter.default
                .publisher(for: UserDefaults.didChangeNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.applyReaderFont() }
                .store(in: &cancellables)
        }
        if readerMode {
            webView.configuration.userContentController
                .add(WeakScriptHandler(owner: self), name: "commuseLink")
        }
        webView.allowsBackForwardNavigationGestures = true
        // Shrink correction for whatever the load gate
        // cannot prevent (cached commit racing attachment,
        // detent resize after finish, SPA meta rewrite).
        // A corrective reload puts the loading cover back
        // up so the broken scale is not flashed; the
        // reload's own commit/finish reveals again.
        let corrector = ViewportShrinkCorrector(webView: webView)
        corrector.onWillReload = { [weak self] in
            self?.hasLoaded = false
            self?.scheduleSlowLoadingNotice()
        }
        viewportCorrector = corrector
        (webView as? LayoutNotifyingWebView)?
            .onBoundsSizeChanged = { [weak self] _ in
                Task { @MainActor in
                    self?.viewportCorrector?.boundsSizeChanged()
                }
            }
        // Defer the initial load until the view is attached
        // to a window with stable bounds (see
        // LayoutNotifyingWebView): a page that commits before
        // that keeps the default 980pt viewport, rendering
        // scaled down inside the sized view until scrolled.
        (webView as? LayoutNotifyingWebView)?
            .loadWhenAttachedAndSized(url)
        scheduleSlowLoadingNotice()
    }

    private func scheduleSlowLoadingNotice() {
        slowLoadingTask?.cancel()
        loadGeneration += 1
        let generation = loadGeneration
        isSlowLoading = false
        slowLoadingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, !Task.isCancelled,
                  generation == self.loadGeneration,
                  !self.hasLoaded, self.loadError == nil else { return }
            self.isSlowLoading = true
        }
    }

    private func finishLoadingNotice() {
        slowLoadingTask?.cancel()
        slowLoadingTask = nil
        isSlowLoading = false
    }

    /// Load a specific page (compare sheet's return-to-page).
    func load(_ url: URL) {
        loadError = nil
        hasLoaded = false
        currentURL = url
        scheduleSlowLoadingNotice()
        webView.load(URLRequest(url: url))
    }

    /// Probe for the 980pt-viewport shrink and correct it
    /// (see ViewportShrinkCorrector). Returns true when it
    /// reloaded the page; the reload's own commit/finish
    /// re-runs the check and the reveal.
    @MainActor
    @discardableResult
    func correctViewportIfNeeded() async -> Bool {
        await viewportCorrector?.correctIfNeeded() ?? false
    }

    /// Mirror the web view's navigation state via KVO instead of
    /// only in didFinish: SPA routers (다모앙) navigate with
    /// pushState and same-document moves never fire didFinish, so
    /// the back/forward buttons stayed disabled after in-page
    /// navigation even though the back-forward list had entries.
    /// url/title/isLoading ride along so the share sheet, the
    /// navigation title, and the progress bar follow SPA moves too.
    private func observeWebViewState() {
        webView.publisher(for: \.canGoBack)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.canGoBack = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.canGoForward)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.canGoForward = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.url)
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] url in
                guard let self, url != self.currentURL else {
                    return
                }
                self.currentURL = url
                // SPA pushState navigation fires no
                // didCommit/didFinish, so a shrink the new
                // route introduces would go unchecked;
                // delayed probes cover it.
                Task { @MainActor in
                    self.viewportCorrector?
                        .scheduleDelayedChecks()
                }
            }
            .store(in: &cancellables)
        webView.publisher(for: \.title)
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.pageTitle = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.isLoading)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.isLoading = $0 }
            .store(in: &cancellables)
    }

    private static let backgroundScript = #"""
    (function(){var dark=window.matchMedia&&window.matchMedia('(prefers-color-scheme: dark)').matches;
    var st=document.createElement('style');
    st.textContent='html{background:'+(dark?'#000':'#fff')+'!important;color-scheme:'+(dark?'dark':'light')+'}';
    (document.head||document.documentElement).appendChild(st);})();
    """#

    /// Reader mode: also hide site chrome from the first paint, so
    /// hiding it at documentEnd doesn't shift content down/up.
    private static let readerBackgroundScript = #"""
    (function(){var dark=window.matchMedia&&window.matchMedia('(prefers-color-scheme: dark)').matches;
    var st=document.createElement('style');
    st.textContent='html{background:'+(dark?'#000':'#fff')+'!important;color-scheme:'+(dark?'dark':'light')+'}';
    (document.head||document.documentElement).appendChild(st);
    if(window.__commuseReaderEnabled===false) return;
    var hide=document.createElement('style');hide.id='commuse-reader-paint';
    hide.textContent='header,footer,aside,.snb-backdrop-left{display:none!important}'
      +'html,body{padding-top:0!important;margin-top:0!important}';
    (document.head||document.documentElement).appendChild(hide);})();
    """#

    static func jsStringLiteral(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
        return "'\(escaped)'"
    }

    /// Minimum-size floor, installed once per page. Raises only
    /// body-text elements whose computed size is below the
    /// floor — headings and already-large text keep their
    /// original size. A MutationObserver covers SPA content
    /// swaps (childList only, so our own style writes don't
    /// loop), but it must be incremental: restoring every
    /// raised element and re-raising it on each ad-driven DOM
    /// mutation shrinks then regrows the layout, and scroll
    /// anchoring ratchets the page a few points per cycle —
    /// the post kept creeping after one scroll. So already
    /// raised elements are left untouched; a full restore
    /// happens only when the floor value itself changes
    /// (lowering the setting still works). Elements already
    /// measured at or above the floor are marked checked, so
    /// ad-driven mutations don't remeasure the whole document
    /// (getComputedStyle forces layout, which stutters a
    /// scroll in progress) on every batch; marks clear with
    /// the restore when the floor changes, and newly added
    /// nodes are still measured. Tradeoff: an element the
    /// site later shrinks in place, without replacing the
    /// node, keeps its checked mark — class changes were
    /// never observed anyway, only caught by incidental
    /// full rescans. Mutation-driven passes also wait for
    /// scroll idle and anchor-compensate, so raising late
    /// content never moves what the reader is looking at.
    private static let minFontScript = #"""
    (function(){
    if(window.__commuseMinFont) return;
    var min=0, appliedMin=0, busy=false, timer=null;
    var touching=false, lastScrollAt=0;
    document.addEventListener('touchstart',function(){touching=true;},{passive:true});
    document.addEventListener('touchend',function(){touching=false;},{passive:true});
    document.addEventListener('touchcancel',function(){touching=false;},{passive:true});
    document.addEventListener('scroll',function(){lastScrollAt=Date.now();},{passive:true});
    function restore(){
      document.querySelectorAll('[data-commuse-min-font]').forEach(function(el){
        var orig=el.getAttribute('data-commuse-orig-font')||'';
        el.removeAttribute('data-commuse-min-font');
        el.removeAttribute('data-commuse-orig-font');
        if(orig){var p=orig.split('|');el.style.setProperty('font-size',p[0],p[1]||'');}
        else el.style.removeProperty('font-size');
      });
      document.querySelectorAll('[data-commuse-min-checked]').forEach(function(el){
        el.removeAttribute('data-commuse-min-checked');
      });
    }
    function captureAnchor(){
      if(window.scrollY<=0) return null;
      var el=document.elementFromPoint(window.innerWidth/2,4);
      if(!el||el===document.body||el===document.documentElement) return null;
      return {el:el,top:el.getBoundingClientRect().top};
    }
    function apply(fromMutation){
      if(busy||!document.body) return;
      if(fromMutation&&(touching||Date.now()-lastScrollAt<250)){
        clearTimeout(timer); timer=setTimeout(function(){apply(true);},250);
        return;
      }
      busy=true;
      var anchor=captureAnchor();
      if(min!==appliedMin){ restore(); appliedMin=min; }
      if(min>0){
        document.querySelectorAll('body,p,li,td,th').forEach(function(el){
          if(el.hasAttribute('data-commuse-min-font')
             ||el.hasAttribute('data-commuse-min-checked')) return;
          var size=parseFloat(getComputedStyle(el).fontSize);
          if(size>0&&size<min){
            el.setAttribute('data-commuse-orig-font',
              el.style.getPropertyValue('font-size')+'|'
              +el.style.getPropertyPriority('font-size'));
            el.setAttribute('data-commuse-min-font','1');
            el.style.setProperty('font-size',min+'px','important');
          } else if(size>=min){
            el.setAttribute('data-commuse-min-checked','1');
          }
        });
      }
      if(anchor&&anchor.el.isConnected){
        var delta=anchor.el.getBoundingClientRect().top-anchor.top;
        if(Math.abs(delta)>0.5) window.scrollBy(0,delta);
      }
      busy=false;
    }
    window.__commuseMinFont=function(px){
      min=px||0; apply(false);
    };
    new MutationObserver(function(){
      if(min<=0) return;
      clearTimeout(timer); timer=setTimeout(function(){apply(true);},150);
    }).observe(document.documentElement,{childList:true,subtree:true});
    })();
    """#

    /// Swap the typography override style in place. Removed
    /// entirely when reader mode is off or every axis is back
    /// at the site default. Unchanged payloads are skipped
    /// unless forced (new document, reader toggle), where
    /// the page has not seen the current settings yet.
    func applyReaderFont(force: Bool = false) {
        guard readerMode else { return }
        let css = readerEnabled
            ? ReaderFontSettings.css(theme: theme) : nil
        let minSize = readerEnabled
            ? (ReaderFontSettings.minFontSize(theme: theme) ?? 0) : 0
        let faceScript = readerEnabled
            ? ReaderFontSettings.fontFaceScript(theme: theme)
            : nil
        if !force, css == lastReaderCSS,
           minSize == lastReaderMinSize,
           faceScript?.hashValue == lastReaderFaceHash {
            return
        }
        lastReaderCSS = css
        lastReaderMinSize = minSize
        lastReaderFaceHash = faceScript?.hashValue
        var js = Self.minFontScript
            + "window.__commuseMinFont(\(minSize));"
        if let faceScript {
            js += faceScript
        }
        if let css {
            js += "(function(){var st=document.getElementById('commuse-reader-font');"
                + "if(!st){st=document.createElement('style');st.id='commuse-reader-font';"
                + "(document.head||document.documentElement).appendChild(st);}"
                + "st.textContent=" + Self.jsStringLiteral(css) + ";})();"
        } else {
            js += "(function(){var st=document.getElementById('commuse-reader-font');"
                + "if(st)st.remove();})();"
        }
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func goBack() {
        loadError = nil
        webView.goBack()
    }
    func goForward() {
        loadError = nil
        webView.goForward()
    }
    func reload() {
        loadError = nil
        scheduleSlowLoadingNotice()
        if webView.url == nil {
            hasLoaded = false
            webView.load(URLRequest(url: currentURL))
        } else {
            webView.reload()
        }
    }

    /// Visible text of the loaded post page, for Ask AI: the
    /// AI receiving the question often cannot fetch the post
    /// URL itself (no browsing, or the site blocks its
    /// datacenter IP), so the app extracts the body it already
    /// rendered — logged-in session, SPA content and all — and
    /// sends the text with the question. `innerText` is the
    /// rendered text, so reader-mode-hidden chrome is already
    /// excluded; visible images contribute alt text + URL
    /// (an image-only post would otherwise extract to almost
    /// nothing). Capped so share sheets / web composers accept
    /// it; nil when the page yields no usable text, and the
    /// caller falls back to title + URL only.
    func extractPostText() async -> String? {
        let js = #"""
        (function(){
          if(!document.body) return "";
          var text=document.body.innerText||"";
          var imgs=Array.from(document.images||[]).filter(function(img){
            var r=img.getBoundingClientRect();
            return r.width>=80&&r.height>=80&&img.src;
          }).slice(0,20).map(function(img){
            var alt=(img.alt||"").trim();
            return "- "+(alt?alt+" ":"")+img.src;
          });
          if(imgs.length) text+="\n\n[이미지]\n"+imgs.join("\n");
          return text;
        })();
        """#
        guard let raw = try? await webView.evaluateJavaScript(js) as? String
        else { return nil }
        var lines: [String] = []
        var blankRun = 0
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                blankRun += 1
                if blankRun == 1, !lines.isEmpty { lines.append("") }
            } else {
                blankRun = 0
                lines.append(trimmed)
            }
        }
        var text = lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 20 else { return nil }
        let cap = 12000
        if text.count > cap {
            text = String(text.prefix(cap)) + "\n…(이하 생략)"
        }
        return text
    }


    /// Body images of the loaded post, for Ask AI: many posts
    /// are a series of video captures with almost no text, so
    /// text extraction alone gives the AI nothing. Returns the
    /// downloaded image data (share-sheet attachment for
    /// Muse / ChatGPT / Claude apps) plus on-device OCR text
    /// (for web providers, whose composer only takes text).
    /// Visible, large images only — avatars, icons and ad
    /// creatives are filtered by size and reader-hidden
    /// ancestors; capped at 10 images / 8 MB each.
    func extractPostImages() async -> (images: [Data], ocr: String) {
        let results = await extractPostImageOCR()
        var ocr = results.enumerated().compactMap { index, result in
            result.text.isEmpty ? nil
                : "[이미지 \(index + 1) OCR]\n\(result.text)"
        }.joined(separator: "\n\n")
        if ocr.count > 8000 {
            ocr = String(ocr.prefix(8000)) + "\n…(이하 생략)"
        }
        return (results.map(\.imageData), ocr)
    }

    /// Per-image OCR of the post's body images, in page
    /// order. Same extraction as Ask AI; the reading sheet
    /// shows each image's text separately, so the mapping
    /// is kept instead of one combined string.
    func extractPostImageOCR() async -> [PostImageOCR] {
        let js = #"""
        (function(){
          var seen={}, out=[];
          Array.from(document.images||[]).forEach(function(img){
            var src=img.currentSrc||img.src;
            if(!src||src.indexOf("data:")===0)
              src=img.dataset.src||img.dataset.original
                ||img.dataset.lazySrc||src;
            if(!src||seen[src]) return;
            var r=img.getBoundingClientRect();
            if(r.width<200||r.height<120) return;
            var el=img, hidden=false;
            while(el){var st=getComputedStyle(el);
              if(st.display==="none"||st.visibility==="hidden"){hidden=true;break;}
              el=el.parentElement;}
            if(hidden) return;
            seen[src]=1; out.push(src);
          });
          return out.slice(0,10);
        })();
        """#
        guard let urls = try? await webView.evaluateJavaScript(js) as? [String]
        else { return [] }
        let cookies = await webView.configuration.websiteDataStore
            .httpCookieStore.allCookies()
        var results: [PostImageOCR] = []
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 12
        sessionConfiguration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: sessionConfiguration)
        defer { session.finishTasksAndInvalidate() }
        for string in urls {
            if Task.isCancelled { return results }
            guard let url = URL(string: string,
                                relativeTo: currentURL)?.absoluteURL,
                  url.scheme == "http" || url.scheme == "https"
            else { continue }
            var request = URLRequest(url: url)
            request.setValue(currentURL.absoluteString,
                             forHTTPHeaderField: "Referer")
            let host = url.host ?? ""
            let jar = cookies.filter {
                host == $0.domain || host.hasSuffix("." + $0.domain)
                    || $0.domain.hasPrefix(".")
                        && host.hasSuffix($0.domain)
            }
            for (field, value) in HTTPCookie.requestHeaderFields(with: jar) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            guard let (data, response) = try? await session
                    .data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  data.count <= 8_000_000,
                  CGImageSourceCreateWithData(data as CFData, nil) != nil
            else { continue }
            if Task.isCancelled { return results }
            let recognized = await Task.detached(priority: .userInitiated) {
                Self.recognizeText(in: data) ?? ""
            }.value
            if Task.isCancelled { return results }
            results.append(PostImageOCR(
                id: results.count,
                imageData: data,
                text: recognized))
        }
        return results
    }

    /// On-device OCR (Vision) for capture-series posts.
    private nonisolated static func recognizeText(in data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let observations = request.results else { return nil }
        let lines = observations.compactMap {
            $0.topCandidates(1).first?.string
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Toolbar toggle: apply/remove reader hiding in place, no
    /// reload. The reader script tags everything it hides, so
    /// turning it off restores the original page.
    func setReaderEnabled(_ enabled: Bool) {
        guard readerMode, enabled != readerEnabled else { return }
        readerEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: readerEnabledKey)
        var js = "window.__commuseReaderEnabled=\(enabled ? "true" : "false");"
            + "if(window.__commuseSetReader)window.__commuseSetReader(\(enabled ? "true" : "false"));"
        if let css = readerHideCSS {
            js += enabled
                ? "(function(){if(document.getElementById('commuse-ai-hide'))return;"
                    + "var st=document.createElement('style');st.id='commuse-ai-hide';st.textContent="
                    + Self.jsStringLiteral(css)
                    + ";(document.head||document.documentElement).appendChild(st);})();"
                : "(function(){var st=document.getElementById('commuse-ai-hide');"
                    + "if(st)st.remove();})();"
        }
        webView.evaluateJavaScript(js, completionHandler: nil)
        applyReaderFont(force: true)
    }

    /// Link routing in the post view: another post pushes a new
    /// reader view, another site opens in Safari, a same-site
    /// non-post page pushes a plain web view. Everything else —
    /// anchors, comment pagination, reaction buttons, redirects,
    /// form posts, iframe-internal navigation — stays in place.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // commuse://import tapped in the web view — directly, or
        // reached through a site's outlink redirect (다모앙 link
        // field counts the click, then redirects), which arrives
        // as a non-link navigation. Intercept before the
        // reader-mode / link-tap guards, in plain web views too;
        // letting WKWebView load our own scheme fails silently.
        if url.scheme?.lowercased() == "commuse" {
            decisionHandler(.cancel)
            onOpenLink?(.importConfig(url))
            return
        }
        guard readerMode, let onOpenLink else {
            decisionHandler(.allow)
            return
        }
        // Only user link taps (and new-window requests, e.g.
        // target=_blank / window.open from an ad) are routed.
        let isLinkTap = navigationAction.navigationType == .linkActivated
        let isNewWindow = navigationAction.targetFrame == nil
        guard isLinkTap || isNewWindow else {
            decisionHandler(.allow)
            return
        }
        // Navigation inside an iframe (ad creative loading its own
        // frame) is not a tap on the post; leave it alone. An ad
        // click-through has no target frame and is routed below.
        if let target = navigationAction.targetFrame, !target.isMainFrame {
            decisionHandler(.allow)
            return
        }
        guard let destination = Self.linkDestination(for: url, currentURL: currentURL) else {
            decisionHandler(.allow) // same page / anchor: in place
            return
        }
        decisionHandler(.cancel)
        onOpenLink(destination)
    }

    /// Classify a tapped link; nil means "navigate in place"
    /// (same page, anchor jump, or an internal scheme).
    static func linkDestination(for rawURL: URL, currentURL: URL) -> PostLinkDestination? {
        // 뽐뿌/오늘의유머 links inside a post can carry the same
        // 404-ing shapes as extracted post URLs; canonicalize
        // before classifying so they stay in-app as reader posts.
        let url = ForumService.canonicalURL(rawURL)
        guard let scheme = url.scheme?.lowercased() else { return nil }
        if ["about", "data", "blob", "javascript"].contains(scheme) { return nil }
        if scheme == "commuse" { return .importConfig(url) }
        guard scheme == "http" || scheme == "https" else {
            return .external(url) // tel:, mailto:, app schemes…
        }
        // Same page (anchor, comment-page query on the same post):
        // let the web view handle it.
        if url.path == currentURL.path,
           url.host == currentURL.host
            || (isDamoangHost(url.host) && isDamoangHost(currentURL.host)) {
            return nil
        }
        if isDamoangHost(url.host) {
            // Comment permalinks open in the post view too:
            // /{board}/{id}#c_{commentId} is already a post path;
            // /{board}/{id}/{commentId} (and …/comment/{commentId})
            // normalizes to that anchor form.
            if let commentPost = damoangCommentPostURL(url) {
                return .post(commentPost)
            }
            return isDamoangPostPath(url.path) ? .post(url) : .webPage(url)
        }
        if let host = url.host, host == currentURL.host {
            // Same community, other sites: a numeric post id in the
            // path or query reads as another post.
            return looksLikePost(url) ? .post(url) : .webPage(url)
        }
        return .external(url)
    }

    static func isDamoangHost(_ host: String?) -> Bool {
        guard let host else { return false }
        // damoa.ng is Damoang's own short-link host (the page
        // config's shortLinkHost): post link fields carry
        // https://damoa.ng/f/{id} (target=_blank), which
        // redirects to damoang.net/free/{id}. Without this the
        // tap classified as external and opened a Safari sheet
        // instead of pushing the linked post.
        return host == "damoang.net" || host.hasSuffix(".damoang.net")
            || host == "damoa.ng" || host.hasSuffix(".damoa.ng")
    }

    /// Damoang post URLs are /{board}/{numeric id} (query/fragment
    /// allowed, e.g. ?cpage=2#comment). Board lists (/free),
    /// aggregates (/empathy), and author pages are not posts.
    static func isDamoangPostPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.count == 2 else { return false }
        // /wrapped/2026 is a year-in-review page, not a post.
        if parts[0] == "wrapped" { return false }
        return parts[1].allSatisfy(\.isNumber)
    }

    /// Comment permalink variants that carry the comment id in the
    /// path — /{board}/{id}/{commentId} or
    /// /{board}/{id}/comment/{commentId} — rewritten to the
    /// canonical /{board}/{id}#c_{commentId} post URL (the form
    /// Damoang itself shares, e.g. /free/4331092#c_4331175), so
    /// the reader opens the post and scrolls to the comment.
    static func damoangCommentPostURL(_ url: URL) -> URL? {
        let parts = url.path.split(separator: "/")
        let commentID: Substring?
        if parts.count == 3, parts[1].allSatisfy(\.isNumber),
           parts[2].allSatisfy(\.isNumber) {
            commentID = parts[2]
        } else if parts.count == 4, parts[1].allSatisfy(\.isNumber),
                  parts[2] == "comment" || parts[2] == "comments",
                  parts[3].allSatisfy(\.isNumber) {
            commentID = parts[3]
        } else {
            commentID = nil
        }
        guard let commentID, parts[0] != "wrapped",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        components.path = "/\(parts[0])/\(parts[1])"
        components.fragment = "c_\(commentID)"
        return components.url
    }

    /// Link click caught by the injected JS before the site's SPA
    /// router could swallow it. Native re-classifies; a nil
    /// destination (same page) loads in place as the click would.
    func handleLinkMessage(_ message: WKScriptMessage) {
        guard readerMode, let href = message.body as? String,
              let url = URL(string: href) else { return }
        guard let destination = Self.linkDestination(for: url, currentURL: currentURL) else {
            webView.load(URLRequest(url: url))
            return
        }
        onOpenLink?(destination)
    }

    /// Capture-phase click interceptor: hands every real link to
    /// native routing, except same-page anchors/query changes
    /// (comment pagination) which the page handles itself.
    private static let linkInterceptScript = #"""
    (function(){
      if (window.__commuseLinkHook) return; window.__commuseLinkHook = true;
      document.addEventListener('click', function(e){
        var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
        if (!a || a.hasAttribute('download')) return;
        var url;
        try { url = new URL(a.href, location.href); } catch (_) { return; }
        if (url.protocol === 'javascript:' || url.protocol === 'data:'
            || url.protocol === 'blob:' || url.protocol === 'about:') return;
        var damoangHost = function(h){ return h === 'damoang.net' || h.endsWith('.damoang.net') || h === 'damoa.ng' || h.endsWith('.damoa.ng'); };
        var sameHost = url.hostname === location.hostname
          || (damoangHost(url.hostname) && damoangHost(location.hostname));
        if (sameHost && url.pathname === location.pathname) return;
        e.preventDefault();
        e.stopPropagation();
        window.webkit.messageHandlers.commuseLink.postMessage(url.href);
      }, true);
    })();
    """#

    private static func looksLikePost(_ url: URL) -> Bool {
        if let last = url.path.split(separator: "/").last,
           last.count >= 4, last.allSatisfy(\.isNumber) {
            return true
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return query.contains {
            ["no", "document_srl", "wr_id"].contains($0.name)
                && ($0.value?.allSatisfy(\.isNumber) ?? false)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        loadError = nil
        if !hasLoaded { scheduleSlowLoadingNotice() }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        loadError = nil
        if let url = webView.url { currentURL = url }
        if readerMode {
            // The documentStart seed carries the initial toggle
            // value; sync the current one before the documentEnd
            // reader script decides whether to hide.
            webView.evaluateJavaScript(
                "window.__commuseReaderEnabled=\(readerEnabled ? "true" : "false");"
                    + "if(window.__commuseSetReader)window.__commuseSetReader(\(readerEnabled ? "true" : "false"));",
                completionHandler: nil)
            // The documentStart font script seeds the initial
            // settings; sync the current ones (they may have
            // changed since this view was created).
            applyReaderFont(force: true)
        }
        // Reveal once the DOM is parsed (reader script applied,
        // dark background painted) — didFinish waits for ads and
        // feels slow; didCommit alone flashes white.
        Task { @MainActor in
            // Wait for DOM parsed plus a beat for reader-mode hiding
            // and first layout, so content doesn't shift on reveal.
            for _ in 0..<40 {
                if hasLoaded { return }
                let state = try? await webView.evaluateJavaScript("document.readyState") as? String
                if state == "interactive" || state == "complete" { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            // Fix a 980pt-viewport shrink before revealing, so
            // the scaled-down page is never shown. A reload
            // from here re-enters didCommit; the per-URL
            // budgets in the corrector stop any loop.
            if await correctViewportIfNeeded() {
                // Correction reloaded: its didCommit reveals.
                return
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
            hasLoaded = true
            finishLoadingNotice()
            // didFinish can wait on ads; start the delayed
            // shrink re-checks now (didFinish restarts them).
            viewportCorrector?.scheduleDelayedChecks()
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        pageTitle = webView.title ?? ""
        if let url = webView.url { currentURL = url }
        // Second chance for the viewport-shrink check, in
        // case the didCommit probe ran before the viewport
        // meta was parsed — before revealing, not after:
        // hasLoaded used to flip here unconditionally, so a
        // shrunk page was shown while its correction (or
        // the still-running didCommit one) was in flight.
        // Then delayed re-checks for a shrink that only
        // appears once the sheet settles or the SPA
        // hydrates. Budgets are per URL, so no loop.
        Task { @MainActor in
            if await correctViewportIfNeeded() {
                // Correction reloaded: its didCommit reveals.
                return
            }
            hasLoaded = true
            finishLoadingNotice()
            viewportCorrector?.scheduleDelayedChecks()
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        handleLoadFailure(error)
    }

    private func handleLoadFailure(_ error: Error) {
        let nsError = error as NSError
        // A superseding navigation cancels the previous one;
        // that is not a failure and must not reveal an error
        // (or the still-loading page) prematurely.
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorCancelled {
            return
        }
        isLoading = false
        hasLoaded = true
        finishLoadingNotice()
        loadError = error.localizedDescription
    }

    /// Spawn the web content process early so the first post opened
    /// after a cold start doesn't flash white while WebKit warms up.
    private static var warmedUp: WKWebView?
    static func warmUp() {
        guard warmedUp == nil else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.loadHTMLString("<html></html>", baseURL: nil)
        warmedUp = view
    }
}

#if os(iOS)
struct WebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel
    func makeUIView(context: Context) -> WKWebView { model.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#elseif os(macOS)
struct WebView: NSViewRepresentable {
    @ObservedObject var model: WebViewModel
    func makeNSView(context: Context) -> WKWebView { model.webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif

extension View {
    /// `.navigationBarTitleDisplayMode(.inline)` is iOS-only; on macOS this
    /// is a no-op and the default title style is used.
    @ViewBuilder
    func inlineTitleDisplayMode() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

extension WebViewModel {
    static let readerScript = #"""
(function(){
  if (window.__commuseReader) return; window.__commuseReader = true;
  function enabled(){ return window.__commuseReaderEnabled!==false; }
  // Scroll smoothness while ads load: once the reader touches
  // or wheels the page, nothing here may fight the scroll —
  // the top pin stops, layout-changing passes (hide/collapse/
  // fit) wait for scroll idle, height animations snap instead
  // of dragging content, and any height change above the
  // viewport is anchor-compensated so the line being read
  // stays put. A recorded anchor also lets us undo a shift
  // the site itself caused by inserting a late ad above.
  var interacted=false, touching=false, lastScrollAt=0;
  var recordedAnchor=null, anchorRecordTimer=null;
  function captureAnchor(){
    if(window.scrollY<=0) return null;
    var el=document.elementFromPoint(window.innerWidth/2,4);
    if(!el||el===document.body||el===document.documentElement) return null;
    if(el.closest&&el.closest('header,footer,aside')) return null;
    return {el:el,top:el.getBoundingClientRect().top,scrollY:window.scrollY,at:Date.now()};
  }
  function recordAnchor(){
    var a=captureAnchor();
    if(a) recordedAnchor=a;
  }
  function compensate(anchor){
    if(!anchor||!anchor.el.isConnected) return;
    if(anchor.el.dataset&&anchor.el.dataset.commuseHidden) return;
    var delta=anchor.el.getBoundingClientRect().top-anchor.top;
    if(Math.abs(delta)>0.5) window.scrollBy(0,delta);
    recordAnchor();
  }
  var siteShiftRaf=null;
  function compensateSiteShift(){
    if(siteShiftRaf) return;
    siteShiftRaf=requestAnimationFrame(function(){
      siteShiftRaf=null; compensateSiteShiftNow();
    });
  }
  function compensateSiteShiftNow(){
    // The site inserted/removed something above the viewport
    // since the anchor was recorded (late ad creative filling
    // or expanding a slot). Expected top accounts for how far
    // the reader scrolled meanwhile; the rest is the shift.
    var a=recordedAnchor;
    if(!a||!a.el.isConnected||window.scrollY<=0) return;
    if(Date.now()-(a.at||0)>4000) return;
    var expected=a.top-(window.scrollY-a.scrollY);
    var shift=a.el.getBoundingClientRect().top-expected;
    if(Math.abs(shift)>1) window.scrollBy(0,shift);
    recordAnchor();
  }
  function snapHeightAnimations(){
    // A collapse/fit transition already running would drag
    // content under the reader's finger; finish it now and
    // anchor-compensate the jump.
    var anchor=captureAnchor();
    var snapped=false;
    document.querySelectorAll('[data-commuse-collapsed],[data-commuse-fit]').forEach(function(el){
      if(el.style.getPropertyValue('transition')){
        el.style.removeProperty('transition'); snapped=true;
      }
    });
    if(snapped) compensate(anchor);
  }
  function markInteracted(){
    if(!interacted){ interacted=true; snapHeightAnimations(); recordAnchor(); }
  }
  document.addEventListener('touchstart',function(){
    touching=true; markInteracted();
  },{passive:true});
  document.addEventListener('touchmove',function(){
    markInteracted();
  },{passive:true});
  document.addEventListener('touchend',function(){
    touching=false; lastScrollAt=Date.now(); recordAnchor();
  },{passive:true});
  document.addEventListener('touchcancel',function(){
    touching=false; lastScrollAt=Date.now();
  },{passive:true});
  document.addEventListener('wheel',function(){
    markInteracted(); lastScrollAt=Date.now();
  },{passive:true});
  document.addEventListener('keydown',function(){ markInteracted(); });
  document.addEventListener('scroll',function(){
    lastScrollAt=Date.now();
    if(anchorRecordTimer) return;
    anchorRecordTimer=setTimeout(function(){
      anchorRecordTimer=null; recordAnchor();
      if(recordedAnchor) recordedAnchor.at=Date.now();
    },250);
  },{passive:true});
  function ensureStyle(){
    if(document.getElementById('commuse-reader-style')) return;
    var style=document.createElement('style'); style.id='commuse-reader-style';
    style.textContent='html,body{padding-top:0!important;margin-top:0!important}body{overflow-x:hidden!important}main,main>div{padding-top:0!important;margin-top:0!important}.dm-ad-row,.dm-mount{min-height:0!important}.dm-ad-row{margin-top:8px!important;margin-bottom:8px!important;padding-top:0!important;padding-bottom:0!important}.dm-display-frame,.dm-mplex-reserve{margin-top:0!important;margin-bottom:0!important}';
    (document.head||document.documentElement).appendChild(style);
  }
  // Tag everything hidden so the toolbar toggle can restore the
  // original page without a reload.
  function hide(el){
    if(!el) return;
    el.dataset.commuseHidden='1';
    el.style.setProperty('display','none','important');
  }
  function restore(){
    ['commuse-reader-style','commuse-reader-paint'].forEach(function(id){
      var st=document.getElementById(id); if(st) st.remove();
    });
    document.querySelectorAll('[data-commuse-hidden]').forEach(function(el){
      delete el.dataset.commuseHidden;
      el.style.removeProperty('display');
    });
    document.querySelectorAll('[data-commuse-collapsed]').forEach(uncollapse);
    document.querySelectorAll('[data-commuse-fit]').forEach(function(el){
      delete el.dataset.commuseFit;
      el.style.removeProperty('min-height');
      el.style.removeProperty('transition');
    });
  }
  function isAd(el){
    return el.matches && (el.matches('.dm-display-frame,.dm-mplex-reserve,ins.adsbygoogle,[id*="google_ads"]')
      || !!el.querySelector('.dm-display-frame,ins.adsbygoogle,iframe[src*="adfit"],iframe[src*="doubleclick"],[id*="google_ads"]'));
  }

  // Ad frames keep the site's reserved min-height so a late creative
  // fills the gap instead of pushing the post down. A slot that stays
  // empty collapses with a short height transition, not a jump.
  function smoothCollapse(el){
    if(el.dataset.commuseCollapsed) return;
    el.dataset.commuseCollapsed='1';
    var h=el.offsetHeight;
    el.style.setProperty('overflow','hidden','important');
    if(h>0&&!interacted){
      el.style.setProperty('height',h+'px','important');
      el.style.setProperty('min-height','0','important');
      void el.offsetHeight;
      el.style.setProperty('transition','height .35s ease','important');
      el.style.setProperty('height','0','important');
    } else {
      el.style.setProperty('height','0','important');
      el.style.setProperty('min-height','0','important');
    }
  }
  function uncollapse(el){
    delete el.dataset.commuseCollapsed;
    el.style.removeProperty('height'); el.style.removeProperty('min-height');
    el.style.removeProperty('overflow'); el.style.removeProperty('transition');
    el.style.removeProperty('display');
  }
  function damoang(){
    // Site chrome: fixed header, footer, sidebars, drawer, spacer.
    document.querySelectorAll('header,footer,aside,.snb-backdrop-left').forEach(hide);
    document.querySelectorAll('div.fixed').forEach(function(el){
      if(!el.querySelector('h1,#comments') && !isAd(el)) hide(el);
    });
    var main=document.querySelector('main');
    if(!main) return;
    // Header spacer + drawer siblings of the content column leave a
    // blank gap at top once the fixed header is hidden.
    var wrap=main.parentElement;
    while(wrap && wrap.id!=='app-root'){
      Array.prototype.forEach.call(wrap.children,function(el){
        if(el!==main && !el.contains(main) && !isAd(el)) hide(el);
      });
      if(wrap.classList && wrap.classList.contains('container')) break;
      wrap=wrap.parentElement;
    }
    // Board list below the post is a sibling of the post column.
    Array.prototype.forEach.call(main.children,function(el){
      if(!el.querySelector('h1') && !el.querySelector('#comments')) hide(el);
    });
    // Empty ad frames keep reserved height live (mobile ad slot etc.);
    // collapse until a creative actually loads, observer un-hides.
    document.querySelectorAll('.dm-display-frame,.dm-mplex-reserve').forEach(function(el){
      // Collapse by height, not display:none — ad loaders may skip
      // hidden slots entirely and never insert a creative.
      var creative=el.querySelector('iframe,img');
      if(creative){
        uncollapse(el);
        // Reserved height can exceed the creative; ease the frame
        // down to fit instead of leaving a blank gap.
        if(creative.offsetHeight>0 && el.offsetHeight>creative.offsetHeight+24
           && !el.dataset.commuseFit){
          el.dataset.commuseFit='1';
          if(!interacted) el.style.setProperty('transition','min-height .35s ease','important');
          el.style.setProperty('min-height',creative.offsetHeight+'px','important');
        }
      } else if(Date.now()-(window.__commuseStart||0) > 4000) {
        smoothCollapse(el);
      }
    });
    var column=main.querySelector(':scope > div');
    if(!column) return;
    Array.prototype.forEach.call(column.children,function(el){
      var keep = !!el.querySelector('h1') || el.id==='comments'
        || !!el.querySelector('#comments')
        || (isAd(el) && !!el.querySelector('.dm-display-frame,iframe[src*="adfit"]'));
      if(!keep){ hide(el); return; }
      // Mixed rows (author-activity + ad): keep only the ad parts.
      if(el.classList.contains('dm-ad-row')){
        Array.prototype.forEach.call(el.children,function(child){
          if(!isAd(child)) hide(child);
        });
        // Collapse the reserved gap when no ad actually loaded;
        // the observer re-runs, so a late ad un-collapses it.
        var loaded=el.querySelector('iframe,img');
        if(loaded || Date.now()-(window.__commuseStart||0) <= 4000) uncollapse(el); else smoothCollapse(el);
      }
    });
  }

  var genericSelectors=['header','footer','nav','aside','[role=banner]','[role=navigation]',
    '[role=contentinfo]','[role=complementary]','.header','.footer','.gnb','.lnb','.sidebar',
    '#header','#footer','#gnb','#sidebar','.navbar','.site-header','.site-footer',
    '.board_list','.board-list','.related','.recommend','.pagination','.quick_menu'];
  function generic(){
    genericSelectors.forEach(function(sel){
      var nodes; try{ nodes=document.querySelectorAll(sel); }catch(e){ return; }
      nodes.forEach(function(el){
        if(isAd(el)) return;
        if(el.closest && el.closest('article,[class*="comment"]')) return;
        var tag=el.tagName.toLowerCase();
        var semantic=(tag==='header'||tag==='footer'||tag==='nav'||tag==='aside');
        if(!semantic && el.querySelector('article,[class*="comment"],[class*="article"]')) return;
        hide(el);
      });
    });
  }

  // Comment permalinks land on the comment, not the top: resolve
  // #c_{id} / #comment-{id} (and the element ids sites actually
  // use) after reader hiding, and keep aligning while late ads /
  // comments settle instead of pinning to the top.
  function anchorTarget(){
    var h=location.hash;
    if(!h || h.length<2) return null;
    var id;
    try{ id=decodeURIComponent(h.slice(1)); }catch(e){ id=h.slice(1); }
    var el=document.getElementById(id);
    if(el) return el;
    var m=id.match(/^(?:c_|comment[-_]?)([0-9]+)$/);
    if(m){
      return document.getElementById('c_'+m[1])
        || document.getElementById('comment-'+m[1])
        || document.getElementById('comment_'+m[1])
        || document.querySelector('[data-comment-id="'+m[1]+'"]');
    }
    return null;
  }
  function scrollToAnchor(){
    var el=anchorTarget();
    if(!el) return false;
    el.scrollIntoView({block:'start'});
    return true;
  }
  window.__commuseStart = Date.now();
  setTimeout(function(){
    if(!enabled()) return;
    scheduleApply();
    if(!interacted) scrollToAnchor();
  }, 4200);
  function apply(){
    if(!enabled()) return;
    var anchor=captureAnchor();
    ensureStyle();
    if(location.hostname.endsWith('damoang.net')) damoang(); else generic();
    compensate(anchor);
  }
  var applyTimer=null;
  function scheduleApply(){
    // Layout-changing pass: never run it under a moving
    // finger or momentum scroll; wait for a quiet moment,
    // then apply once with anchor compensation.
    if(applyTimer) return;
    var wait=(touching||(interacted&&Date.now()-lastScrollAt<300))?300:0;
    applyTimer=setTimeout(function(){
      applyTimer=null;
      if(touching||(interacted&&Date.now()-lastScrollAt<300)){ scheduleApply(); return; }
      apply();
      if(!interacted) scrollToAnchor();
    },wait);
  }
  // Toolbar toggle entry point: re-apply hiding or restore the
  // original page, in place. Re-enabling restarts the observer
  // (it disconnects after the settle window) but does not pin
  // scroll — the reader is mid-page by then.
  window.__commuseSetReader=function(on){
    window.__commuseReaderEnabled=!!on;
    if(on){
      window.__commuseStart=Date.now();
      apply();
      startObserver();
    } else {
      restore();
    }
  };
  if(enabled()){
    apply();
    if(!scrollToAnchor()) window.scrollTo(0,0);
  } else {
    restore();
  }
  var pin=setInterval(function(){
    if(!enabled()||interacted){ clearInterval(pin); return; }
    if(Date.now()-window.__commuseStart>3000){ clearInterval(pin); return; }
    if(location.hash && location.hash.length>1){
      // Anchor (comment) link: hold the comment position while
      // layout settles; if the target hasn't rendered yet, wait
      // for it instead of pinning to the top.
      scrollToAnchor();
      return;
    }
    if(window.scrollY!==0) window.scrollTo(0,0);
  },200);
  var t=null;
  var observer=null;
  function startObserver(){
    if(observer) observer.disconnect();
    observer=new MutationObserver(function(){
      if(!enabled()) return;
      compensateSiteShift();
      var age=Date.now()-window.__commuseStart;
      if(age>6000&&!applyTimer){ observer.disconnect(); return; }
      if(age>30000){ observer.disconnect(); return; }
      if(t) return;
      t=setTimeout(function(){ t=null; scheduleApply(); },500);
    });
    observer.observe(document.documentElement,{childList:true,subtree:true});
  }
  startObserver();
})();
"""#
}

#if DEBUG
extension WebViewModel {
    /// Offline fixture for layout previews: a miniature of Damoang's
    /// post-page DOM (captured 2026-12-12) — fixed header, spacer,
    /// banners, tabs, post card, mixed author-activity/ad row, related
    /// posts, comments, trend widget, board list. Reader script runs
    /// against it exactly as on the live page, so gaps/bands can be
    /// checked in the preview canvas without network or login.
    convenience init(fixtureHTML: String, readerMode: Bool = true) {
        self.init(url: URL(string: "about:blank")!, readerMode: readerMode)
        webView.loadHTMLString(fixtureHTML, baseURL: URL(string: "https://www.damoang.net/free/0"))
    }

    static func damoangPostFixture(adLoaded: Bool) -> String {
        let ad = adLoaded
            ? "<div class='dm-display-frame' style='min-height:250px;background:#dde7f5'><img alt='ad' src='data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%22300%22 height=%22250%22><rect width=%22300%22 height=%22250%22 fill=%22%23b9cdf0%22/></svg>' style='width:100%;height:250px'></div>"
            : "<div class='dm-display-frame' style='min-height:250px'></div>"
        return """
        <html><head><meta name='viewport' content='width=device-width,initial-scale=1'>
        <style>body{font-family:-apple-system;margin:0}header{position:fixed;top:0;left:0;right:0;height:48px;background:#333;color:#fff}
        .card{border:1px solid #ddd;border-radius:12px;padding:16px;margin:12px}h1{font-size:20px}@media (prefers-color-scheme:dark){body{background:#000;color:#eee}.card{border-color:#333;background:#111}}</style></head>
        <body><div class='container'>
        <header>다모앙 헤더</header>
        <div style='height:48px'></div>
        <main><div class='mx-auto' style='padding-top:4px'>
        <div class='dm-mount' style='height:60px;background:#ffe9a8'>배너</div>
        <div>← 자유게시판 탭</div>
        <div class='dm-mount' style='height:40px;background:#ffd6d6'>마음메시지 배너</div>
        <div class='card'><h1>미리보기 게시물 제목입니다</h1>
        <p>작성자 · 12.13 10:00 · 조회 123 · 공감 4</p>
        <div id='economy-post-content'><p>본문 첫 문단입니다. 레이아웃 확인용 샘플 텍스트입니다.</p>
        <p>본문 둘째 문단입니다.</p>
        <p><a href='https://www.damoang.net/free/7902558'>다른 글 링크</a> ·
        <a href='https://www.damoang.net/free/7902558#c_2'>댓글 링크</a> ·
        <a href='https://www.damoang.net/free/7902559/2'>댓글 경로 링크</a> ·
        <a href='https://www.damoang.net/free'>게시판 링크</a> ·
        <a href='https://example.com/' target='_blank'>외부 링크</a></p></div>
        <div id='likes'>공감 버튼</div><div>공유 · 신고 · 화나요</div></div>
        <div class='dm-ad-row' style='min-height:280px;padding:24px 0'><div>작성자 최근 활동</div>\(ad)</div>
        <div><div class='dm-display-frame' style='height:60px;margin:16px 0'></div></div>
        <div class='card'><h2>관련 글</h2><ul><li>관련 글 1</li><li>관련 글 2</li></ul></div>
        <div style='height:600px'></div>
        <div id='comments' class='card'><h2>댓글 (2)</h2><p id='c_1'>댓글러1 · 좋은 글이네요</p><p id='c_2'>댓글러2 · 공감합니다</p></div>
        <div class='trend-reservation' style='height:120px;background:#eee'>지금 관심사 트렌드</div>
        <div class='dm-display-frame' style='min-height:100px;background:#dde7f5'><img alt='ad2' src='data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%22300%22 height=%22100%22><rect width=%22300%22 height=%22100%22 fill=%22%23b9cdf0%22/></svg>' style='width:100%;height:100px'></div>
        </div><div>게시판 목록 (글 목록)</div></main>
        <footer>푸터</footer>
        </div></body></html>
        """
    }
}

#Preview("Post reader — ad loaded") {
    WebView(model: WebViewModel(fixtureHTML: WebViewModel.damoangPostFixture(adLoaded: true)))
}

#Preview("Post reader — ad empty") {
    WebView(model: WebViewModel(fixtureHTML: WebViewModel.damoangPostFixture(adLoaded: false)))
}
#endif

#if DEBUG
#Preview("Post reader — live Damoang") {
    WebView(model: WebViewModel(
        url: URL(string: "https://www.damoang.net/free/7902558")!,
        readerMode: true))
}
#endif
