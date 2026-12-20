import UIKit
import UniformTypeIdentifiers

/// Share-sheet entry point: Commuse appears when another app
/// shares a web URL, plain text (e.g. a commuse://import link),
/// or a .json config file. The extension itself only forwards
/// to the host app through its commuse:// scheme — no App Group
/// or shared container needed, and nothing is applied until the
/// user confirms in the app (import preview / page opens).
final class ShareViewController: UIViewController {
    private let label = UILabel()
    private var didForward = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = NSLocalizedString("Commuse에서 여는 중…", comment: "Share extension opening")
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 16),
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
        // Prefer a config file, then a URL, then text.
        for provider in providers {
            if let data = await loadFileData(provider),
               let url = Self.shareFileURL(data: data) {
                openHostApp(url)
                return
            }
        }
        for provider in providers {
            if let shared = await loadURL(provider),
               let url = Self.hostURL(forShared: shared) {
                openHostApp(url)
                return
            }
        }
        for provider in providers {
            if let text = await loadText(provider),
               let url = Self.hostURL(forText: text) {
                openHostApp(url)
                return
            }
        }
        label.text = NSLocalizedString("공유된 URL이나 설정 파일을 찾지 못했습니다.", comment: "Share extension error")
        let close = UIButton(type: .system)
        close.setTitle(NSLocalizedString("닫기", comment: "Close button"), for: .normal)
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)
        NSLayoutConstraint.activate([
            close.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            close.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 48),
        ])
    }

    @objc private func closeTapped() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    // MARK: - Attachment loading

    private func loadFileData(_ provider: NSItemProvider) async -> Data? {
        let json = UTType.json.identifier
        guard provider.hasItemConformingToTypeIdentifier(json) else { return nil }
        let item = try? await provider.loadItem(forTypeIdentifier: json)
        if let data = item as? Data { return data }
        if let url = item as? URL, url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }
        return nil
    }

    private func loadURL(_ provider: NSItemProvider) async -> URL? {
        let type = UTType.url.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else { return nil }
        let item = try? await provider.loadItem(forTypeIdentifier: type)
        if let url = item as? URL { return url }
        if let data = item as? Data,
           let string = String(data: data, encoding: .utf8) {
            return URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines))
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

    /// A shared .json config file (v2 script configs included):
    /// carried as base64url in commuse://share?file=… so the app
    /// treats it as a file import (preview gate), not a deep
    /// link. Capped at 1 MB, well above the 64 KB script limit.
    private static func shareFileURL(data: Data) -> URL? {
        guard !data.isEmpty, data.count <= 1024 * 1024 else { return nil }
        let payload = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "commuse://share?file=\(payload)")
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
        // A commuse://import link embedded in shared text.
        if let range = trimmed.range(of: "commuse://[^\\s]+",
                                      options: .regularExpression),
           let url = URL(string: String(trimmed[range])) {
            return url
        }
        if let range = trimmed.range(of: "https?://[^\\s]+",
                                      options: .regularExpression),
           let url = URL(string: String(trimmed[range])) {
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
                open(current, selector, url, [:]) { [weak self] _ in
                    self?.extensionContext?.completeRequest(returningItems: nil)
                }
                return
            }
            responder = current.next
        }
        // No UIApplication in the chain: last resort.
        extensionContext?.open(url) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
    }
}
