import SwiftUI
import WebKit

/// Prototype: ChatGPT in an embedded web view for site-config
/// analysis. The login session persists in the default
/// WKWebsiteDataStore (cookies survive app restarts). The app
/// only fills the composer — sending is always the user's tap —
/// and watches the DOM for a config JSON in the reply, offering
/// the import preview when one appears. Selector failures and
/// blocked Google SSO fall back to copy/paste.
/// Which web chat to embed. Both share the fill/watch pattern;
/// they differ in URL, composer selectors, and login guidance
/// (Gemini is Google-account-only, so SSO blocking has no
/// email-login fallback).
enum AIWebChatService {
    case chatGPT, gemini
    var title: String { self == .chatGPT ? "ChatGPT (웹)" : "Gemini (웹)" }
    var url: URL {
        URL(string: self == .chatGPT
            ? "https://chatgpt.com/" : "https://gemini.google.com/app")!
    }
    var composerSelectors: [String] {
        self == .chatGPT
            ? ["#prompt-textarea", "div[contenteditable=\"true\"]", "textarea"]
            : ["rich-textarea .ql-editor", ".ql-editor",
               "div[contenteditable=\"true\"]", "textarea"]
    }
    var ssoGuidance: String {
        self == .chatGPT
            ? "Google 로그인이 임베디드 웹뷰에서 차단될 수 있습니다. 이메일 로그인이나 Safari에서 로그인한 뒤, 프롬프트 복사로 붙여넣어 주세요."
            : "Gemini는 Google 계정 로그인이 필요하고, 임베디드 웹뷰에서 차단될 수 있습니다. 차단되면 프롬프트를 복사해 Safari나 Gemini 앱에 붙여넣어 주세요."
    }
}

struct AIChatWebView: View {
    let service: AIWebChatService
    /// Text to place in the composer (analysis prompt,
    /// preview-failure feedback for the same conversation, or
    /// an Ask AI question about a post).
    let fillText: String
    /// Watch the reply for a config JSON (site analysis).
    /// Ask AI turns this off: the reply is just an answer to
    /// read, and the status text must not promise detection.
    var detectConfig: Bool = true
    /// Called with detected config JSON text from the reply.
    let onConfigDetected: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = AIChatWebModel()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                ZStack(alignment: .top) {
                    AIChatWebRepresentable(model: model, service: service)
                    if model.isLoading {
                        ProgressView().progressViewStyle(.linear)
                    }
                    if let loadError = model.loadError {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text("페이지를 불러오지 못했습니다")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text(LocalizedStringKey(loadError))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .textSelection(.enabled)
                            Button {
                                copied = false
                                model.pendingFill = fillText
                                model.reload()
                            } label: {
                                Label("다시 시도", systemImage: "arrow.clockwise")
                                    .frame(minHeight: 44)
                            }
                            .themedProminentButtonStyle()
                        }
                        .padding(24)
                        .frame(maxWidth: 420)
                        .background(.regularMaterial,
                                    in: RoundedRectangle(cornerRadius: 16))
                        .padding()
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                        #if os(iOS)
                        .background(Color(uiColor: .systemBackground)
                            .opacity(0.72))
                        #else
                        .background(Color(nsColor: .windowBackgroundColor)
                            .opacity(0.72))
                        #endif
                    }
                }
            }
            .navigationTitle(LocalizedStringKey(service.title))
            .copyToast()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        copied = false
                        model.pendingFill = fillText
                        model.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("새로고침")
                    Button {
                        copied = false
                        model.fillComposer(fillText, selectors: service.composerSelectors)
                    } label: {
                        Label("프롬프트 채우기", systemImage: "text.cursor")
                    }
                    Button {
                        copyToPasteboard(fillText)
                        copied = true
                    } label: {
                        Label(copied ? LocalizedStringKey("복사됨") : LocalizedStringKey("프롬프트 복사"),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
            }
            .onAppear {
                copied = false
                model.service = service
                model.detectConfig = detectConfig
                model.pendingFill = fillText
            }
            .onChange(of: fillText) { _, _ in copied = false }
            .onChange(of: model.loadError) { _, _ in copied = false }
            .onChange(of: model.detectedConfigJSON) { _, json in
                if let json { onConfigDetected(json) }
            }
            .confirmationDialog(
                "입력란에 이미 내용이 있습니다",
                isPresented: Binding(
                    get: { model.replaceConfirmationNeeded },
                    set: { model.replaceConfirmationNeeded = $0 }),
                titleVisibility: .visible) {
                Button("프롬프트로 교체", role: .destructive) {
                    model.confirmReplaceComposer(
                        fillText, selectors: service.composerSelectors)
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("입력란의 현재 내용을 프롬프트로 바꿀까요?")
            }
        }
    }

    @ViewBuilder
    private var statusBar: some View {
        if let status = model.status {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: status.isWarning
                      ? "exclamationmark.triangle" : "info.circle")
                Text(LocalizedStringKey(status.text)).font(.footnote)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(status.isWarning
                        ? Color.orange.opacity(0.15)
                        : Color.secondary.opacity(0.12))
        }
    }
}

