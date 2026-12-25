import UIKit
import Compression
import UniformTypeIdentifiers

/// Share-sheet entry point: Commuse appears when another app
/// shares a web URL, plain text (e.g. a commuse://import link),
/// or a .json config file. The extension itself only forwards
/// to the host app through its commuse:// scheme — no App Group
/// or shared container needed, and nothing is applied until the
/// user confirms in the app (import preview / page opens).
final class ShareViewController: UIViewController {
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retryButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private var didForward = false
    private var pendingHostURL: URL?

    /// Shared-file cap. A theme file embedding custom fonts
    /// can reach ~5.6 MB of JSON (4 MB of font data,
    /// base64-encoded); 8 MB covers that with headroom.
    /// The payload is zlib-compressed before it rides the
    /// commuse:// URL (see shareFileURL), so the URL stays
    /// far shorter than the file.
    static let maxSharedFileBytes = 8 * 1024 * 1024

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = NSLocalizedString("Commuse에서 여는 중…", comment: "Share extension opening")
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        for button in [retryButton, closeButton] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .body)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.translatesAutoresizingMaskIntoConstraints = false
            button.isHidden = true
            view.addSubview(button)
        }
        retryButton.setTitle(
            NSLocalizedString("다시 시도", comment: "Retry button"),
            for: .normal)
        retryButton.addTarget(self, action: #selector(retryTapped),
                              for: .touchUpInside)
        closeButton.setTitle(
            NSLocalizedString("닫기", comment: "Close button"),
            for: .normal)
        closeButton.addTarget(self, action: #selector(closeTapped),
                              for: .touchUpInside)
        view.addSubview(label)
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 16),
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 24),
            retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            closeButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            closeButton.topAnchor.constraint(equalTo: retryButton.bottomAnchor, constant: 8),
            closeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didForward else { return }
        didForward = true
        Task { await forward() }
    }

    private func forward() async {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem])?
            .flatMap { $0.attachments ?? [] } ?? []
        // Prefer a config file, then a URL, then text. A
        // config-like file that is oversized or invalid is
        // reported as rejected — never silently replaced by
        // also sharing a webpage instead.
        for provider in providers {
            switch await loadFileData(provider) {
            case .data(let data):
                if let url = Self.shareFileURL(data: data) {
                    openHostApp(url)
                    return
                }
                showError(NSLocalizedString(
                    "공유된 설정 파일을 가져올 수 없습니다.",
                    comment: "Share extension invalid config file"))
                return
            case .rejected(let message):
                showError(message)
                return
            case .none:
                continue
            }
        }
        for provider in providers {
            if let shared = await loadURL(provider) {
                if let rejection = Self.rejectionMessage(forShared: shared) {
                    showError(rejection)
                    return
                }
                if let url = Self.hostURL(forShared: shared) {
                    openHostApp(url)
                    return
                }
            }
        }
        for provider in providers {
            if let text = await loadText(provider),
               let url = Self.hostURL(forText: text) {
                openHostApp(url)
                return
            }
        }
        showError(NSLocalizedString(
            "공유된 URL이나 설정 파일을 찾지 못했습니다.",
            comment: "Share extension error"))
    }

    private func showError(_ message: String,
                           retryURL: URL? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.label.text = message
            self.pendingHostURL = retryURL
            self.retryButton.isHidden = retryURL == nil
            self.closeButton.isHidden = false
        }
    }

    @objc private func retryTapped() {
        guard let pendingHostURL else { return }
        spinner.startAnimating()
        retryButton.isHidden = true
        closeButton.isHidden = true
        label.text = NSLocalizedString(
            "Commuse에서 여는 중…",
            comment: "Share extension opening")
        openHostApp(pendingHostURL)
    }

    @objc private func closeTapped() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    // MARK: - Attachment loading

    private enum FileLoadResult {
        case data(Data)
        case rejected(String)
        case none
    }

    private func loadFileData(_ provider: NSItemProvider) async -> FileLoadResult {
        // Some apps share a .json file under a generic data
        // type instead of public.json, so accept any
        // registered type conforming to JSON or data and
        // check the content is a JSON object before using
        // it (a shared web URL also conforms to data). An
        // explicitly JSON-typed (or .json-named) attachment
        // that fails those checks is a rejected config
        // file, not a reason to fall through to a webpage.
        let explicitJSON = provider.registeredTypeIdentifiers.contains {
            UTType($0)?.conforms(to: .json) == true
        } || provider.suggestedName?.lowercased()
            .hasSuffix(".json") == true
        let candidates = provider.registeredTypeIdentifiers.filter {
            guard let type = UTType($0) else { return false }
            return type.conforms(to: .json) || type.conforms(to: .data)
        }
        for identifier in candidates {
            guard let data = await loadData(provider, identifier)
            else { continue }
            if data.count > Self.maxSharedFileBytes {
                if explicitJSON || Self.looksLikeJSONObject(data) {
                    return .rejected(NSLocalizedString(
                        "공유된 파일이 너무 큽니다. 8MB 이하 파일만 가져올 수 있습니다.",
                        comment: "Share extension oversized file"))
                }
                continue
            }
            if Self.looksLikeJSONObject(data) {
                return .data(data)
            }
            if explicitJSON {
                return .rejected(NSLocalizedString(
                    "공유된 설정 파일이 올바른 JSON이 아닙니다.",
                    comment: "Share extension invalid JSON file"))
            }
        }
        return .none
    }

    private func loadData(_ provider: NSItemProvider,
                          _ identifier: String) async -> Data? {
        // File representation first: it hands over a real
        // file, which is how multi-megabyte theme files
        // with embedded fonts arrive.
        if let data = await withCheckedContinuation({ continuation in
            _ = provider.loadFileRepresentation(
                forTypeIdentifier: identifier) { url, _ in
                continuation.resume(
                    returning: url.flatMap { try? Data(contentsOf: $0) })
            }
        }) {
            return data
        }
        let item = try? await provider.loadItem(
            forTypeIdentifier: identifier)
        if let data = item as? Data { return data }
        if let url = item as? URL, url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }
        return nil
    }

    private static func looksLikeJSONObject(_ data: Data) -> Bool {
        data.first { !$0.isWhitespaceByte } == UInt8(ascii: "{")
    }

    private func loadURL(_ provider: NSItemProvider) async -> URL? {
        let type = UTType.url.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else { return nil }
        let item = try? await provider.loadItem(forTypeIdentifier: type)
        if let url = item as? URL { return url }
        if let data = item as? Data,
           let string = String(data: data, encoding: .utf8) {
            return URL(string: Self.trimmingTrailingPunctuation(
                string.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return nil
    }

    private func loadText(_ provider: NSItemProvider) async -> String? {
        let type = UTType.plainText.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else { return nil }
        let item = try? await provider.loadItem(forTypeIdentifier: type)
        if let text = item as? String { return text }
        if let data = item as? Data {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }

    // MARK: - Host-app URLs

    /// A shared .json file (site config, theme, pack, or
    /// bundle): carried in commuse://share?file=… so the
    /// app treats it as a file import (preview gate), not
    /// a deep link. The JSON is zlib-compressed and marked
    /// with a "z." prefix when that wins — a theme with
    /// embedded fonts is mostly base64, which compresses
    /// back toward the font size and keeps the URL
    /// deliverable. Plain payloads (older builds) still
    /// parse in the app.
    private static func shareFileURL(data: Data) -> URL? {
        guard !data.isEmpty, data.count <= maxSharedFileBytes
        else { return nil }
        if let compressed = zlibCompress(data),
           compressed.count < data.count {
            return URL(string: "commuse://share?file=z."
                + base64URL(compressed))
        }
        return URL(string: "commuse://share?file="
            + base64URL(data))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Raw-deflate compression via the Compression
    /// framework (COMPRESSION_ZLIB emits no zlib wrapper);
    /// the app's decoder accepts this form.
    private static func zlibCompress(_ input: Data) -> Data? {
        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0, state: nil)
        guard compression_stream_init(
            &stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB)
            == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }
        var output = Data()
        let chunkSize = 64 * 1024
        let chunk = UnsafeMutablePointer<UInt8>
            .allocate(capacity: chunkSize)
        defer { chunk.deallocate() }
        var status = COMPRESSION_STATUS_OK
        input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress
                ?? UnsafePointer<UInt8>(bitPattern: 1)!
            stream.src_size = input.count
            repeat {
                stream.dst_ptr = chunk
                stream.dst_size = chunkSize
                status = compression_stream_process(
                    &stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(chunk, count: produced)
                }
            } while status == COMPRESSION_STATUS_OK
        }
        guard status == COMPRESSION_STATUS_END else { return nil }
        return output
    }

    /// Why a shared file URL cannot be imported, when it is
    /// a config-like (.json) file; nil for ordinary URLs.
    private static func rejectionMessage(forShared url: URL) -> String? {
        guard url.isFileURL,
              url.pathExtension.lowercased() == "json" else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            return NSLocalizedString(
                "공유된 설정 파일을 읽을 수 없습니다.",
                comment: "Share extension unreadable config file")
        }
        if data.count > maxSharedFileBytes {
            return NSLocalizedString(
                "공유된 파일이 너무 큽니다. 8MB 이하 파일만 가져올 수 있습니다.",
                comment: "Share extension oversized file")
        }
        if !looksLikeJSONObject(data) {
            return NSLocalizedString(
                "공유된 설정 파일이 올바른 JSON이 아닙니다.",
                comment: "Share extension invalid JSON file")
        }
        return nil
    }

    /// Strip sentence punctuation a shared link picked up
    /// from surrounding prose ("…링크예요: commuse://…." or
    /// "(https://…)"), keeping balanced brackets that are
    /// part of the URL itself.
    static func trimmingTrailingPunctuation(_ text: String) -> String {
        var result = text
        let trailing: Set<Character> = [
            ".", ",", ";", ":", "!", "?", "'", "\"",
            "。", "，", "；", "：", "！", "？", "」", "』", "〉", "》",
        ]
        while let last = result.last {
            if trailing.contains(last) {
                result.removeLast()
            } else if last == ")",
                      result.filter({ $0 == "(" }).count
                        < result.filter({ $0 == ")" }).count {
                result.removeLast()
            } else if last == "]",
                      result.filter({ $0 == "[" }).count
                        < result.filter({ $0 == "]" }).count {
                result.removeLast()
            } else if last == "}",
                      result.filter({ $0 == "{" }).count
                        < result.filter({ $0 == "}" }).count {
                result.removeLast()
            } else {
                break
            }
        }
        return result
    }

    private static func hostURL(forShared url: URL) -> URL? {
        if url.scheme == "commuse" { return url }
        if url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard url.pathExtension.lowercased() == "json",
                  let data = try? Data(contentsOf: url) else { return nil }
            return shareFileURL(data: data)
        }
        guard url.scheme == "http" || url.scheme == "https" else { return nil }
        var components = URLComponents()
        components.scheme = "commuse"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        return components.url
    }

    private static func hostURL(forText text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") {
            return shareFileURL(data: Data(trimmed.utf8))
        }
        // Fenced JSON, as chat AIs return it.
        if let fence = trimmed.range(
            of: "```(?:json)?\\s*([\\s\\S]*?)\\s*```",
            options: .regularExpression) {
            let fenced = String(trimmed[fence])
            if let start = fenced.firstIndex(of: "{"),
               let end = fenced.lastIndex(of: "}"), start < end {
                let json = String(fenced[start...end])
                if let url = shareFileURL(data: Data(json.utf8)) {
                    return url
                }
            }
        }
        // A commuse://import link embedded in shared text.
        if let range = trimmed.range(of: "commuse://[^\\s]+",
                                      options: .regularExpression),
           let url = URL(string: trimmingTrailingPunctuation(
               String(trimmed[range]))) {
            return url
        }
        if let range = trimmed.range(of: "https?://[^\\s]+",
                                      options: .regularExpression),
           let url = URL(string: trimmingTrailingPunctuation(
               String(trimmed[range]))) {
            return hostURL(forShared: url)
        }
        return nil
    }

    // MARK: - Opening the host app

    /// Share extensions cannot use UIApplication.shared; find
    /// the UIApplication instance in the responder chain and
    /// call openURL:options:completionHandler: on it. (Calling
    /// the legacy openURL: on the first responder that claims
    /// to handle it silently did nothing on iOS 27 — the sheet
    /// closed and the host app never opened.)
    private func finishOpening(_ url: URL, success: Bool) {
        if success {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            showError(NSLocalizedString(
                "Commuse를 열지 못했습니다. 다시 시도해 주세요.",
                comment: "Share extension open failed"),
                      retryURL: url)
        }
    }

    private func openHostApp(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if NSStringFromClass(type(of: current)) == "UIApplication" {
                let selector = sel_registerName("openURL:options:completionHandler:")
                typealias OpenURL = @convention(c) (
                    AnyObject, Selector, URL, [String: Any],
                    ((Bool) -> Void)?) -> Void
                let imp = current.method(for: selector)
                let open = unsafeBitCast(imp, to: OpenURL.self)
                open(current, selector, url, [:]) { [weak self] success in
                    self?.finishOpening(url, success: success)
                }
                return
            }
            responder = current.next
        }
        // No UIApplication in the chain: last resort.
        extensionContext?.open(url) { [weak self] success in
            self?.finishOpening(url, success: success)
        }
    }
}


private extension UInt8 {
    var isWhitespaceByte: Bool {
        self == 0x20 || self == 0x09 || self == 0x0A || self == 0x0D
    }
}