struct AIWebFill: Identifiable {
    let service: AIWebChatService
    let text: String
    var id: String { "\(service.title)-\(text.hashValue)" }
}

struct AIChatStatus {
    var text: String
    var isWarning: Bool = false
}

@MainActor
final class AIChatWebModel: NSObject, ObservableObject {
    @Published var status: AIChatStatus? = AIChatStatus(
        text: "로그인 후 프롬프트가 자동으로 채워집니다. 전송은 직접 눌러 주세요.")
    @Published var detectedConfigJSON: String? = nil
    @Published var isLoading = true
    @Published var loadError: String?
    @Published var replaceConfirmationNeeded = false
    /// Fill attempted once the page (and composer) is ready.
    var pendingFill: String? = nil
    var service: AIWebChatService = .chatGPT
    /// False for Ask AI: no config detection in the reply.
    var detectConfig: Bool = true
    private var fillAttempts = 0
    weak var webView: WKWebView?

    func reload() {
        loadError = nil
        isLoading = true
        fillAttempts = 0
        if let webView, webView.url != nil {
            webView.reload()
        } else {
            webView?.load(URLRequest(url: service.url))
        }
    }

    func pageDidStart() {
        isLoading = true
        loadError = nil
    }

    func pageDidFail(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorCancelled {
            return
        }
        isLoading = false
        loadError = error.localizedDescription
        status = AIChatStatus(
            text: "페이지를 불러오지 못했습니다. 다시 시도하거나 프롬프트 복사로 붙여넣어 주세요.",
            isWarning: true)
    }

    func confirmReplaceComposer(_ text: String,
                                selectors: [String]? = nil) {
        replaceConfirmationNeeded = false
        fillComposer(text, selectors: selectors,
                     allowReplace: true)
    }

    /// Fill the composer. Automatic fills (and a first manual
    /// tap) never overwrite text already typed: they report
    /// "occupied" instead, and only an explicit confirmation
    /// replaces it.
    func fillComposer(_ text: String, selectors: [String]? = nil,
                      allowReplace: Bool = false,
                      automatic: Bool = false) {
        guard let webView else { return }
        let encoded = (try? JSONSerialization.data(
            withJSONObject: [text, selectors ?? service.composerSelectors,
                             allowReplace] as [Any]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\", [], false]"
        let js = """
        (() => {
          const text = \(encoded)[0];
          const allowReplace = \(encoded)[2];
          let el = null;
          for (const sel of \(encoded)[1]) {
            el = document.querySelector(sel);
            if (el) break;
          }
          if (!el) return 'no-composer';
          const existing = (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT')
            ? (el.value || '') : (el.innerText || el.textContent || '');
          if (!allowReplace && existing.trim() && existing.trim() !== text.trim()) {
            return 'occupied';
          }
          el.focus();
          if (el.tagName === 'TEXTAREA') {
            const setter = Object.getOwnPropertyDescriptor(
              window.HTMLTextAreaElement.prototype, 'value').set;
            setter.call(el, text);
            el.dispatchEvent(new Event('input', {bubbles: true}));
          } else {
            document.execCommand('selectAll', false, null);
            if (!document.execCommand('insertText', false, text)) {
              el.textContent = text;
              el.dispatchEvent(new InputEvent('input',
                {bubbles: true, inputType: 'insertText', data: text}));
            }
          }
          return 'filled';
        })()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                switch result as? String {
                case "filled":
                    self.status = AIChatStatus(
                        text: self.detectConfig
                            ? "프롬프트를 채웠습니다. 내용을 확인하고 전송을 눌러 주세요. 답에 설정 JSON이 나타나면 미리보기를 제안합니다."
                            : "프롬프트를 채웠습니다. 내용을 확인하고 전송을 눌러 주세요.")
                    self.pendingFill = nil
                case "occupied":
                    if automatic {
                        self.pendingFill = nil
                        self.status = AIChatStatus(
                            text: "입력란에 이미 내용이 있어 자동으로 채우지 않았습니다. 프롬프트 채우기를 누르면 교체 여부를 확인합니다.",
                            isWarning: true)
                    } else {
                        self.replaceConfirmationNeeded = true
                    }
                default:
                    self.status = AIChatStatus(
                        text: "입력란을 찾지 못했습니다. 로그인 상태인지 확인하거나, 프롬프트 복사로 붙여넣어 주세요.",
                        isWarning: true)
                    if automatic, self.pendingFill != nil,
                       self.fillAttempts < 6 {
                        self.fillAttempts += 1
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.2))
                            if let pending = self.pendingFill {
                                self.fillComposer(pending,
                                                  automatic: true)
                            }
                        }
                    }
                }
            }
        }
    }

    func pageDidFinish(url: URL?) {
        isLoading = false
        loadError = nil
        let host = url?.host ?? ""
        if host.contains("accounts.google.") {
            status = AIChatStatus(text: service.ssoGuidance,
                                  isWarning: true)
            return
        }
        guard let pendingFill, fillAttempts < 6 else { return }
        fillAttempts += 1
        // Composer may mount after load; retry briefly.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if self.pendingFill != nil {
                self.fillComposer(pendingFill, automatic: true)
            }
        }
    }

    func handleMessage(_ body: [String: Any]) {
        switch body["type"] as? String {
        case "config" where detectConfig:
            if let json = body["json"] as? String, !json.isEmpty {
                detectedConfigJSON = json
                status = AIChatStatus(
                    text: "설정 JSON을 감지했습니다. 미리보기를 확인해 주세요.")
            }
        case "fileLink" where detectConfig:
            status = AIChatStatus(
                text: "설정 파일 링크를 감지했습니다. 파일을 다운로드해 Commuse로 열어 주세요. (JSON 본문이 보이면 자동 감지도 됩니다.)")
        case "ssoBlocked":
            status = AIChatStatus(
                text: String(localized: "Google 로그인이 차단된 것으로 보입니다.") + " " + NSLocalizedString(service.ssoGuidance, comment: "SSO guidance"),
                isWarning: true)
        default:
            break
        }
    }

    /// DOM watcher: scans assistant code blocks for a config
    /// JSON (version + name + baseURL), and .commuse.json
    /// download links. Reports each distinct config once.
    static let watcherScript = """
    (() => {
      if (window.__commuseWatcher) return;
      window.__commuseWatcher = true;
      const seen = new Set();
      const scan = () => {
        try {
          const bodyText = document.body ? document.body.innerText : '';
          if (/browser or app may not be secure|안전하지 않을 수/.test(bodyText)
              && !seen.has('sso')) {
            seen.add('sso');
            window.webkit.messageHandlers.commuseAI
              .postMessage({type: 'ssoBlocked'});
          }
          document.querySelectorAll('pre code, pre, code-block, .code-block').forEach(el => {
            const text = (el.innerText || '').trim();
            if (text.length < 40 || text.length > 200000) return;
            const start = text.indexOf('{');
            const end = text.lastIndexOf('}');
            if (start < 0 || end <= start) return;
            const candidate = text.slice(start, end + 1);
            if (seen.has(candidate)) return;
            try {
              const obj = JSON.parse(candidate);
              if (obj && (((obj.version === 1 || obj.version === 2)
                  && typeof obj.name === 'string'
                  && typeof obj.baseURL === 'string')
                  || (obj.kind === 'commuse-theme'
                  && obj.theme && typeof obj.theme.name === 'string')
                  || (typeof obj.name === 'string'
                  && (typeof obj.accentHex === 'string'
                      || obj.screens || obj.components)))) {
                seen.add(candidate);
                window.webkit.messageHandlers.commuseAI
                  .postMessage({type: 'config', json: candidate});
              }
            } catch (e) {}
          });
          document.querySelectorAll('a[href]').forEach(a => {
            const href = a.href || '';
            if (/\\.commuse(-theme)?\\.json(\\?|$)/.test(href) && !seen.has(href)) {
              seen.add(href);
              window.webkit.messageHandlers.commuseAI
                .postMessage({type: 'fileLink', url: href});
            }
          });
        } catch (e) {}
      };
      new MutationObserver(() => scan())
        .observe(document.documentElement,
                 {childList: true, subtree: true, characterData: true});
      setInterval(scan, 3000);
      scan();
    })()
    """
}

#if os(iOS)
typealias AIChatWebRepresentableBase = UIViewRepresentable
#else
typealias AIChatWebRepresentableBase = NSViewRepresentable
#endif

struct AIChatWebRepresentable: AIChatWebRepresentableBase {
    @ObservedObject var model: AIChatWebModel
    let service: AIWebChatService

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    private func makeWebView(coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Default data store: cookies/session persist.
        config.websiteDataStore = .default()
        config.userContentController.addUserScript(WKUserScript(
            source: AIChatWebModel.watcherScript,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.add(coordinator, name: "commuseAI")
        let webView = LayoutNotifyingWebView(
            frame: LayoutNotifyingWebView.initialFrame,
            configuration: config)
        webView.navigationDelegate = coordinator
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/18.0 Mobile/15E148 Safari/604.1"
        model.webView = webView
        // Same 980pt-viewport shrink correction as the
        // post/compare web views: this view had the load
        // gate but no correction, so a shrunk ChatGPT/Gemini
        // page stayed shrunk. Bounds changes (sheet detent,
        // rotation) re-check after settling.
        let corrector = ViewportShrinkCorrector(webView: webView)
        coordinator.viewportCorrector = corrector
        webView.onBoundsSizeChanged = { _ in
            Task { @MainActor in corrector.boundsSizeChanged() }
        }
        // Defer the initial load until the view is attached
        // to a window with stable bounds: committing earlier
        // (zero frame, or a pre-attachment layout pass at the
        // final width) keeps the 980pt viewport and renders
        // scaled down until scrolled.
        webView.loadWhenAttachedAndSized(service.url)
        return webView
    }

    #if os(iOS)
    func makeUIView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }
    func updateUIView(_ webView: WKWebView, context: Context) {}
    #else
    func makeNSView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }
    func updateNSView(_ webView: WKWebView, context: Context) {}
    #endif

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate,
                             WKScriptMessageHandler {
        let model: AIChatWebModel
        var viewportCorrector: ViewportShrinkCorrector?
        init(model: AIChatWebModel) { self.model = model }

        func webView(_ webView: WKWebView,
                     didStartProvisionalNavigation navigation: WKNavigation!) {
            model.pageDidStart()
        }

        func webView(_ webView: WKWebView,
                     didCommit navigation: WKNavigation!) {
            Task { @MainActor in
                await viewportCorrector?.correctIfNeeded()
            }
        }

        func webView(_ webView: WKWebView,
                     didFail navigation: WKNavigation!,
                     withError error: Error) {
            model.pageDidFail(error)
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            model.pageDidFail(error)
        }

        func webView(_ webView: WKWebView,
                     didFinish navigation: WKNavigation!) {
            model.pageDidFinish(url: webView.url)
            Task { @MainActor in
                await viewportCorrector?.correctIfNeeded()
                viewportCorrector?.scheduleDelayedChecks()
            }
        }

        func userContentController(
            _ controller: WKUserContentController,
            didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any] {
                model.handleMessage(body)
            }
        }
    }
}
