import WebKit
import Foundation
import Security

/// Best-effort HTML extraction for community boards and posts.
/// Most sites have no official API, so this parses the links on a page
/// with URLSession + regex only. One exception: Damoang's own web app
/// calls a public JSON API for board posts, so pages 2+ of a Damoang
/// board are fetched from that API (see fetchDamoangPosts) — its HTML
/// ?page= is ignored by the site and returns homepage/widget HTML.
/// Everything degrades gracefully: callers show a loading state, then
/// an error with Retry, and curated fallback boards when extraction
/// finds too few forums.
final class ForumService {
    static let shared = ForumService()
    private init() {}

    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    // MARK: - Fetch

    func fetchHTML(urlString: String) async throws -> String {
        guard var url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        // 뽐뿌's mobile board pages (m.ppomppu.co.kr/bbs_list.php)
        // reject the app fetch (-1011 in preview, even with a
        // Referer) while its menu page loads. The desktop board
        // URLs are the same boards: bbs_list.php?id=X is
        // zboard/zboard.php?id=X, bbs_view.php is zboard/view.php.
        let isPpomppuBoard = url.host?.lowercased().hasSuffix("ppomppu.co.kr") == true
            && (url.path.contains("bbs_list.php") || url.path.contains("bbs_view.php")
                || url.path.contains("zboard.php") || url.path.contains("view.php"))
        if isPpomppuBoard, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.host = "www.ppomppu.co.kr"
            if components.path.contains("bbs_list.php") {
                components.path = "/zboard/zboard.php"
            } else if components.path.contains("bbs_view.php") {
                components.path = "/zboard/view.php"
            }
            if let rewritten = components.url { url = rewritten }
        }
        // 오늘의유머: www with an iPhone UA 302-redirects to plain
        // http://m.todayhumor.co.kr, and ATS blocks the downgrade
        // (-1022) — no ATS exception needed, because the mobile
        // host serves the same pages over https directly. Rewrite
        // any todayhumor fetch (including a stored www URL from
        // before this fix) to https on the mobile host. The mobile
        // paths also drop the desktop /board prefix: boards are
        // /list.php?table=, posts /view.php?table=&no= (the
        // /board/ forms 404 on the mobile host).
        if url.host?.lowercased().hasSuffix("todayhumor.co.kr") == true,
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = "https"
            components.host = "m.todayhumor.co.kr"
            if components.path == "/board/list.php" {
                components.path = "/list.php"
            } else if components.path == "/board/view.php" {
                components.path = "/view.php"
            }
            if let rewritten = components.url { url = rewritten }
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        // DCInside redirects gall.dcinside.com to the mobile site
        // (m.dcinside.com) for iPhone UAs; the mobile markup has
        // neither the gallery index nor the table rows the parsers
        // read, so its lists came back empty/garbage. A desktop UA
        // gets the gall pages the parsers were written against.
        let isDCInside = url.host?.lowercased().hasSuffix("dcinside.com") == true
        request.setValue(isDCInside || isPpomppuBoard
            ? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
            : userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("ko-KR,ko;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        // 뽐뿌 serves its menu page but 403s board pages fetched
        // without a same-site Referer (seen as -1011 in preview).
        if let scheme = url.scheme, let host = url.host {
            request.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return Self.decodeHTML(data, declaredEncoding: response.textEncodingName)
    }

    /// Decode a fetched page honoring its declared charset (the
    /// Content-Type header, else a <meta charset> in the first
    /// bytes). 뽐뿌 and other older Korean sites declare EUC-KR but
    /// actually serve windows-949 (UHC) bytes: syllables outside
    /// KS X 1001 make the strict EUC-KR decode fail wholesale, and
    /// the old code then fell through to Latin-1, garbling every
    /// Korean title in the AI structure summary / config preview.
    /// So Korean charsets decode as windows-949 first (a superset
    /// of EUC-KR), then strict EUC-KR, then a lossy windows-949
    /// scan that replaces only the undecodable bytes — never
    /// Latin-1 for a Korean page.
    static func decodeHTML(_ data: Data, declaredEncoding: String?) -> String {
        var charset = declaredEncoding?.lowercased()
        if charset == nil {
            // <meta charset="euc-kr"> / <meta http-equiv="Content-Type"
            // content="text/html; charset=euc-kr"> — ASCII-safe to scan
            // as Latin-1 before decoding the body.
            let head = String(decoding: data.prefix(8192), as: UTF8.self).lowercased()
            if let range = head.range(of: "charset=") {
                let rest = head[range.upperBound...].drop { $0 == "\"" || $0 == "'" || $0 == " " }
                charset = String(rest.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
            }
        }
        let koreanCharsets: Set<String> = [
            "euc-kr", "ks_c_5601-1987", "ksc5601", "korean",
            "windows-949", "uhc", "x-windows-949", "cp949",
        ]
        if let charset, koreanCharsets.contains(charset) {
            return decodeKorean(data)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        // Undeclared (or misdeclared UTF-8) non-UTF-8 page: Korean
        // sites are the common case here, so windows-949 before the
        // lossy Latin-1 fallback.
        let korean = decodeKorean(data)
        if korean.contains(where: { $0 >= "\u{AC00}" && $0 <= "\u{D7A3}" }) {
            return korean
        }
        return String(data: data, encoding: .isoLatin1) ?? korean
    }

    private static func koreanEncoding(_ cf: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(cf.rawValue)))
    }

    /// windows-949 first, strict EUC-KR second, lossy scan last.
    private static func decodeKorean(_ data: Data) -> String {
        let windows949 = koreanEncoding(.dosKorean)
        if let text = String(data: data, encoding: windows949) {
            return text
        }
        if let text = String(data: data, encoding: koreanEncoding(.EUC_KR)) {
            return text
        }
        // Lossy windows-949: ASCII passes through, a lead byte
        // (0x81–0xFE) plus a valid trail byte decodes as a pair,
        // anything else becomes U+FFFD. One bad byte must not
        // garble the whole page.
        let bytes = [UInt8](data)
        var result = ""
        result.reserveCapacity(bytes.count)
        var index = 0
        var runStart = 0
        func flushRun(upTo end: Int) {
            guard end > runStart else { return }
            let chunk = Data(bytes[runStart..<end])
            result += String(data: chunk, encoding: windows949)
                ?? String(decoding: chunk, as: UTF8.self)
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte < 0x80 {
                index += 1
                continue
            }
            let hasTrail = index + 1 < bytes.count
                && bytes[index + 1] >= 0x41 && bytes[index + 1] <= 0xFE
                && bytes[index + 1] != 0x7F
            if byte >= 0x81 && byte <= 0xFE && hasTrail,
               String(data: Data(bytes[index...index + 1]), encoding: windows949) != nil {
                index += 2
                continue
            }
            flushRun(upTo: index)
            result += "\u{FFFD}"
            index += 1
            runStart = index
        }
        flushRun(upTo: bytes.count)
        return result
    }

    // MARK: - Link parsing

    /// One anchor plus the structured bits around it. `segments` is the
    /// anchor's inner HTML split into cleaned text pieces (one per
    /// </span> / </div> / </td> / </li> boundary) — on Damoang a post row
    /// anchor is e.g. ["187" (likes), "자유" (board), "부럽네요 후원금 ㅜㅜ"
    /// (title)], and on a board page further spans carry author, date and
    /// views. `followingText` is the plain text of the ~600 HTML characters
    /// right after the </a>, for table-based boards (Gnuboard etc.) where
    /// author / date / views sit in cells outside the title link.
    struct RichLink {
        let title: String
        let url: String
        let segments: [String]
        let followingText: String
        let avatarURL: String?
        /// The anchor's raw inner HTML, kept for sites whose rows carry
        /// class-hooked fields the segment classifier would mangle
        /// (Clien's mobile rows — see clienMobilePost).
        let innerHTML: String
    }

    func parseLinks(html: String, baseURL: URL) -> [(title: String, url: String)] {
        parseRichLinks(html: html, baseURL: baseURL).map { (title: $0.title, url: $0.url) }
    }

    func parseRichLinks(html: String, baseURL: URL) -> [RichLink] {
        var results: [RichLink] = []
        let pattern = "<a\\s[^>]*href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>(.*?)</a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return results
        }
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard match.numberOfRanges >= 3,
                  let hrefRange = Range(match.range(at: 1), in: html),
                  let textRange = Range(match.range(at: 2), in: html),
                  let matchRange = Range(match.range, in: html) else { continue }
            let href = String(html[hrefRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !href.isEmpty, !href.hasPrefix("#"), !href.lowercased().hasPrefix("javascript:"),
                  !href.lowercased().hasPrefix("mailto:") else { continue }
            // Svelte hydration markers (<!--[-->, <!--]-->) must go
            // first: segment splitting on </span> can cut a comment in
            // half, leaving "<!--]" as a text segment (deleted-post
            // rows showed it as the author).
            let rawInner = stripComments(String(html[textRange]))
            // Damoang's menu links carry a <kbd> shortcut key (e.g. "F" for
            // 자유게시판) — drop kbd content so it doesn't pollute the title.
            let title = cleanText(stripTags(stripKbd(rawInner)))
            guard !title.isEmpty else { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme, scheme == "http" || scheme == "https" else { continue }
            let segments = splitSegments(rawInner)
            let followingEnd = html.index(matchRange.upperBound, offsetBy: 600, limitedBy: html.endIndex) ?? html.endIndex
            let followingText = cleanText(stripTags(stripComments(String(html[matchRange.upperBound..<followingEnd]))))
            let avatarURL = extractAvatarURL(from: rawInner, baseURL: baseURL)
            results.append(RichLink(title: title, url: resolved.absoluteString, segments: segments, followingText: followingText, avatarURL: avatarURL, innerHTML: rawInner))
        }
        return results
    }

    /// Split an anchor's inner HTML into cleaned text pieces, one per
    /// closing </span> / </div> / </td> / </li> (and <br>), dropping empties.
    private func splitSegments(_ innerHTML: String) -> [String] {
        let withoutKbd = stripKbd(innerHTML)
        guard let regex = try? NSRegularExpression(pattern: "</(span|div|td|li)>|<br\\s*/?>", options: [.caseInsensitive]) else {
            let single = cleanText(stripTags(withoutKbd))
            return single.isEmpty ? [] : [single]
        }
        let range = NSRange(withoutKbd.startIndex..., in: withoutKbd)
        let parts = regex.stringByReplacingMatches(in: withoutKbd, range: range, withTemplate: "\u{1}")
        return parts.split(separator: "\u{1}").map { cleanText(stripTags(String($0))) }.filter { !$0.isEmpty }
    }

    /// First <img> inside the anchor whose src looks like an avatar
    /// (contains "avatar", "profile" or "member"), ignoring data: URIs.
    /// Damoang rows carry no avatar image, so this is usually nil and the
    /// row shows an initials circle instead.
    private func extractAvatarURL(from innerHTML: String, baseURL: URL) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<img[^>]+src\\s*=\\s*[\"']([^\"']+)[\"']", options: [.caseInsensitive]) else { return nil }
        let range = NSRange(innerHTML.startIndex..., in: innerHTML)
        for match in regex.matches(in: innerHTML, range: range) {
            guard let srcRange = Range(match.range(at: 1), in: innerHTML) else { continue }
            let src = String(innerHTML[srcRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = src.lowercased()
            guard !lower.hasPrefix("data:"), lower.contains("avatar") || lower.contains("profile") || lower.contains("member") else { continue }
            return URL(string: src, relativeTo: baseURL)?.absoluteURL.absoluteString
        }
        return nil
    }

    private func stripComments(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<!--.*?-->", options: [.dotMatchesLineSeparators]) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }

    /// Decode entities, collapse whitespace, trim.
    private func cleanText(_ text: String) -> String {
        decodeEntities(text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private func stripKbd(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<kbd[^>]*>.*?</kbd>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }

    private func stripTags(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: []) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }

    private func decodeEntities(_ text: String) -> String {
        var result = text
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        // Numeric entities: &#123; and &#x7b;
        if let regex = try? NSRegularExpression(pattern: "&#(x)?([0-9a-fA-F]+);", options: []) {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed()
            for match in matches {
                guard let fullRange = Range(match.range, in: result),
                      let digitsRange = Range(match.range(at: 2), in: result) else { continue }
                let digits = String(result[digitsRange])
                let isHex = match.range(at: 1).location != NSNotFound
                let value = Int(digits, radix: isHex ? 16 : 10)
                if let value, let scalar = Unicode.Scalar(value) {
                    result.replaceSubrange(fullRange, with: String(scalar))
                }
            }
        }
        return result
    }

    /// Undo JS string escapes in a value lifted from an embedded JS
    /// literal (Damoang's postsData author): \", \\, \/, \n, \uXXXX.
    /// Unknown escapes keep the escaped character.
    private func unescapeJSString(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            guard char == "\\" else {
                result.append(char)
                index = text.index(after: index)
                continue
            }
            let next = text.index(after: index)
            guard next < text.endIndex else { break }
            switch text[next] {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "r": result.append("\r")
            case "u":
                let hexStart = text.index(after: next)
                if let hexEnd = text.index(hexStart, offsetBy: 4, limitedBy: text.endIndex),
                   let value = UInt32(text[hexStart..<hexEnd], radix: 16),
                   let scalar = Unicode.Scalar(value) {
                    result.append(Character(scalar))
                    index = hexEnd
                    continue
                }
                result.append(text[next])
            default:
                result.append(text[next])
            }
            index = text.index(after: next)
        }
        return result
    }

    // MARK: - URL helpers

    /// Host with a leading "www." stripped, for same-site comparison.
    private func normalizedHost(_ urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// True when the URL's host is `domain` or a subdomain of it.
    /// Board URLs often sit on the mobile host (m.ruliweb.com,
    /// m.inven.co.kr) after the site's redirect, so an equality check
    /// against the bare domain silently never fires there.
    private func hostMatches(_ urlString: String, domain: String) -> Bool {
        guard let host = normalizedHost(urlString) else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }

    private func isSameHost(_ urlString: String, as baseURL: URL) -> Bool {
        guard let host = normalizedHost(urlString),
              let baseHost = baseURL.host?.lowercased() else { return false }
        let base = baseHost.hasPrefix("www.") ? String(baseHost.dropFirst(4)) : baseHost
        return host == base || host.hasSuffix("." + base)
    }

    /// Normalize for dedup: strip fragment, drop tracking/page/sort params,
    /// keep only the params that identify a board (bo_table, mid, id, table).
    func normalizedURL(_ urlString: String) -> String {
        guard var components = URLComponents(string: urlString) else { return urlString }
        components.fragment = nil
        // come_idx identifies an Inven board (powerbbs.php?come_idx=N);
        // without it every Inven board collapses to one URL.
        // "no" is DCInside's post id (/board/view/?id=dcbest&no=123);
        // without it every DC post collapses to the board URL.
        let keep = Set(["bo_table", "mid", "id", "table", "come_idx", "no"])
        if let items = components.queryItems {
            let kept = items.filter { keep.contains($0.name) }
            components.queryItems = kept.isEmpty ? nil : kept
        }
        var result = components.string ?? urlString
        // Drop a trailing slash on non-root paths so /free and /free/ match.
        if result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    /// Canonical board/post URL for opening in the web view, for
    /// sites whose extracted link shape 404s as-is. Post links are
    /// resolved against the *board* URL, but the list HTML was
    /// fetched from a rewritten URL, so relative post links land
    /// on paths that do not exist:
    /// - 뽐뿌: the list is fetched from desktop zboard (fetchHTML
    ///   rewrite) while the board URL is the mobile
    ///   /new/bbs_list.php, so its relative view.php?id=&no= links
    ///   resolve to www.ppomppu.co.kr/new/view.php — 404. The real
    ///   mobile post page is m.ppomppu.co.kr/new/bbs_view.php
    ///   (root /bbs_view.php 404s too).
    /// - 오늘의유머: a stored www board URL (or the desktop
    ///   /board/ prefix) makes post links resolve to
    ///   www.todayhumor.co.kr/view.php (http downgrade redirect)
    ///   or m.todayhumor.co.kr/board/view.php — both fail. The
    ///   mobile post page is m.todayhumor.co.kr/view.php?table=&no=
    ///   over https, boards /list.php?table=.
    /// - 다모앙 short links: damoa.ng is the site's shortLinkHost;
    ///   a post's link field can carry https://damoa.ng/f/{id},
    ///   which redirects to damoang.net/free/{id} (verified live
    ///   2026-12-22). Rewrite the one verified board code so the
    ///   pushed post, history, and visited marks use the real
    ///   board URL; other codes pass through and still route
    ///   in-app via WebViewModel.isDamoangHost, letting the
    ///   redirect resolve them.
    /// Anything else passes through unchanged.
    static func canonicalURLString(_ urlString: String) -> String {
        guard let url = URL(string: urlString),
              let host = url.host?.lowercased(),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return urlString }
        let lastPath = url.path.split(separator: "/").last.map(String.init) ?? ""
        let query = components.queryItems ?? []
        func hasQuery(_ name: String) -> Bool {
            query.contains { $0.name == name && !($0.value ?? "").isEmpty }
        }
        func keepQuery(_ names: [String]) {
            let kept = query.filter { names.contains($0.name) }
            components.queryItems = kept.isEmpty ? nil : kept
        }
        if host == "ppomppu.co.kr" || host.hasSuffix(".ppomppu.co.kr") {
            if (lastPath == "bbs_view.php" || lastPath == "view.php"), hasQuery("no") {
                components.scheme = "https"
                components.host = "m.ppomppu.co.kr"
                components.path = "/new/bbs_view.php"
                keepQuery(["id", "no", "page"])
                return components.string ?? urlString
            }
            if (lastPath == "bbs_list.php" || lastPath == "zboard.php"), hasQuery("id") {
                components.scheme = "https"
                components.host = "m.ppomppu.co.kr"
                components.path = "/new/bbs_list.php"
                keepQuery(["id", "page"])
                return components.string ?? urlString
            }
        }
        if host == "damoa.ng" || host.hasSuffix(".damoa.ng") {
            let parts = url.path.split(separator: "/")
            if parts.count == 2, parts[0] == "f",
               parts[1].allSatisfy(\.isNumber) {
                components.scheme = "https"
                components.host = "damoang.net"
                components.path = "/free/\(parts[1])"
                return components.string ?? urlString
            }
        }
        if host == "todayhumor.co.kr" || host.hasSuffix(".todayhumor.co.kr") {
            if lastPath == "view.php", hasQuery("table"), hasQuery("no") {
                components.scheme = "https"
                components.host = "m.todayhumor.co.kr"
                components.path = "/view.php"
                keepQuery(["table", "no", "page"])
                return components.string ?? urlString
            }
            if lastPath == "list.php", hasQuery("table") {
                components.scheme = "https"
                components.host = "m.todayhumor.co.kr"
                components.path = "/list.php"
                keepQuery(["table", "page"])
                return components.string ?? urlString
            }
        }
        return urlString
    }

    static func canonicalURL(_ url: URL) -> URL {
        URL(string: canonicalURLString(url.absoluteString)) ?? url
    }

    /// URL for page N (N >= 2) of a board list. Clien paginates with the
    /// "po" query param (po=0, 1, 2…), so page N uses po=N-1. Every other
    /// site uses the common "page" query param set to N. Other existing
    /// query items are preserved and any fragment is dropped. Returns the
    /// original URL when it cannot be parsed (or N < 2).
    /// Note: Damoang's ?page= is ignored by the site (it returns
    /// homepage/widget HTML), so Damoang pages 2+ are fetched from its
    /// JSON API instead — see fetchDamoangPosts. This pageURL is still
    /// used for every other site, and as the fallback when the Damoang
    /// API call fails.
    func pageURL(for forumURL: String, page: Int, config: SiteConfig? = nil) -> String {
        guard page >= 2, var components = URLComponents(string: forumURL) else { return forumURL }
        components.fragment = nil
        let host = normalizedHost(forumURL)
        let paramName = config?.paginationParam ?? (host == "clien.net" ? "po" : "page")
        let paramValue = host == "clien.net" ? String(page - 1) : String(page)
        var items = (components.queryItems ?? []).filter { $0.name != paramName }
        items.append(URLQueryItem(name: paramName, value: paramValue))
        components.queryItems = items
        return components.string ?? forumURL
    }

    private let boardPatterns = [
        "board.php?bo_table=", "/service/board/", "/service/group/",
        "/bbs/board/", "/board/lists", "zboard.php?id=", "bbs_list.php?id=", "mid=",
        "/b/", "list.php?table=", "/board/list",
    ]

    private let excludedWords = ["로그인", "검색", "글쓰기", "회원가입", "로그아웃", "마이페이지"]
    private let excludedURLParts = ["login", "search", "write", "register", "logout", "mypage"]

    private func containsExcluded(_ title: String, url: String) -> Bool {
        if excludedWords.contains(where: { title.contains($0) }) { return true }
        let lower = url.lowercased()
        return excludedURLParts.contains(where: { lower.contains($0) })
    }

    // MARK: - Forums

    /// Single-segment paths that are site features, not boards (Damoang:
    /// /message is messages, /angmap a map, /games games, /shop a shop...).
    private let nonBoardSlugs: Set<String> = [
        "message", "angmap", "angtt", "brickang", "point", "level", "games",
        "verification", "self", "shop", "ad-free", "referral",
        "content-market", "hello", "discord", "login", "search", "write", "register",
        "logout", "mypage", "manifest.json",
        // /laboratory (낙서/연습장) is a real board under 정보,
        // so it is deliberately absent from this exclusion set.
        // Not boards either: /newgroup is Damoang's "소모임 신청" form
        // (a nested menu child under 소모임), /groups is the 소모임
        // index page (also excluded by isGroupsIndex — belt and braces).
        "newgroup", "groups",
    ]

    /// Is this link a board? Either it matches a known board-URL pattern
    /// (Gnuboard / Clien / etc.), or it is a clean single-segment path
    /// like Damoang's /free, /new, /car — the modern rewrite has no
    /// bo_table at all, which is why extraction previously found nothing
    /// there and fell back to the curated list.
    private func isBoardLink(title: String, url: String) -> Bool {
        let lowerURL = url.lowercased()
        if boardPatterns.contains(where: { lowerURL.contains($0) }) { return true }
        guard let parsed = URL(string: url) else { return false }
        let segments = parsed.pathComponents.filter { $0 != "/" }
        guard segments.count == 1 else { return false }
        let slug = segments[0].lowercased()
        guard !slug.contains("."), !nonBoardSlugs.contains(slug) else { return false }
        guard title.count >= 1, title.count <= 30 else { return false }
        return true
    }

    func extractForums(community: Community, html: String) -> [Forum] {
        extractForumsResult(community: community, html: html).forums
    }

    /// Same as extractForums, but also reports whether any curated fallback
    /// boards were actually appended. Callers must use this flag for the
    /// "showing fallback" notice — inferring it from URL overlap is wrong,
    /// because the curated boards are real board URLs that live extraction
    /// finds too (e.g. Damoang's /free), which made the notice show even
    /// when extraction had succeeded.
    func extractForumsResult(community: Community, html: String) -> (forums: [Forum], usedFallback: Bool) {
        let grouped = extractForumGroups(community: community, html: html)
        return (grouped.groups.flatMap { $0.forums }, grouped.usedFallback)
    }

    // MARK: - Forum groups (the site's own grouping)

    /// Extract the site's own forum groups from a community's main page.
    /// Three sources, merged in order (deduped by URL, first occurrence
    /// wins, total capped at 200 boards):
    ///   1. The site's menu structure — Damoang embeds it as a `menus:`
    ///      JS literal in the homepage HTML (see parseMenuGroups). One
    ///      group per top-level menu entry, in the site's own order.
    ///      The menu read is recursive, so nested groups count too:
    ///      Damoang's 소모임 sub-boards sit two levels down (top-level
    ///      "소모임" → nested "소모임" → the ~91 sub-boards).
    ///   2. Damoang's "지금 뜨는 소모임" widget — now only a fallback
    ///      that adds hot sub-boards the menu missed (deduped by URL,
    ///      so it can never duplicate or reorder menu boards). The menu
    ///      read is recursive since 2026-12-11, so the widget normally
    ///      adds nothing — the sub-boards already come from the menu.
    ///   3. The flat anchor extraction — boards the menu doesn't list
    ///      go into a trailing "기타" group, together with top-level
    ///      leaf boards (새글, 모아보기, 공감글).
    /// If the menu parse yields fewer than 3 boards total, it is ignored
    /// and the result is the old flat extraction in a single "게시판"
    /// group, with the curated fallback when that finds too few — the
    /// same rule as before. Clien, Theqoo, Inven, and Ruliweb are the
    /// other grouped sites: their navigation menus / category indexes
    /// are parsed by the parse*MenuGroups functions and returned as-is
    /// (no flat leftovers). FMKorea and Arca don't group their boards;
    /// their flat menus are parsed as-is into one group, which keeps
    /// footer links and post links out of the forum list. Every other
    /// site gets the flat fallback.
    /// Page to fetch for a community's forum list. DCInside's portal
    /// main (www.dcinside.com) carries no gallery index; the index
    /// ("카테고리별 갤러리 리스트") lives on gall.dcinside.com.
    func isDCInside(_ community: Community) -> Bool {
        normalizedHost(community.url) == "dcinside.com"
    }

    func forumListFetchURL(for community: Community) -> String {
        if let menuURL = community.siteConfig?.menuURL, !menuURL.isEmpty {
            return menuURL
        }
        if normalizedHost(community.url) == "dcinside.com" {
            return "https://gall.dcinside.com/"
        }
        // Stored 오늘의유머 communities may still carry the www URL,
        // which redirects to http (ATS -1022); fetch the mobile
        // https host instead. fetchHTML rewrites too, as a backstop
        // for board/post URLs.
        if hostMatches(community.url, domain: "todayhumor.co.kr") {
            return "https://m.todayhumor.co.kr/"
        }
        return community.url
    }

    func extractForumGroups(community: Community, html: String) -> (groups: [ForumGroup], usedFallback: Bool) {
        guard let baseURL = URL(string: community.url) else {
            return ([ForumGroup(name: "게시판", forums: curatedForums(for: community))], true)
        }
        // DCInside: parse the gall.dcinside.com category index when
        // the fetch carries it; otherwise the curated grouped list
        // (the fetch is stubbed for some IPs/UAs, which is how this
        // used to degrade to a single "갤러리" fallback row).
        if normalizedHost(community.url) == "dcinside.com" {
            if let dcGroups = parseDCInsideMenuGroups(community: community, html: html),
               dcGroups.flatMap({ $0.forums }).count >= 20 {
                return (dcGroups, false)
            }
            return (curatedDCInsideGroups(community: community), true)
        }
        // AI-generated site config (preview-verified before it was
        // saved). If it stops matching, fall through to built-ins.
        if let config = community.siteConfig,
           let groups = configForumGroups(community: community, config: config, html: html),
           groups.flatMap({ $0.forums }).count >= 3 {
            return (groups, false)
        }
        let links = parseLinks(html: html, baseURL: baseURL)
        if let menuEntries = parseMenuGroups(community: community, html: html, baseURL: baseURL),
           menuEntries.flatMap({ $0.forums }).count >= 3 {
            var groups = menuEntries
            var seen = Set(groups.flatMap { $0.forums }.map { normalizedURL($0.url) })
            // Widget sub-boards into the 소모임 group, at its menu position.
            let widget = widgetSubBoards(community: community, html: html, baseURL: baseURL)
                .filter { !seen.contains(normalizedURL($0.url)) }
            if !widget.isEmpty {
                if let index = groups.firstIndex(where: { $0.name == "소모임" }) {
                    groups[index].forums.append(contentsOf: widget)
                } else {
                    groups.append(ForumGroup(name: "소모임", forums: widget))
                }
                widget.forEach { seen.insert(normalizedURL($0.url)) }
            }
            // Flat leftovers (boards the menu doesn't list) go to 기타 —
            // except Damoang's 앙뮤직 (/music): a real sub-board that
            // appears nowhere in the menus blob (its only homepage link
            // is in the footer under "서비스"), so the menu read cannot
            // group it. It belongs in 소모임, not 기타.
            var leftovers: [Forum] = []
            for link in links {
                guard isSameHost(link.url, as: baseURL),
                      !isGroupsIndex(link.url),
                      isBoardLink(title: link.title, url: link.url),
                      !containsExcluded(link.title, url: link.url) else { continue }
                let normalized = normalizedURL(link.url)
                guard !seen.contains(normalized) else { continue }
                seen.insert(normalized)
                let forum = Forum(name: link.title, url: normalized, communityName: community.name)
                if normalizedHost(community.url) == "damoang.net",
                   URL(string: normalized)?.pathComponents.filter({ $0 != "/" }) == ["music"] {
                    appendBoards([forum], toGroupNamed: "소모임", in: &groups)
                } else {
                    leftovers.append(forum)
                }
                if groups.flatMap({ $0.forums }).count + leftovers.count >= 200 { break }
            }
            if !leftovers.isEmpty {
                if let index = groups.firstIndex(where: { $0.name == "기타" }) {
                    groups[index].forums.append(contentsOf: leftovers)
                } else {
                    groups.append(ForumGroup(name: "기타", forums: leftovers))
                }
            }
            // Drop groups that ended up empty (e.g. 리뷰 / 더보기, whose
            // children are all site features, not boards).
            groups = groups.filter { !$0.forums.isEmpty }
            return (groups, false)
        }
        // Clien's navigation menu is authoritative and complete, so
        // its groups are returned as-is — no flat leftovers (the flat
        // extraction would scoop up post links and footer boards the
        // menu deliberately omits).
        if let clienGroups = parseClienMenuGroups(community: community, html: html, baseURL: baseURL),
           clienGroups.flatMap({ $0.forums }).count >= 3 {
            return (clienGroups, false)
        }
        // Theqoo's homepage is its category index; same deal — the
        // site's own groups, returned as-is.
        if let theqooGroups = parseTheqooMenuGroups(community: community, html: html, baseURL: baseURL),
           theqooGroups.flatMap({ $0.forums }).count >= 3 {
            return (theqooGroups, false)
        }
        // Inven's side menu and Ruliweb's quick menu + family list are
        // likewise the sites' own grouping, returned as-is.
        if let invenGroups = parseInvenMenuGroups(community: community, html: html, baseURL: baseURL),
           invenGroups.flatMap({ $0.forums }).count >= 3 {
            return (invenGroups, false)
        }
        if let ruliwebGroups = parseRuliwebMenuGroups(community: community, html: html, baseURL: baseURL),
           ruliwebGroups.flatMap({ $0.forums }).count >= 3 {
            return (ruliwebGroups, false)
        }
        // FMKorea and Arca don't group their boards; their menus are
        // flat strips/dropdowns. Parse those menus as-is (one group)
        // instead of flat-extracting the whole homepage, which scoops
        // up footer/policy links (FMKorea) and hundreds of post links
        // as "forums" (Arca's /b/ post URLs match the board pattern).
        if let fmkoreaGroups = parseFMKoreaMenuGroups(community: community, html: html, baseURL: baseURL),
           fmkoreaGroups.flatMap({ $0.forums }).count >= 3 {
            return (fmkoreaGroups, false)
        }
        if let arcaGroups = parseArcaMenuGroups(community: community, html: html, baseURL: baseURL),
           arcaGroups.flatMap({ $0.forums }).count >= 3 {
            return (arcaGroups, false)
        }
        // No usable menu: flat extraction in one "게시판" group.
        var seen: Set<String> = []
        var forums: [Forum] = []
        for link in links {
            guard isSameHost(link.url, as: baseURL) else { continue }
            guard isBoardLink(title: link.title, url: link.url) else { continue }
            guard !containsExcluded(link.title, url: link.url) else { continue }
            let normalized = normalizedURL(link.url)
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            forums.append(Forum(name: link.title, url: normalized, communityName: community.name))
            if forums.count >= 200 { break }
        }
        var usedFallback = false
        if forums.count < 3 {
            for fallback in curatedForums(for: community) {
                let normalized = normalizedURL(fallback.url)
                guard !seen.contains(normalized) else { continue }
                seen.insert(normalized)
                forums.append(fallback)
                usedFallback = true
            }
        }
        return ([ForumGroup(name: "게시판", forums: forums)], usedFallback)
    }

    /// Clien's navigation menu. The iPhone User-Agent redirects to
    /// m.clien.net, whose homepage carries the full menu: menu-group
    /// anchors are the site's own group headings (커뮤니티, 모두의광장,
    /// 정보와자료, 강좌/사용기, 사고팔고, 소모임), menu-list anchors the
    /// boards under them (소모임 alone has ~129 cm_* boards), and the
    /// title attribute is the clean board name — the anchor text
    /// carries an icon letter ("F 모두의공원"). Quirks: the 커뮤니티
    /// header's only child is the 커뮤니티전체 aggregate (class
    /// "none", same href as the header — accepted only on that exact
    /// match); 보험상담실 is a menu-insurance group page listed under
    /// 사고팔고; 임시소모임 appears both as a 소모임 menu-list board and
    /// as a trailing menu-group header pointing at the same board
    /// (deduped by URL). Promo/home and footer shortcut anchors
    /// (menu-promo, navmenu_title, groupmenu_title) are ignored.
    /// Host-gated: menu-group/menu-list are generic class names other
    /// sites could use differently. Returns nil when the menu is
    /// absent (e.g. desktop HTML), so the caller falls back.
    private func parseClienMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "clien.net" else { return nil }
        let pattern = "<a\\s+class=([\"'])([^\"']*)\\1\\s+href=\"([^\"]+)\"\\s+title=\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        var groups: [ForumGroup] = []
        var seen: Set<String> = []
        var currentIndex: Int? = nil
        var currentHeaderURL: String? = nil
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard match.numberOfRanges >= 5,
                  let classRange = Range(match.range(at: 2), in: html),
                  let hrefRange = Range(match.range(at: 3), in: html),
                  let titleRange = Range(match.range(at: 4), in: html) else { continue }
            let classes = String(html[classRange])
            let name = cleanText(String(html[titleRange]))
            guard !name.isEmpty,
                  let resolved = URL(string: String(html[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let url = normalizedURL(resolved.absoluteString)
            if classes.contains("menu-group") {
                if url.contains("/service/board/") {
                    // A group header that is itself a board: it joins
                    // the preceding group (임시소모임 → 소모임; normally
                    // already listed there, so this dedupes away).
                    if let index = currentIndex, !seen.contains(url) {
                        seen.insert(url)
                        groups[index].forums.append(
                            Forum(name: name, url: url, communityName: community.name))
                    }
                } else {
                    // Same-named entries merge, so group names stay
                    // unique (ForumGroup's id is its name).
                    if let existing = groups.firstIndex(where: { $0.name == name }) {
                        currentIndex = existing
                    } else {
                        groups.append(ForumGroup(name: name, forums: []))
                        currentIndex = groups.count - 1
                    }
                    currentHeaderURL = url
                }
            } else if classes.contains("menu-list") || classes.contains("menu-insurance")
                        || (classes == "none" && url == currentHeaderURL) {
                guard let index = currentIndex, !seen.contains(url) else { continue }
                seen.insert(url)
                groups[index].forums.append(
                    Forum(name: name, url: url, communityName: community.name))
            }
            if seen.count >= 200 { break }
        }
        let nonEmpty = groups.filter { !$0.forums.isEmpty }
        return nonEmpty.isEmpty ? nil : nonEmpty
    }

    /// Theqoo's category index. The mobile homepage is the index
    /// itself: one <blockquote> per group, <p class="header"> the
    /// group name (신규카테, 유머/이슈/정보, 생활, 국내연예, …, 케이스타,
    /// 케이돌-Boys-, …), plain anchors the boards. The index repeats a
    /// group once per layout column (케이스타 ×6, 게임 ×2, …), so
    /// same-named groups merge. A board belongs to the LAST group
    /// listing it: the leading 더쿠 메인 게시판 highlight repeats the
    /// main boards, which belong to their categories — last-wins
    /// dissolves the highlight group instead of gutting the categories
    /// (first-wins dedupe would empty 유머/이슈/정보). 신규카테 boards
    /// carry a "𝘯𝘦𝘸" badge prefix that is not part of the name;
    /// "▷"/"-" hierarchy markers are the site's own and stay. ~737
    /// boards in 22 groups, mostly celebrity/idol boards — listed in
    /// full, like Damoang's and Clien's 소모임. Host-gated; the desktop
    /// homepage has different markup and falls back to flat.
    private func parseTheqooMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "theqoo.net" else { return nil }
        let groupPattern = "<blockquote[^>]*>\\s*<p class=\"header\">(.*?)</p>(.*?)</blockquote>"
        let anchorPattern = "<a\\s+href=\"([^\"]+)\"[^>]*>(.*?)</a>"
        guard let groupRegex = try? NSRegularExpression(pattern: groupPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let anchorRegex = try? NSRegularExpression(pattern: anchorPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var order: [String] = []
        var boardsByGroup: [String: [Forum]] = [:]
        let range = NSRange(html.startIndex..., in: html)
        for match in groupRegex.matches(in: html, range: range) {
            guard match.numberOfRanges >= 3,
                  let headerRange = Range(match.range(at: 1), in: html),
                  let bodyRange = Range(match.range(at: 2), in: html) else { continue }
            let name = cleanText(stripTags(String(html[headerRange])))
            guard !name.isEmpty else { continue }
            let body = String(html[bodyRange])
            var boards: [Forum] = []
            let bodyNSRange = NSRange(body.startIndex..., in: body)
            for anchor in anchorRegex.matches(in: body, range: bodyNSRange) {
                guard anchor.numberOfRanges >= 3,
                      let hrefRange = Range(anchor.range(at: 1), in: body),
                      let textRange = Range(anchor.range(at: 2), in: body) else { continue }
                var boardName = cleanText(stripTags(String(body[textRange])))
                if boardName.hasPrefix("\u{1D62F}\u{1D626}\u{1D638}") {
                    boardName = String(boardName.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces)
                }
                guard !boardName.isEmpty,
                      let resolved = URL(string: String(body[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                      isSameHost(resolved.absoluteString, as: baseURL) else { continue }
                boards.append(Forum(name: boardName,
                                    url: normalizedURL(resolved.absoluteString),
                                    communityName: community.name))
            }
            guard !boards.isEmpty else { continue }
            if boardsByGroup[name] == nil { order.append(name) }
            boardsByGroup[name, default: []].append(contentsOf: boards)
        }
        guard !order.isEmpty else { return nil }
        var lastGroup: [String: String] = [:]
        for name in order {
            for forum in boardsByGroup[name] ?? [] {
                lastGroup[forum.url] = name
            }
        }
        var groups: [ForumGroup] = []
        var total = 0
        for name in order {
            var seen: Set<String> = []
            var forums: [Forum] = []
            for forum in boardsByGroup[name] ?? [] {
                guard lastGroup[forum.url] == name, !seen.contains(forum.url) else { continue }
                seen.insert(forum.url)
                forums.append(forum)
            }
            guard !forums.isEmpty else { continue }
            total += forums.count
            groups.append(ForumGroup(name: name, forums: forums))
            if total >= 1000 { break }
        }
        return groups.isEmpty ? nil : groups
    }

    /// Inven's side menu (mobile homepage): menuSideCommunity blocks,
    /// <h3> the group name (게이머 존, 공통 커뮤니티, 인기 팟벤), plain
    /// list anchors the boards (powerbbs.php?come_idx=N, plus hot/party
    /// subdomain roots). The 최근 방문한 게시판 history block has a
    /// different container id and is excluded by the communityMenu_N
    /// id in the pattern; javascript: links are skipped. Boards are
    /// deduped by URL, first occurrence wins (오늘의 팟벤 / 팟벤 바로가기
    /// share one URL). Host-gated.
    private func parseInvenMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "inven.co.kr" else { return nil }
        let blockPattern = "<div class=\"menuSideCommunity menuList\">\\s*<h3><a[^>]*>(.*?)</a></h3>\\s*<div id=\"communityMenu_\\d+\" class=\"menuListWrap[^\"]*\">\\s*<ul>(.*?)</ul>"
        let anchorPattern = "<li><a href=\"([^\"]+)\"[^>]*>(.*?)</a></li>"
        guard let blockRegex = try? NSRegularExpression(pattern: blockPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let anchorRegex = try? NSRegularExpression(pattern: anchorPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var groups: [ForumGroup] = []
        var seen: Set<String> = []
        let range = NSRange(html.startIndex..., in: html)
        for match in blockRegex.matches(in: html, range: range) {
            guard match.numberOfRanges >= 3,
                  let headerRange = Range(match.range(at: 1), in: html),
                  let bodyRange = Range(match.range(at: 2), in: html) else { continue }
            let name = cleanText(stripTags(String(html[headerRange])))
            guard !name.isEmpty else { continue }
            let body = String(html[bodyRange])
            var forums: [Forum] = []
            let bodyNSRange = NSRange(body.startIndex..., in: body)
            for anchor in anchorRegex.matches(in: body, range: bodyNSRange) {
                guard anchor.numberOfRanges >= 3,
                      let hrefRange = Range(anchor.range(at: 1), in: body),
                      let textRange = Range(anchor.range(at: 2), in: body) else { continue }
                let boardName = cleanText(stripTags(String(body[textRange])))
                guard !boardName.isEmpty,
                      let resolved = URL(string: String(body[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                      resolved.scheme == "http" || resolved.scheme == "https",
                      isSameHost(resolved.absoluteString, as: baseURL) else { continue }
                let url = normalizedURL(resolved.absoluteString)
                guard !seen.contains(url) else { continue }
                seen.insert(url)
                forums.append(Forum(name: boardName, url: url, communityName: community.name))
            }
            if !forums.isEmpty {
                groups.append(ForumGroup(name: name, forums: forums))
            }
        }
        return groups.isEmpty ? nil : groups
    }

    /// Ruliweb's mobile navigation: the quick menu (24 section
    /// shortcuts — BEST, 커뮤니티, 게임게시판, PS5, …, 핫딜, 취미갤) as
    /// one "메뉴" group, plus the side nav's 패밀리사이트 group (52
    /// family boards). Ruliweb has no grouped board index on its
    /// homepage (desktop or mobile); sections are its top-level
    /// grouping, and each section page carries its own post list.
    /// Quick-menu family boards (AC/고전, 만화, …) dedupe against the
    /// 패밀리사이트 list, first occurrence wins, so they stay in 메뉴.
    /// Host-gated.
    private func parseRuliwebMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "ruliweb.com" else { return nil }
        var groups: [ForumGroup] = []
        var seen: Set<String> = []
        func collect(pattern: String) -> [Forum] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
            var forums: [Forum] = []
            let range = NSRange(html.startIndex..., in: html)
            for match in regex.matches(in: html, range: range) {
                guard match.numberOfRanges >= 3,
                      let hrefRange = Range(match.range(at: 1), in: html),
                      let textRange = Range(match.range(at: 2), in: html) else { continue }
                let name = cleanText(stripTags(String(html[textRange])))
                guard !name.isEmpty,
                      let resolved = URL(string: String(html[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                      isSameHost(resolved.absoluteString, as: baseURL) else { continue }
                let url = normalizedURL(resolved.absoluteString)
                guard !seen.contains(url) else { continue }
                seen.insert(url)
                forums.append(Forum(name: name, url: url, communityName: community.name))
            }
            return forums
        }
        let menu = collect(pattern: "<a href=\"([^\"]+)\" class=\"quickmenu2_a\">\\s*<figcaption class=\"quickmenu2_caption[^\"]*\">(.*?)</figcaption>")
        if !menu.isEmpty {
            groups.append(ForumGroup(name: "메뉴", forums: menu))
        }
        let family = collect(pattern: "<li class=\"sub list_item depth1\">\\s*<a href=\"([^\"]+)\">(.*?)</a>")
        if !family.isEmpty {
            groups.append(ForumGroup(name: "패밀리사이트", forums: family))
        }
        return groups.isEmpty ? nil : groups
    }

    /// FMKorea's mobile board strip: <nav class="fmkorea_navi"> with a
    /// flat list of board anchors (포텐터짐, 유머, 축구소식, 핫딜, …).
    /// The site doesn't group its boards, so this returns one 게시판
    /// group in menu order — cleaner than flat extraction, which adds
    /// footer/policy links and duplicate 최신/화제 entries. 포텐터짐
    /// links to the homepage itself and is kept (it is the main
    /// board; its post list is the best-posts list). Host-gated;
    /// markup verified against a captured m.fmkorea.com homepage
    /// (the site blocks this server's fetches).
    private func parseFMKoreaMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "fmkorea.com" else { return nil }
        guard let navRange = html.range(of: "class=\"fmkorea_navi") else { return nil }
        let navHTML = String(html[navRange.lowerBound...].prefix(6000))
        guard let listStart = navHTML.range(of: "class=\"list"),
              let listEnd = navHTML.range(of: "</div>", range: listStart.upperBound..<navHTML.endIndex) else { return nil }
        let listHTML = String(navHTML[listStart.lowerBound..<listEnd.lowerBound])
        guard let regex = try? NSRegularExpression(pattern: "<a href=\"([^\"]+)\">(.*?)</a>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var forums: [Forum] = []
        var seen: Set<String> = []
        let range = NSRange(listHTML.startIndex..., in: listHTML)
        for match in regex.matches(in: listHTML, range: range) {
            guard match.numberOfRanges >= 3,
                  let hrefRange = Range(match.range(at: 1), in: listHTML),
                  let textRange = Range(match.range(at: 2), in: listHTML) else { continue }
            let name = cleanText(stripTags(String(listHTML[textRange])))
            guard !name.isEmpty,
                  let resolved = URL(string: String(listHTML[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            forums.append(Forum(name: name, url: url, communityName: community.name))
        }
        return forums.isEmpty ? nil : [ForumGroup(name: "게시판", forums: forums)]
    }

    /// Arca Live's channel menu: navbar dropdown items linking to
    /// /b/{channel}. The site doesn't group its channels, so this
    /// returns one 메인 채널 group in menu order (베스트 라이브, 핫딜
    /// 채널, 개념글 모음, …, popular channels). Only exact /b/{slug}
    /// hrefs count, which excludes the support subdomain link and
    /// account-menu items; the subscription dropdown contributes
    /// nothing to a logged-out fetch. Flat extraction is far worse
    /// here: /b/ post URLs match the board pattern, so hundreds of
    /// posts were listed as forums. Host-gated; markup verified
    /// against a captured arca.live homepage (the site blocks this
    /// server's fetches).
    private func parseArcaMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard normalizedHost(community.url) == "arca.live" else { return nil }
        let pattern = "<a class=\"dropdown-item\" href=\"(/b/[A-Za-z0-9_]+)\">(.*?)</a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var forums: [Forum] = []
        var seen: Set<String> = []
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard match.numberOfRanges >= 3,
                  let hrefRange = Range(match.range(at: 1), in: html),
                  let textRange = Range(match.range(at: 2), in: html) else { continue }
            let name = cleanText(stripTags(String(html[textRange])))
            guard !name.isEmpty,
                  let resolved = URL(string: String(html[hrefRange]), relativeTo: baseURL)?.absoluteURL else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            forums.append(Forum(name: name, url: url, communityName: community.name))
        }
        return forums.isEmpty ? nil : [ForumGroup(name: "메인 채널", forums: forums)]
    }

    /// DCInside's gallery index (gall.dcinside.com/): category
    /// headings (연예, 게임, 국내방송, 스포츠, … — each with a count
    /// like "(550)") followed by gallery links to
    /// /board/lists/?id={galleryID} (minor galleries:
    /// /mgallery/board/lists/?id=…). The index paginates per
    /// category, so one fetch carries the popular first page of
    /// each category, in the site's own order. Parsing at runtime
    /// matters: gallery ids carry reset suffixes that change over
    /// time (국내야구 baseball_new11 → baseball_new13), so a purely
    /// hardcoded list rots. Returns nil when the fetched page has
    /// no usable index (stub/block page), leaving the curated
    /// groups to stand in. 실시간 베스트 (the cross-gallery
    /// aggregate, id=dcbest) is pinned first when the index does
    /// not list it. 개념글 is a per-gallery filter
    /// (&exception_mode=recommend), not a board, so it is not
    /// listed here.
    private func parseDCInsideMenuGroups(community: Community, html: String) -> [ForumGroup]? {
        let baseURL = URL(string: "https://gall.dcinside.com/")!
        // One pass over headings and gallery anchors, in document
        // order: a heading opens a group, anchors join it.
        let pattern = "<h[234][^>]*>(.*?)</h[234]>|<a\\s[^>]*href\\s*=\\s*[\"']([^\"']*(?:mgallery/)?board/lists/\\?id=[A-Za-z0-9_]+[^\"']*)[\"'][^>]*>(.*?)</a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var groups: [ForumGroup] = []
        var seen: Set<String> = []
        var currentIndex: Int? = nil
        var total = 0
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            if match.range(at: 1).location != NSNotFound,
               let headingRange = Range(match.range(at: 1), in: html) {
                var name = cleanText(stripTags(String(html[headingRange])))
                // Headings carry the gallery count: "연예 (550)".
                name = name.replacingOccurrences(of: "\\s*\\(\\d[\\d,]*\\)\\s*$", with: "", options: .regularExpression)
                let isCategory = !name.isEmpty && name.count <= 20
                    && !name.contains("갤러리 리스트") && !name.contains("최근")
                    && !name.contains("이슈") && !name.contains("베스트")
                    && !name.contains("개념글") && name != "디시미디어"
                if isCategory {
                    if let existing = groups.firstIndex(where: { $0.name == name }) {
                        currentIndex = existing
                    } else {
                        groups.append(ForumGroup(name: name, forums: []))
                        currentIndex = groups.count - 1
                    }
                } else {
                    // A non-category heading (sidebar widget etc.)
                    // closes the current group so its links do not
                    // leak into the last category.
                    currentIndex = nil
                }
                continue
            }
            guard let index = currentIndex,
                  match.range(at: 2).location != NSNotFound,
                  let hrefRange = Range(match.range(at: 2), in: html),
                  let textRange = Range(match.range(at: 3), in: html) else { continue }
            let name = cleanText(stripTags(String(html[textRange])))
            guard !name.isEmpty, name.count <= 40,
                  let resolved = URL(string: String(html[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                  hostMatches(resolved.absoluteString, domain: "dcinside.com") else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            groups[index].forums.append(Forum(name: name, url: url, communityName: community.name))
            total += 1
            if total >= 400 { break }
        }
        groups = groups.filter { !$0.forums.isEmpty }
        guard groups.count >= 3, total >= 20 else { return nil }
        // Pin the aggregate first; the index lists categories of
        // regular galleries and may not carry 실시간 베스트.
        let best = Forum(name: "실시간 베스트",
                         url: "https://gall.dcinside.com/board/lists/?id=dcbest",
                         communityName: community.name)
        if !seen.contains(normalizedURL(best.url)) {
            groups.insert(ForumGroup(name: "집계", forums: [best]), at: 0)
        }
        return groups
    }

    /// Curated DCInside groups, used when the gallery index fetch
    /// is stubbed/blocked. Gallery ids verified against live list
    /// URLs 2026-12-17; ids with reset suffixes (baseball_new13,
    /// football_new9, …) will eventually rot, which is why the
    /// runtime index parse above is preferred whenever it works.
    func curatedDCInsideGroups(community: Community) -> [ForumGroup] {
        func forum(_ name: String, _ id: String, minor: Bool = false) -> Forum {
            let path = minor ? "mgallery/board/lists/" : "board/lists/"
            return Forum(name: name,
                         url: "https://gall.dcinside.com/\(path)?id=\(id)",
                         communityName: community.name)
        }
        return [
            ForumGroup(name: "집계", forums: [
                forum("실시간 베스트", "dcbest"),
            ]),
            ForumGroup(name: "스포츠", forums: [
                forum("국내야구", "baseball_new13"),
                forum("해외축구", "football_new9"),
                forum("한화 이글스", "hanwhaeagles_new"),
            ]),
            ForumGroup(name: "게임", forums: [
                forum("리그 오브 레전드", "leagueoflegends6"),
                forum("로스트아크", "lostark"),
                forum("승리의 여신 니케", "projectnike"),
            ]),
            ForumGroup(name: "연예/방송", forums: [
                forum("남자 연예인", "m_entertainer_new1"),
                forum("여자 연예인", "w_entertainer"),
                forum("기타 국내 드라마", "drama_new3"),
                forum("인터넷방송", "ib_new2"),
            ]),
            ForumGroup(name: "취미/생활", forums: [
                forum("만화", "comic_new6"),
                forum("카툰-연재", "cartoon"),
                forum("멍멍이", "dog"),
                forum("같이 살래요", "livetogether"),
                forum("싱글벙글 지구촌", "singlebungle1472", minor: true),
            ]),
            ForumGroup(name: "경제/기타", forums: [
                forum("주식", "neostock"),
                forum("비트코인", "bitcoins_new1"),
                forum("우울증", "depression_new1"),
                forum("공지사항", "know"),
            ]),
        ]
    }

    /// The `menus:[...]` JS literal in the page HTML (Damoang embeds its
    /// menu structure in the homepage). Keys are unquoted, so this is not
    /// JSON — the blob is found by bracket counting, respecting string
    /// quotes. Returns the menu entries in the site's order (possibly
    /// empty ones — the caller drops empties after the widget fill), or
    /// nil when the page has no menus blob. Top-level leaf boards (no
    /// children, e.g. 새글 /feed) are collected into one trailing "기타"
    /// group. Same-named entries are merged, so group names stay unique
    /// (ForumGroup's id is its name).
    private func parseMenuGroups(community: Community, html: String, baseURL: URL) -> [ForumGroup]? {
        guard let blob = menusBlob(in: html) else { return nil }
        var entries: [ForumGroup] = []
        var leaves: [Forum] = []
        var seen: Set<String> = []
        for object in splitTopLevelObjects(in: blob) {
            guard let title = jsonStringField(object, "title"),
                  let url = jsonStringField(object, "url") else { continue }
            if let childrenText = childrenBlob(of: object) {
                // Collect board-like descendants at ANY depth (recursive):
                // Damoang nests 소모임 two levels deep — top-level "소모임"
                // → nested "소모임" (/bbs/group.php?gr_id=group) → the
                // ~91 sub-boards — and a one-level read only found the
                // two navigation children. A nested child that is itself
                // a board counts; a nested child that is only a container
                // is not a forum, but its descendants are still searched.
                let boards = collectMenuBoards(from: childrenText, community: community, baseURL: baseURL, seen: &seen)
                appendBoards(boards, toGroupNamed: title, in: &entries)
            } else {
                // Leaf top-level entry: a board with no children.
                guard !url.hasPrefix("#"),
                      let resolved = URL(string: url, relativeTo: baseURL)?.absoluteURL,
                      isSameHost(resolved.absoluteString, as: baseURL),
                      !isGroupsIndex(resolved.absoluteString),
                      isBoardLink(title: title, url: resolved.absoluteString),
                      !containsExcluded(title, url: resolved.absoluteString) else { continue }
                let normalized = normalizedURL(resolved.absoluteString)
                guard !seen.contains(normalized) else { continue }
                seen.insert(normalized)
                leaves.append(Forum(name: title, url: normalized, communityName: community.name))
            }
        }
        if !leaves.isEmpty {
            appendBoards(leaves, toGroupNamed: "기타", in: &entries)
        }
        return entries
    }

    /// Board-like descendants of a menu `children:[...]` array, at any
    /// depth, in document order, deduped by URL (via `seen`, shared with
    /// the caller so a board already claimed by an earlier group is not
    /// listed twice). A child that is itself a board counts; a child that
    /// is only a container — the nested "소모임" (/bbs/group.php) or
    /// "게임" (/) — is skipped as a forum, but the search recurses into
    /// it anyway. Exclusions are the same as the one-level read used to
    /// apply: same host, not the /groups index, a board link, not an
    /// excluded title/URL (which covers /newgroup, /games/*, /message,
    /// /shop, external URLs — the last via isSameHost).
    private func collectMenuBoards(from childrenText: String, community: Community, baseURL: URL, seen: inout Set<String>) -> [Forum] {
        var boards: [Forum] = []
        for child in splitTopLevelObjects(in: childrenText) {
            guard let childTitle = jsonStringField(child, "title"),
                  let childURL = jsonStringField(child, "url"),
                  !childURL.hasPrefix("#"),
                  let resolved = URL(string: childURL, relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let normalized = normalizedURL(resolved.absoluteString)
            if isBoardLink(title: childTitle, url: resolved.absoluteString),
               !isGroupsIndex(resolved.absoluteString),
               !containsExcluded(childTitle, url: resolved.absoluteString),
               !seen.contains(normalized) {
                seen.insert(normalized)
                boards.append(Forum(name: childTitle, url: normalized, communityName: community.name))
            }
            // Recurse into nested children whether or not this child was
            // itself a board — containers hold the real boards.
            if let nested = childrenBlob(of: child) {
                boards.append(contentsOf: collectMenuBoards(from: nested, community: community, baseURL: baseURL, seen: &seen))
            }
        }
        return boards
    }

    /// Append boards to the group with this name, creating it at the end
    /// when there is none yet (keeps group names unique).
    private func appendBoards(_ boards: [Forum], toGroupNamed name: String, in groups: inout [ForumGroup]) {
        if let index = groups.firstIndex(where: { $0.name == name }) {
            groups[index].forums.append(contentsOf: boards)
        } else {
            groups.append(ForumGroup(name: name, forums: boards))
        }
    }

    /// Damoang's "지금 뜨는 소모임" widget: the hot sub-boards listed in
    /// the widget's first list. The menus blob does not contain them, so
    /// without this the sub-boards would have no group. Best-effort and
    /// Damoang-specific: no heading, no widget boards. (앙뮤직 is not in
    /// the widget's list — it sits in a sidebar accordion instead — so it
    /// lands in 기타 via the flat leftovers, not here.)
    private func widgetSubBoards(community: Community, html: String, baseURL: URL) -> [Forum] {
        guard let headingRange = html.range(of: "지금 뜨는 소모임"),
              let listStart = html[headingRange.upperBound...].range(of: "<ul"),
              let listEnd = html[listStart.upperBound...].range(of: "</ul>") else { return [] }
        let widgetHTML = String(html[listStart.lowerBound..<listEnd.upperBound])
        var boards: [Forum] = []
        var seen: Set<String> = []
        for link in parseRichLinks(html: widgetHTML, baseURL: baseURL) {
            guard isSameHost(link.url, as: baseURL),
                  !isGroupsIndex(link.url),
                  isBoardLink(title: link.title, url: link.url),
                  !containsExcluded(link.title, url: link.url) else { continue }
            let normalized = normalizedURL(link.url)
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            boards.append(Forum(name: link.title, url: normalized, communityName: community.name))
        }
        return boards
    }

    /// "/groups" is the 소모임 index page, not a board — exclude it from
    /// the grouped extraction (the flat anchor extraction used to list it
    /// as "소모임", but it has no posts of its own).
    private func isGroupsIndex(_ urlString: String) -> Bool {
        guard let path = URL(string: urlString)?.path else { return false }
        return path == "/groups" || path == "/groups/"
    }

    /// The `menus:[...]` blob in the page HTML, found by bracket counting
    /// from the "[" after "menus:", respecting double-quoted strings.
    private func menusBlob(in html: String) -> String? {
        guard let markerRange = html.range(of: "menus:[") else { return nil }
        let openIndex = html.index(before: markerRange.upperBound)
        guard let closeIndex = matchingBracket(in: html, from: openIndex, open: "[", close: "]") else { return nil }
        return String(html[openIndex...closeIndex])
    }

    /// The `children:[...]` array inside one menu object, or nil when
    /// the object has no children (a leaf entry).
    private func childrenBlob(of object: String) -> String? {
        guard let markerRange = object.range(of: "children:"),
              let openIndex = object[markerRange.upperBound...].firstIndex(of: "["),
              let closeIndex = matchingBracket(in: object, from: openIndex, open: "[", close: "]") else { return nil }
        return String(object[openIndex...closeIndex])
    }

    /// Index of the bracket matching the one at `openIndex`, counting
    /// nested brackets and ignoring brackets inside double-quoted
    /// strings (with backslash escapes).
    private func matchingBracket(in text: String, from openIndex: String.Index, open: Character, close: Character) -> String.Index? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = openIndex
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == "\"" { inString = false }
            } else if char == "\"" {
                inString = true
            } else if char == open {
                depth += 1
            } else if char == close {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// Balanced top-level {...} objects inside a [...] array string.
    private func splitTopLevelObjects(in arrayText: String) -> [String] {
        var objects: [String] = []
        var depth = 0
        var inString = false
        var escaped = false
        var start: String.Index? = nil
        var index = arrayText.startIndex
        while index < arrayText.endIndex {
            let char = arrayText[index]
            if inString {
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == "\"" { inString = false }
            } else if char == "\"" {
                inString = true
            } else if char == "{" {
                if depth == 0 { start = index }
                depth += 1
            } else if char == "}" {
                depth -= 1
                if depth == 0, let objectStart = start {
                    objects.append(String(arrayText[objectStart...index]))
                    start = nil
                }
            }
            index = arrayText.index(after: index)
        }
        return objects
    }

    /// First `key:"value"` in a JS object literal, with \" and \\
    /// escapes decoded (and HTML entities, for safety — menu titles in
    /// a <script> blob are raw text, but a &amp; costs nothing).
    private func jsonStringField(_ object: String, _ key: String) -> String? {
        let pattern = key + ":\"((?:[^\"\\\\]|\\\\.)*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: object, range: NSRange(object.startIndex..., in: object)),
              let valueRange = Range(match.range(at: 1), in: object) else { return nil }
        let raw = String(object[valueRange])
        let unescaped = raw
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
        return decodeEntities(unescaped)
    }

    /// Curated fallback boards, used only when extraction finds too few.
    /// These are not presented as extracted — the list view labels them as such.
    func curatedForums(for community: Community) -> [Forum] {
        guard let host = normalizedHost(community.url) else { return [] }
        func forum(_ name: String, _ url: String) -> Forum {
            Forum(name: name, url: url, communityName: community.name)
        }
        switch host {
        case "damoang.net":
            // Verified 2026-12-11 from the live homepage: Damoang is a
            // modern rewrite with clean paths — there is no bo_table
            // anymore. Main boards first, then the 소모임 sub-boards.
            return [
                forum("자유게시판", "https://www.damoang.net/free"),
                forum("질문과 답변", "https://www.damoang.net/qa"),
                forum("새로운 소식", "https://www.damoang.net/new"),
                forum("알뜰구매", "https://www.damoang.net/economy"),
                forum("강좌/팁", "https://www.damoang.net/lecture"),
                forum("사용기", "https://www.damoang.net/tutorial"),
                forum("나눔", "https://www.damoang.net/giving"),
                forum("갤러리", "https://www.damoang.net/gallery"),
                forum("굴러간당", "https://www.damoang.net/car"),
                forum("주식한당", "https://www.damoang.net/stock"),
                forum("AI당", "https://www.damoang.net/ai"),
            ]
        case "clien.net":
            return [
                forum("모두의공원", "https://www.clien.net/service/board/park"),
                forum("새소식", "https://www.clien.net/service/board/news"),
                forum("팁과강좌", "https://www.clien.net/service/board/lecture"),
                forum("자료실", "https://www.clien.net/service/board/pds"),
                forum("알뜰구매", "https://www.clien.net/service/board/jirum"),
                forum("아무거나질문", "https://www.clien.net/service/board/kin"),
            ]
        case "fmkorea.com":
            return [
                forum("베스트", "https://www.fmkorea.com/best"),
                forum("유머", "https://www.fmkorea.com/humor"),
            ]
        case "ruliweb.com":
            return [forum("자유게시판", "https://bbs.ruliweb.com/community/board/300143")]
        case "dcinside.com":
            return curatedDCInsideGroups(community: community).flatMap { $0.forums }
        case "ppomppu.co.kr":
            return [forum("자유게시판", "https://www.ppomppu.co.kr/zboard/zboard.php?id=freeboard")]
        case "theqoo.net":
            return [
                forum("HOT", "https://theqoo.net/hot"),
                forum("스퀘어", "https://theqoo.net/square"),
                forum("일상토크", "https://theqoo.net/talk"),
                forum("케이돌토크", "https://theqoo.net/ktalk"),
                forum("뷰티", "https://theqoo.net/beauty"),
            ]
        case "inven.co.kr":
            return [forum("자유게시판", "https://www.inven.co.kr/board/webzine/")]
        case "arca.live":
            return [forum("채널", "https://arca.live/")]
        case "todayhumor.co.kr", "m.todayhumor.co.kr":
            return [forum("자유게시판", "https://m.todayhumor.co.kr/list.php?table=freeboard")]
        default:
            return []
        }
    }

    // MARK: - Damoang JSON API (pages 2+ of a Damoang board only)

    /// Response of GET https://damoang.net/api/boards/{boardSlug}/posts
    /// ?page={N}&limit={M} — verified live 2026-12-11. There is no meta
    /// object and list items carry no likes, comment count, or avatar.
    /// Decoded defensively: missing keys fall back to false / [].
    struct DamoangPostListResponse: Decodable {
        let success: Bool
        let data: [DamoangPostItem]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? false
            data = try container.decodeIfPresent([DamoangPostItem].self, forKey: .data) ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case success, data
        }
    }

    struct DamoangPostItem: Decodable {
        let wr_id: Int?
        let wr_subject: String?
        let wr_datetime: String?
        let wr_name: String?
        let wr_hit: Int?
    }

    /// First path segment of a Damoang forum URL ("free" from
    /// https://www.damoang.net/free, "car" from .../car). Nil for any
    /// other host, or when there is no segment.
    func damoangBoardSlug(for forumURL: String) -> String? {
        guard normalizedHost(forumURL) == "damoang.net",
              let url = URL(string: forumURL) else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard let first = segments.first, !first.isEmpty else { return nil }
        return first
    }

    /// The post's wr_id from its URL — the last path component when
    /// it is all digits ("74123" from
    /// https://www.damoang.net/new/74123). Both the HTML-extracted
    /// post URLs and the API post URLs use this form, so it is the
    /// key for matching an HTML row to its API item. Nil for any
    /// other URL shape.
    func damoangPostID(from postURL: String) -> String? {
        guard let url = URL(string: postURL),
              let last = url.pathComponents.last,
              !last.isEmpty, last.allSatisfy({ $0.isNumber }) else { return nil }
        return last
    }

    /// The board slug of a Damoang post URL — the first path segment,
    /// but ONLY when the URL is exactly /{boardSlug}/{digits} (a real
    /// post URL, e.g. https://www.damoang.net/rockmetal/74123). Nil
    /// for board pages (/free), aggregate pages (/feed), external
    /// links, and any other shape, so those are never filtered by
    /// the URL board check. A genuine Damoang post URL always has
    /// this shape: the site's boards are clean single-segment paths
    /// and post URLs are /{board}/{wr_id}.
    func damoangPostBoardSlug(from postURL: String) -> String? {
        guard normalizedHost(postURL) == "damoang.net",
              let url = URL(string: postURL) else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count == 2,
              !segments[0].isEmpty,
              !segments[1].isEmpty, segments[1].allSatisfy({ $0.isNumber }) else { return nil }
        return segments[0]
    }

    /// Fetch one page of a Damoang board from its JSON API. Returns nil
    /// (never throws) on any failure — network error, non-200, success
    /// != true, or a decode failure — so the caller can fall back to the
    /// HTML page. Returns an empty array only when the API succeeded and
    /// the page genuinely has no posts.
    func fetchDamoangPosts(boardSlug: String, page: Int, limit: Int = 30) async -> [Post]? {
        guard page >= 1, limit >= 1 else { return nil }
        guard let encodedSlug = boardSlug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              !encodedSlug.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "damoang.net"
        components.path = "/api/boards/\(encodedSlug)/posts"
        components.queryItems = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ko-KR,ko;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            return nil
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        let decoded: DamoangPostListResponse
        do {
            decoded = try JSONDecoder().decode(DamoangPostListResponse.self, from: data)
        } catch {
            return nil
        }
        guard decoded.success else { return nil }
        // wr_datetime is ISO 8601 UTC with fractional seconds, e.g.
        // "2026-12-11T07:09:02.000Z" — show it as "MM.dd HH:mm" in the
        // device's current timezone.
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFraction = ISO8601DateFormatter()
        isoNoFraction.formatOptions = [.withInternetDateTime]
        let display = DateFormatter()
        display.locale = Locale(identifier: "ko_KR")
        display.timeZone = .current
        display.dateFormat = "MM.dd HH:mm"
        return decoded.data.compactMap { item -> Post? in
            guard let wrID = item.wr_id,
                  let subject = item.wr_subject, !subject.isEmpty else { return nil }
            let dateText: String?
            if let raw = item.wr_datetime,
               let date = iso.date(from: raw) ?? isoNoFraction.date(from: raw) {
                dateText = display.string(from: date)
            } else if let raw = item.wr_datetime {
                dateText = String(raw.prefix(16))
            } else {
                dateText = nil
            }
            let author = item.wr_name.flatMap { $0.isEmpty ? nil : $0 }
            return Post(
                title: subject,
                url: "https://www.damoang.net/\(encodedSlug)/\(wrID)",
                commentCount: nil,
                author: author,
                avatarURL: nil,
                dateText: dateText,
                viewsText: item.wr_hit.map { String($0) },
                likes: nil,
                isNotice: false
            )
        }
    }

    /// Label variants of each Damoang board, by URL slug. A board
    /// page's post rows carry the board's name — or a short form — as
    /// a segment: "자유" on /free, "AI" on /ai, "Rock" on /rockmetal.
    /// The full name alone is not enough ("AI당" vs "AI"), so each
    /// board lists every variant its rows may carry. Names verified
    /// from the live homepage / forum list, 2026-12-11.
    private let damoangBoardLabels: [String: Set<String>] = [
        "free": ["자유게시판", "자유"],
        "qa": ["질문과 답변", "질문"],
        "new": ["새로운 소식", "새소식", "소식"],
        "economy": ["알뜰구매", "알뜰"],
        "lecture": ["강좌/팁", "강좌", "팁"],
        "tutorial": ["사용기"],
        "giving": ["나눔"],
        "gallery": ["갤러리"],
        "car": ["굴러간당", "굴러"],
        "stock": ["주식한당", "주식"],
        "ai": ["AI당", "AI"],
        "seniorcenter": ["경로당", "경로"],
        "rockmetal": ["Rock & Metal 음악당", "Rock", "음악"],
        "music": ["앙뮤직", "음악"],
        "promotion": ["직접홍보"],
        "notice": ["공지사항"],
        "bug": ["버그제보"],
        "report": ["앙리포트"],
        "claim": ["소명게시판"],
        "truthroom": ["회원 신고"],
        "disciplinelog": ["이용제한 기록"],
        "nope": ["광고/바이럴 신고"],
        "makeang": ["다모앙 만들기"],
        "event": ["이벤트 제안"],
    ]

    /// Damoang pages that aggregate posts from many boards (새글,
    /// 모아보기, 공감글, and the 소모임 index) — their rows
    /// legitimately carry other boards' labels, so no label filtering
    /// applies to them.
    private let damoangAggregateSlugs: Set<String> = ["feed", "explore", "empathy", "groups"]

    /// Whether this slug is a Damoang aggregate page (새글/모아보기/
    /// 공감글/소모임 index). Aggregate slugs have no boards-API page
    /// of their own (404), and their rows carry no author segment.
    func isDamoangAggregateSlug(_ slug: String) -> Bool {
        damoangAggregateSlugs.contains(slug)
    }

    /// This forum's own board-label variants, for filtering
    /// cross-board widget rows out of a board page (see makeRichPost).
    /// Returns nil ("don't filter") for aggregate pages, and for a
    /// board whose slug is not in the table the name is used instead
    /// (itself, plus itself with a trailing "게시판" stripped).
    /// Other sites have no slug table, so the name is used the same way.
    func ownBoardLabels(for forum: Forum) -> Set<String>? {
        if normalizedHost(forum.url) == "damoang.net",
           let slug = damoangBoardSlug(for: forum.url) {
            if damoangAggregateSlugs.contains(slug) { return nil }
            if let labels = damoangBoardLabels[slug] { return labels }
        }
        var labels: Set<String> = [forum.name]
        if forum.name.hasSuffix("게시판") {
            labels.insert(String(forum.name.dropLast("게시판".count)))
        }
        return labels
    }

    // MARK: - Posts

    /// Extract a board's posts from its HTML. `ownLabels` is this
    /// forum's own board-name variants (see ownBoardLabels(for:));
    /// rows whose detected board label is a different board are
    /// cross-board widget rows and are skipped. Nil means no label
    /// filtering — for aggregate pages, or callers that don't know
    /// the forum.
    /// DCInside post rows are table rows: 번호 | (말머리) | 제목
    /// [댓글수] | 글쓴이 | 작성일 | 조회 | 추천. The title anchor
    /// points at /board/view/?id={gallery}&no={post} (mobile:
    /// /board/{gallery}/{post}); author/date/views/recommend sit in
    /// sibling cells, so the generic anchor classifier cannot see
    /// them. Pinned rows carry 설문/AD/공지 in the number cell —
    /// 공지 is kept as a notice, 설문/AD dropped. Anonymous authors
    /// show a partial IP ("ㅇㅇ (118.235)"), stripped to the nick.
    private func dcInsidePosts(html: String, baseURL: URL) -> [Post]? {
        let rowPattern = "<tr[^>]*>(.*?)</tr>"
        guard let rowRegex = try? NSRegularExpression(pattern: rowPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let cellRegex = try? NSRegularExpression(pattern: "<td[^>]*>(.*?)</td>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let linkRegex = try? NSRegularExpression(pattern: "<a\\s[^>]*href\\s*=\\s*[\"']([^\"']*(?:board/view/\\?[^\"']*\\bno=\\d+|/board/[A-Za-z0-9_]+/\\d+)[^\"']*)[\"'][^>]*>(.*?)</a>", options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return nil }
        var posts: [Post] = []
        var seen: Set<String> = []
        let range = NSRange(html.startIndex..., in: html)
        for rowMatch in rowRegex.matches(in: html, range: range) {
            guard let rowRange = Range(rowMatch.range(at: 1), in: html) else { continue }
            let rowHTML = String(html[rowRange])
            let rowNSRange = NSRange(rowHTML.startIndex..., in: rowHTML)
            guard let linkMatch = linkRegex.firstMatch(in: rowHTML, range: rowNSRange),
                  let hrefRange = Range(linkMatch.range(at: 1), in: rowHTML),
                  let titleRange = Range(linkMatch.range(at: 2), in: rowHTML),
                  let resolved = URL(string: String(rowHTML[hrefRange]).replacingOccurrences(of: "&amp;", with: "&"), relativeTo: baseURL)?.absoluteURL,
                  hostMatches(resolved.absoluteString, domain: "dcinside.com")
            else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            var title = cleanText(stripTags(String(rowHTML[titleRange])))
            // Comment count rides in the title cell as a trailing
            // "[n]" (or "[n/m]" with deleted comments), either
            // inside the anchor or as a sibling link.
            var commentCount: Int? = nil
            let cellTexts: [String] = cellRegex.matches(in: rowHTML, range: rowNSRange).compactMap { cell in
                guard let cellRange = Range(cell.range(at: 1), in: rowHTML) else { return nil }
                return cleanText(stripTags(String(rowHTML[cellRange])))
            }
            // The title cell is the one containing the title text;
            // meta cells follow it in fixed order.
            guard let titleCellIndex = cellTexts.firstIndex(where: { !$0.isEmpty && $0.contains(title) || title.contains($0) && $0.count >= 4 })
            else { continue }
            let titleCell = cellTexts[titleCellIndex]
            if let countRegex = try? NSRegularExpression(pattern: "\\[(\\d+)(?:/\\d+)?\\]\\s*$"),
               let countMatch = countRegex.firstMatch(in: titleCell, range: NSRange(titleCell.startIndex..., in: titleCell)),
               let countRange = Range(countMatch.range(at: 1), in: titleCell) {
                commentCount = Int(titleCell[countRange])
            }
            title = title.replacingOccurrences(of: "\\s*\\[\\d+(?:/\\d+)?\\]\\s*$", with: "", options: .regularExpression)
            guard title.count >= 2 else { continue }
            // Number cell: a post number, or 설문/AD/공지 for pinned.
            let numberCell = cellTexts.first ?? ""
            if numberCell == "설문" || numberCell == "AD" { continue }
            let isNotice = numberCell == "공지"
            let meta = Array(cellTexts.dropFirst(titleCellIndex + 1))
            var author: String? = nil
            var dateText: String? = nil
            var viewsText: String? = nil
            var likes: Int? = nil
            if meta.count >= 1 {
                let rawAuthor = meta[0]
                    .replacingOccurrences(of: "\\s*\\([\\d.]+\\)\\s*$", with: "", options: .regularExpression)
                author = rawAuthor.isEmpty ? nil : rawAuthor
            }
            if meta.count >= 2, !meta[1].isEmpty, meta[1] != "-" { dateText = meta[1] }
            if meta.count >= 3, !meta[2].isEmpty, meta[2] != "-" { viewsText = meta[2] }
            if meta.count >= 4 { likes = Int(meta[3].replacingOccurrences(of: ",", with: "")) }
            seen.insert(url)
            posts.append(Post(title: title, url: url, commentCount: commentCount,
                              author: author, dateText: dateText,
                              viewsText: viewsText, likes: likes,
                              isNotice: isNotice))
            if posts.count >= 50 { break }
        }
        return posts.isEmpty ? nil : posts
    }

    func extractPosts(forumURL: String, html: String, ownLabels: Set<String>? = nil, config: SiteConfig? = nil, page: Int = 1, boardName: String? = nil, boardURL: String? = nil) -> [Post] {
        guard let baseURL = URL(string: forumURL) else { return [] }
        // AI site config first when present; built-ins below are
        // the fallback if it stops matching.
        if let config, let posts = configPosts(config: config, html: html, baseURL: baseURL, page: page, boardName: boardName, boardURL: boardURL ?? forumURL),
           !posts.isEmpty {
            return posts
        }
        // DCInside rows are table rows with sibling meta cells.
        if hostMatches(forumURL, domain: "dcinside.com"),
           let posts = dcInsidePosts(html: html, baseURL: baseURL), !posts.isEmpty {
            return posts
        }
        // Theqoo rows carry an empty overlay anchor; the title/meta sit
        // in sibling elements the generic anchor parse cannot see.
        if hostMatches(forumURL, domain: "theqoo.net"),
           let posts = theqooPosts(html: html, baseURL: baseURL), !posts.isEmpty {
            return posts
        }
        // FMKorea's title anchor is title-only; the meta sits in a
        // sibling info div whose "n 분 전" the generic classifier
        // misreads as the author ("분"). Parse the rows directly.
        if hostMatches(forumURL, domain: "fmkorea.com"),
           let posts = fmkoreaPosts(html: html, baseURL: baseURL), !posts.isEmpty {
            return posts
        }
        let links = parseRichLinks(html: html, baseURL: baseURL)
        let forumNormalized = normalizedURL(forumURL)
        // Post-like means it identifies one post, not a board: a wr_id / no=
        // query, or a numeric id at the end of the path (e.g. /park/12345,
        // /humor/12345, /square/12345). A bare board URL such as
        // /service/board/news or /bbs/board.php?bo_table=free must NOT
        // count as a post.
        func isPostLike(_ url: String) -> Bool {
            let lower = url.lowercased()
            if lower.contains("wr_id=") || lower.contains("view.php?no=") { return true }
            // 뽐뿌 posts: view.php?id={board}&no={post} (desktop) /
            // bbs_view.php?id={board}&no={post} (mobile).
            if (lower.contains("view.php?") || lower.contains("bbs_view.php?")),
               lower.contains("&no=") { return true }
            // DCInside post URLs carry the id in the query
            // (/board/view/?id=dcbest&no=123); the path alone is
            // just /board/view.
            if hostMatches(forumURL, domain: "dcinside.com"),
               lower.contains("/board/view"), lower.contains("no=") { return true }
            // Test the PATH, not the full URL: Clien post hrefs carry a
            // query string (/service/board/park/19306815?od=T31&po=0&…),
            // which defeated the end-anchored regex and filtered out
            // every regular post (only query-less notice rows survived).
            let path = URLComponents(string: url)?.path ?? url
            // Ruliweb board/section links also end in digits
            // (/family/249, /community/board/300143) and filled the
            // post list; only /read/<id> is a post there.
            if hostMatches(forumURL, domain: "ruliweb.com") {
                return path.range(of: "/read/\\d+/?$", options: .regularExpression) != nil
            }
            // Inven board roots end in digits too (/board/webzine/2097);
            // posts add a second numeric segment. Exclude the root shape
            // only, so other Inven post shapes still count.
            if hostMatches(forumURL, domain: "inven.co.kr"),
               path.range(of: "^/board/webzine/\\d+/?$", options: .regularExpression) != nil {
                return false
            }
            if let regex = try? NSRegularExpression(pattern: "/\\d+/?$", options: []),
               regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil {
                return true
            }
            return false
        }
        func isBoardOrNav(_ title: String, url: String) -> Bool {
            let lower = url.lowercased()
            if boardPatterns.contains(where: { lower.contains($0) }) && !isPostLike(url) { return true }
            return containsExcluded(title, url: url)
                || title == "목록" || title == "홈" || title == "메인"
        }

        var seen: Set<String> = []
        var posts: [Post] = []
        // This forum's slug, for the URL board check in makeRichPost:
        // nil for non-Damoang forums, and for Damoang aggregate pages
        // (새글/모아보기/공감글/소모임 index), whose rows legitimately
        // link to many boards' posts.
        let forumSlug: String? = {
            guard let slug = damoangBoardSlug(for: forumURL) else { return nil }
            guard !damoangAggregateSlugs.contains(slug) else { return nil }
            return slug
        }()
        // Pass 1: post-like links.
        for link in links {
            guard isSameHost(link.url, as: baseURL) else { continue }
            guard isPostLike(link.url) else { continue }
            guard link.title.count >= 4 else { continue }
            guard !isBoardOrNav(link.title, url: link.url) else { continue }
            let normalized = Self.canonicalURLString(normalizedURL(link.url))
            guard normalized != forumNormalized, !seen.contains(normalized) else { continue }
            guard let post = makeRichPost(link: link, url: normalized, ownLabels: ownLabels, forumSlug: forumSlug) else { continue }
            seen.insert(normalized)
            posts.append(post)
            if posts.count >= 50 { break }
        }
        // Pass 2: if nothing post-like was found, fall back to generic
        // same-host links with a longer title (enriched the same way).
        if posts.isEmpty {
            for link in links {
                guard isSameHost(link.url, as: baseURL) else { continue }
                guard link.title.count >= 8 else { continue }
                guard !isBoardOrNav(link.title, url: link.url) else { continue }
                let normalized = Self.canonicalURLString(normalizedURL(link.url))
                guard normalized != forumNormalized, !seen.contains(normalized) else { continue }
                guard let post = makeRichPost(link: link, url: normalized, ownLabels: ownLabels, forumSlug: forumSlug) else { continue }
                seen.insert(normalized)
                posts.append(post)
                if posts.count >= 50 { break }
            }
        }
        // Damoang embeds postsData with the author name and author_id
        // per post. The name is authoritative: aggregate rows
        // (공감글/새글/모아보기) carry no author segment after the
        // title, so the segment scan finds nothing and the row used
        // to show the next row's first title word as its author
        // (e.g. 큐리스's post listed under "김어준과", the next
        // title's first word). Overwrite the parsed author with the
        // postsData name whenever it is present; author_id feeds the
        // signed-in user's member-memo lookup.
        if hostMatches(forumURL, domain: "damoang.net") {
            var authors: [String: String] = [:]
            var authorIDs: [String: String] = [:]
            let pattern = #"id:(\d+),title:"(?:[^"\\]|\\.)*",author:"((?:[^"\\]|\\.)*)",author_id:"([^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = html as NSString
                for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                    let id = ns.substring(with: match.range(at: 1))
                    authors[id] = unescapeJSString(ns.substring(with: match.range(at: 2)))
                    authorIDs[id] = ns.substring(with: match.range(at: 3))
                }
            }
            for index in posts.indices {
                if let id = damoangPostID(from: posts[index].url) {
                    if let author = authors[id], !author.isEmpty {
                        posts[index].author = author
                    }
                    posts[index].authorID = authorIDs[id]
                }
            }
        }
        return posts
    }

    /// The signed-in user's memos about these Damoang members:
    /// GET /api/v1/members/batch/memo?ids=... with the web view's
    /// session cookies. Empty when signed out or on any failure.
    @MainActor
    func fetchDamoangMemos(authorIDs: [String]) async -> [String: (content: String, color: String)] {
        let ids = Array(Set(authorIDs)).filter { !$0.isEmpty }
        guard !ids.isEmpty else { return [:] }
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        let damoangCookies = cookies.filter { $0.domain.lowercased().contains("damoang.net") }
        guard !damoangCookies.isEmpty else { return [:] }
        let query = ids.map { $0.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0 }
            .joined(separator: ",")
        guard let url = URL(string: "https://damoang.net/api/v1/members/batch/memo?ids=\(query)") else { return [:] }
        var request = URLRequest(url: url)
        request.setValue(damoangCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "),
                         forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dict = json["data"] as? [String: Any] else { return [:] }
        var result: [String: (content: String, color: String)] = [:]
        for (id, value) in dict {
            guard let entry = value as? [String: Any],
                  let content = entry["content"] as? String, !content.isEmpty else { continue }
            result[id] = (content, entry["color"] as? String ?? "yellow")
        }
        return result
    }

    /// Author member ids for one board page from the site's own
    /// v1 API (the public boards API has no author_id). Needs the
    /// web view session cookies; empty when signed out/blocked.
    @MainActor
    func fetchDamoangAuthorIDs(boardSlug: String, page: Int) async -> [String: String] {
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        let damoangCookies = cookies.filter { $0.domain.lowercased().contains("damoang.net") }
        guard !damoangCookies.isEmpty,
              let url = URL(string: "https://damoang.net/api/v1/boards/\(boardSlug)/posts?page=\(page)&limit=30")
        else { return [:] }
        var request = URLRequest(url: url)
        request.setValue(damoangCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "),
                         forHTTPHeaderField: "Cookie")
        request.setValue("https://damoang.net/\(boardSlug)", forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        let rows: [[String: Any]]
        if let array = json["data"] as? [[String: Any]] { rows = array }
        else if let dict = json["data"] as? [String: Any],
                let array = dict["posts"] as? [[String: Any]] { rows = array }
        else { return [:] }
        var result: [String: String] = [:]
        for row in rows {
            let id = (row["id"] as? NSNumber)?.stringValue ?? row["id"] as? String
            if let id, let authorID = row["author_id"] as? String {
                result[id] = authorID
            }
        }
        return result
    }

    // MARK: - Rich post enrichment

    /// Short board labels (Damoang shows one before the title, e.g. "자유").
    /// A segment equal to one of these is a label, never the title.
    private let boardLabels: Set<String> = [
        "자유", "새소식", "소식", "사용기", "알뜰", "알뜰구매", "강좌", "팁",
        "질문", "나눔", "갤러리", "주식", "굴러", "경로", "음악", "AI",
        "자유게시판", "새로운 소식", "질문과 답변", "공지", "홍보", "필독",
        // Damoang category prefixes (말머리) that are not board
        // names: the title is the segment right after them. Without
        // these, title selection fell back to the longest segment
        // and a last-comment segment ("앙팡 · 12/22 23:03") beat a
        // short real title (AI당, 2026-12-23).
        "잡담", "정보",
    ]

    /// A last-comment segment ("앙팡 · 12/22 23:03") — meta, never
    /// the title, however long it is.
    private func isLastCommentSegment(_ text: String) -> Bool {
        text.range(of: "·\\s*\\d{1,2}/\\d{1,2}\\s+\\d{1,2}:\\d{2}$",
                   options: .regularExpression) != nil
    }

    /// Every string that can appear as a board-name segment in a post
    /// row: the short labels above plus Damoang's full board names.
    /// Used to spot cross-board widget rows (see makeRichPost). "공지"
    /// and "홍보" are deliberately NOT in here: notice rows must be
    /// kept, and promo rows are already dropped by the "홍보" check.
    private let boardLabelVocabulary: Set<String> = [
        "자유", "새소식", "소식", "사용기", "알뜰", "알뜰구매", "강좌", "팁",
        "질문", "나눔", "갤러리", "주식", "굴러", "경로", "음악", "AI",
        "자유게시판", "새로운 소식", "질문과 답변", "강좌/팁",
        "직접홍보", "모아보기", "공감글", "소모임", "새글", "공지사항",
        "버그제보", "다모앙 만들기", "이벤트 제안", "앙리포트", "소명게시판",
        "회원 신고", "광고/바이럴 신고", "이용제한 기록",
        "굴러간당", "주식한당", "AI당", "경로당",
        "Rock & Metal 음악당", "Rock", "앙뮤직", "정보당",
    ]

    private func isPureNumber(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isNumber }
    }

    private func isDateLike(_ text: String) -> Bool {
        firstDateMatch(in: text) != nil
    }

    /// First date-looking match in the text, kept as-is: HH:MM, MM.DD,
    /// YYYY-MM-DD / YYYY.MM.DD, MM-DD, "오늘", "어제", "N분 전", "N시간 전".
    private func firstDateMatch(in text: String) -> String? {
        let pattern = "\\d{1,2}:\\d{2}|\\d{4}[-./]\\d{1,2}[-./]\\d{1,2}|\\d{1,2}\\.\\d{2}|\\d{2}-\\d{2}|오늘|어제|\\d+분 전|\\d+시간 전"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range])
    }

    /// A date-shaped token: exactly MM.DD ("12.10", "12.09", "1.4").
    /// Damoang's older rows show the date where a view count would
    /// sit, and the parser used to mistake that date token for the
    /// view count (see isViewsLike). Exposed (not private) so the
    /// API enrichment in PostListView can spot — and overwrite —
    /// a views value that is really a date.
    func isDateShaped(_ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: "^\\d{1,2}\\.\\d{1,2}$", options: []) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// A views-looking token: digits, optionally with "." and a "k"/"만"
    /// suffix ("501", "1.4k", "2만"). Kept as text, never converted.
    /// Never a date-shaped token: "12.10" matches the digit/dot
    /// shape above, but it is the row's date, not its view count —
    /// assigning it to viewsText is what showed "👁 12.10" on older
    /// /new rows. "1.4k" is still accepted: the "k" suffix means it
    /// cannot match the date pattern.
    private func isViewsLike(_ text: String) -> Bool {
        guard !isDateShaped(text) else { return false }
        guard let regex = try? NSRegularExpression(pattern: "^\\d[\\d,.]*\\s*(k|만)?$", options: [.caseInsensitive]) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// True when the whole segment is a date/time meta token ("7시간 전",
    /// "12.15", "15:07", "12.15 00:27", "오늘") — as opposed to a title
    /// that merely contains a date word. isDateLike matches anywhere in
    /// the text, so a title like `어제 "오늘이 제일 싸다"면서요.` counted
    /// as a date and was skipped as a title candidate, leaving the
    /// views segment ("1.5k") to be picked as the title (공감글,
    /// 2026-12-15). Title selection must use this anchored check.
    private func isDateSegment(_ text: String) -> Bool {
        let pattern = "^(오늘|어제|\\d+분 전|\\d+시간 전|\\d{1,2}:\\d{2}|\\d{4}[-./]\\d{1,2}[-./]\\d{1,2}( \\d{1,2}:\\d{2})?|\\d{1,2}\\.\\d{2}( \\d{1,2}:\\d{2})?|\\d{2}-\\d{2}( \\d{1,2}:\\d{2})?)$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// True for a standalone comment-count segment ("[8]").
    private func isCommentCountSegment(_ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: "^\\[\\d+\\]$", options: []) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Row meta labels ("조회:", "추천", "댓글수"…) — never an author
    /// name. 오늘의유머 rows carry "조회: 123" after the title link,
    /// and the author fallback took "조회:" as the author.
    private func isMetaLabel(_ text: String) -> Bool {
        let labels: Set<String> = ["조회", "조회수", "추천", "추천수", "공감", "공감수",
                                   "댓글", "댓글수", "작성자", "날짜", "등록일"]
        return labels.contains(text.trimmingCharacters(in: CharacterSet(charactersIn: ":：")))
    }

    /// Theqoo post rows. Each row is an empty overlay anchor
    /// (<a class="list-link">) followed by sibling elements carrying
    /// the fields: notices have a notice-el span (title + optional
    /// reply_count), regular rows a list-element with title_span,
    /// date, 조회 views, and an optional reply anchor with the comment
    /// count. Fields are read from the markup between one list-link
    /// and the next, so a missing field can never bleed in from the
    /// following row. No author/likes in Theqoo's list.
    private func theqooPosts(html: String, baseURL: URL) -> [Post]? {
        let pattern = "<a href=\"([^\"]+)\" class=\"list-link\"></a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var posts: [Post] = []
        var seen: Set<String> = []
        for (index, match) in matches.enumerated() {
            guard match.numberOfRanges >= 2,
                  let hrefRange = Range(match.range(at: 1), in: html),
                  let resolved = URL(string: String(html[hrefRange]), relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            let chunkStart = match.range.location + match.range.length
            let nextStart = index + 1 < matches.count ? matches[index + 1].range.location : nsHTML.length
            let chunkEnd = min(nextStart, chunkStart + 1500)
            guard chunkEnd > chunkStart else { continue }
            let chunk = nsHTML.substring(with: NSRange(location: chunkStart, length: chunkEnd - chunkStart))
            if let rawTitle = firstCapture("<span class=\"notice-el\">\\s*<span[^>]*>(.*?)</span>", in: chunk) {
                let title = cleanText(stripTags(rawTitle))
                guard title.count >= 2 else { continue }
                seen.insert(url)
                posts.append(Post(
                    title: title,
                    url: url,
                    commentCount: firstCapture("class=\"reply_count\">(\\d+)</span>", in: chunk).flatMap { Int($0) },
                    isNotice: true
                ))
            } else if let rawTitle = firstCapture("<span class=\"title_span\">(.*?)</span>", in: chunk) {
                let title = cleanText(stripTags(rawTitle))
                guard title.count >= 2 else { continue }
                seen.insert(url)
                posts.append(Post(
                    title: title,
                    url: url,
                    commentCount: firstCapture("class=\"reply m-list-reply\">(\\d+)</a>", in: chunk).flatMap { Int($0) },
                    dateText: firstCapture("<li class=\"date el\">([^<]*)</li>", in: chunk).map { cleanText($0) },
                    viewsText: firstCapture("<li class=\"hit el\">조회\\s*([\\d,]+)</li>", in: chunk),
                    isNotice: false
                ))
            }
            if posts.count >= 50 { break }
        }
        return posts.isEmpty ? nil : posts
    }

    /// FMKorea post rows: <div class="rt_area"> blocks with an h3
    /// title anchor (notices carry a "pop list notice" badge, popular
    /// rows a "pop list" 인기 badge and an index.php?document_srl=
    /// href) and an info div of icon spans — fa-clock-o date
    /// ("1 분 전", "12.12"), fa-bars category, fa-user author,
    /// fa-eye 조회 views, fa-star 추천 likes. Comment counts are a
    /// comment_count "[n]" span inside the title anchor. Fields are
    /// read from the markup between one rt_area and the next.
    /// document_srl hrefs are rewritten to the canonical /{srl} form
    /// (the query form would normalize-collide across popular rows).
    /// Markup verified against a captured m.fmkorea.com board page
    /// (the site blocks this server's fetches).
    private func fmkoreaPosts(html: String, baseURL: URL) -> [Post]? {
        guard let regex = try? NSRegularExpression(pattern: "<div class=\"rt_area\">", options: [.caseInsensitive]) else { return nil }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var posts: [Post] = []
        var seen: Set<String> = []
        for (index, match) in matches.enumerated() {
            let chunkStart = match.range.location
            let nextStart = index + 1 < matches.count ? matches[index + 1].range.location : nsHTML.length
            let chunkEnd = min(nextStart, chunkStart + 3000)
            guard chunkEnd > chunkStart else { continue }
            let chunk = nsHTML.substring(with: NSRange(location: chunkStart, length: chunkEnd - chunkStart))
            guard let href = firstCapture("<h3[^>]*>.*?<a href=\"([^\"]+)\">", in: chunk),
                  let rawTitle = firstCapture("<h3[^>]*>.*?<a href=\"[^\"]+\">(.*?)</a>", in: chunk) else { continue }
            var title = cleanText(stripTags(rawTitle))
            let commentCount = firstCapture("class=\"comment_count\">\\[(\\d+)\\]</span>", in: chunk).flatMap { Int($0) }
            if let commentCount, title.hasSuffix("[\(commentCount)]") {
                title = String(title.dropLast("[\(commentCount)]".count))
                    .trimmingCharacters(in: .whitespaces)
            }
            guard title.count >= 2 else { continue }
            let path = firstCapture("document_srl=(\\d+)", in: href).map { "/\($0)" } ?? href
            guard let resolved = URL(string: path, relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            // "1 분 전" → "1분 전" (the site spaces the units out).
            let dateText = firstCapture("fa-clock-o\"></i>\\s*<b>([^<]+)</b>", in: chunk)
                .map { cleanText($0)
                    .replacingOccurrences(of: " 분 전", with: "분 전")
                    .replacingOccurrences(of: " 시간 전", with: "시간 전") }
            posts.append(Post(
                title: title,
                url: url,
                commentCount: commentCount,
                author: firstCapture("fa-user\"></i>\\s*([^<]+)</span>", in: chunk).map { cleanText($0) },
                dateText: dateText,
                viewsText: firstCapture("fa-eye\"></i><span>조회</span><b>([^<]+)</b>", in: chunk),
                likes: firstCapture("fa-star\"></i><span>추천</span><b>([^<]+)</b>", in: chunk).flatMap { Int($0) },
                isNotice: chunk.contains("pop list notice")
            ))
            if posts.count >= 50 { break }
        }
        return posts.isEmpty ? nil : posts
    }

    /// First capture group of `pattern` in `text`, or nil.
    private func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    /// A Clien mobile post row, extracted by its class hooks, or nil
    /// when the anchor is not one. The mobile row duplicates the like
    /// and comment counts (two layout copies); the first copy wins.
    /// Absent list_symph / list_reply means the site shows no like /
    /// comment count for the row, so those stay nil. Notice rows
    /// (/service/board/annonce/…) have no list-title-text: their title
    /// sits in the list_subject div, a 공지 badge marks them, and the
    /// author is the nickimg's alt text (운영자).
    private func clienMobilePost(link: RichLink, url: String) -> Post? {
        let inner = link.innerHTML
        func intField(_ pattern: String) -> Int? {
            firstCapture(pattern, in: inner).flatMap { Int($0) }
        }
        func textField(_ pattern: String) -> String? {
            guard let raw = firstCapture(pattern, in: inner) else { return nil }
            let cleaned = cleanText(raw)
            return cleaned.isEmpty ? nil : cleaned
        }
        if inner.contains("data-role=\"list-title-text\""), inner.contains("list_hit") {
            guard let title = textField("data-role=\"list-title-text\"[^>]*>([^<]*)<"),
                  title.count >= 2 else { return nil }
            return Post(
                title: title,
                url: url,
                commentCount: intField("class=\"list_reply\"[^>]*>\\s*<span[^>]*>(\\d+)</span>"),
                author: textField("class=\"nickname\"[^>]*>([^<]*)</span>"),
                avatarURL: link.avatarURL,
                dateText: textField("class=\"list_time\"[^>]*>\\s*<span>([^<]*)</span>"),
                viewsText: textField("class=\"list_hit\"[^>]*>\\s*<span>([^<]*)</span>"),
                likes: intField("class=\"list_symph\"[^>]*>\\s*<span>(\\d+)</span>"),
                isNotice: false
            )
        }
        if inner.contains("class=\"notice\""), inner.contains("data-role=\"cut-string\"") {
            guard let title = textField("data-role=\"cut-string\">([^<]*)<"),
                  title.count >= 2 else { return nil }
            return Post(
                title: title,
                url: url,
                commentCount: nil,
                author: textField("class=\"nickname\"[^>]*>([^<]*)</span>")
                    ?? textField("class=\"nickimg\"><img[^>]*alt=\"([^\"]*)\""),
                avatarURL: link.avatarURL,
                dateText: textField("class=\"list_time\"[^>]*>\\s*<span>([^<]*)</span>"),
                viewsText: nil,
                likes: nil,
                isNotice: true
            )
        }
        return nil
    }

    /// Build a Post from a rich link. Returns nil for promo rows (any
    /// segment equals "홍보"), for cross-board widget rows (see below),
    /// or when no usable title can be found. `forumSlug` is this
    /// forum's Damoang board slug ("free" for 자유게시판) — nil for
    /// non-Damoang forums and aggregate pages, where the URL board
    /// check does not apply.
    /// Arca Live rows: the anchor wraps the whole row (vrow-inner)
    /// with class-hooked fields — col-id (post number, or <b>Notice</b>
    /// / <b>공지</b> for notices), col-title (badge + span.title +
    /// span.info with an optional comment-count), col-author
    /// (data-filter nickname), col-time, col-view, col-rate (likes,
    /// may be negative or &nbsp;). Notice titles sit in a <b> instead
    /// of span.title. Markup verified against a captured arca.live
    /// channel page (the site blocks this server's fetches).
    private func arcaPost(link: RichLink, url: String) -> Post? {
        let inner = link.innerHTML
        guard inner.contains("vrow-inner") else { return nil }
        let isNotice = inner.contains("<b>Notice</b>") || inner.contains("<b>공지</b>")
        let rawTitle: String?
        if isNotice {
            rawTitle = firstCapture("col-title\">\\s*<b>(.*?)</b>", in: inner)
        } else {
            // span.title may contain an icon span; anchor the capture
            // on the following span.info so it spans the icon.
            rawTitle = firstCapture("class=\"title\">(.*?)</span>\\s*<span class=\"info\">", in: inner)
                ?? firstCapture("class=\"title\">(.*?)</span>", in: inner)
        }
        guard let rawTitle else { return nil }
        let title = cleanText(stripTags(rawTitle))
        guard title.count >= 2 else { return nil }
        return Post(
            title: title,
            url: url,
            commentCount: firstCapture("class=\"comment-count\">\\[(\\d+)\\]</span>", in: inner).flatMap { Int($0) },
            author: firstCapture("data-filter=\"([^\"]+)\"", in: inner).map { cleanText($0) },
            dateText: firstCapture("col-time\">\\s*<time[^>]*>([^<]+)</time>", in: inner).map { cleanText($0) },
            viewsText: firstCapture("col-view\">([\\d,]+)</span>", in: inner),
            likes: firstCapture("col-rate[^\"]*\">(-?\\d+)</span>", in: inner).flatMap { Int($0) },
            isNotice: isNotice
        )
    }

    private func makeRichPost(link: RichLink, url: String, ownLabels: Set<String>? = nil, forumSlug: String? = nil) -> Post? {
        let segments = link.segments
        // Promo rows (a "홍보" label) are ads, not posts.
        if segments.contains("홍보") { return nil }
        // Clien's mobile rows (the iPhone User-Agent makes clien.net
        // redirect to m.clien.net) carry every field inside the anchor
        // as class-hooked elements with bare numbers — the segment
        // classifier below misreads them (comment/view counts land as
        // likes, comments vanish). Extract by class instead. The
        // desktop table layout has no such hooks and never reaches
        // this path.
        if let clien = clienMobilePost(link: link, url: url) {
            return clien
        }
        // Arca rows likewise wrap the whole row in the anchor with
        // class-hooked fields (vrow-inner/col-title/col-author/…);
        // the segment classifier would take the whole row text as the
        // title. Extract by class instead.
        if let arca = arcaPost(link: link, url: url) {
            return arca
        }
        // URL board check: a Damoang post URL is /{boardSlug}/{digits}.
        // Some widget rows carry no board name at all — no segment, no
        // followingText token (the "?"-avatar rows with no meta, e.g. a
        // Rock & Metal 음악당 post slipped into 자유게시판) — so the
        // label checks below miss them. If the URL's board differs
        // from this forum's board, the row belongs to that board, not
        // this one. Only exact post URLs are checked: board pages,
        // aggregate pages, external links, and any other shape return
        // nil from damoangPostBoardSlug and are never dropped.
        // Global notices pinned on every board link to the notice
        // board, not this one — they are part of this list, not
        // cross-board widget rows (소모임 관리자 페이지 안내 /
        // [긴급] 뮤즈… on AI당, 2026-12-23). Notice rows are exempt
        // from the URL and label checks below.
        let isNoticeRow = segments.contains("공지") || segments.contains("필독")
            || segments.contains { $0.hasPrefix("[긴급]") || $0.hasPrefix("[공지]") || $0.hasPrefix("[알림]") }
        if !isNoticeRow, let forumSlug,
           let postSlug = damoangPostBoardSlug(from: url),
           postSlug != forumSlug {
            return nil
        }
        // A post URL on this very board proves the row is ours, so
        // the label checks below must not drop it: Damoang category
        // prefixes (말머리) reuse board-label words — an AI당 post
        // categorized 사용기/질문/강좌, or a notice mentioning 소모임,
        // was dropped as a cross-board widget row (2026-12-23).
        let isOwnBoardPost = isNoticeRow || (forumSlug != nil
            && damoangPostBoardSlug(from: url) == forumSlug)
        // Cross-board widget rows: Damoang's board pages include a
        // "최근 소모임 이야기" widget whose rows link to OTHER boards'
        // posts and carry that board's name as a segment — AFTER the
        // title, which is why it was picked up as the author
        // ("주식한당", "AI당", "경로당", "Rock"). The title detector
        // below only sees a label BEFORE the title, so it does not
        // catch these; this check scans every segment against the full
        // board-name vocabulary instead. If the caller supplied this
        // forum's own labels and the row's first board-name segment is
        // a different board, skip the row. Rows with no board-name
        // segment are kept. The first hit wins, so a genuine row's own
        // label (which sits before the title, ahead of the author)
        // shields it even if the author's name happens to match another
        // board's name.
        if !isOwnBoardPost, let ownLabels,
           let label = segments.first(where: { boardLabelVocabulary.contains($0) }),
           !ownLabels.contains(label) {
            return nil
        }
        // Board-page widget rows, continued: on a Damoang board page
        // the widget's board name sits OUTSIDE the anchor, in the text
        // right after </a> (followingText) — that is also why it was
        // picked up as the author. When the anchor itself carries no
        // board-name segment, look at the first token of followingText
        // that survives the same skips the author fallback uses
        // (numbers, dates, views, "N", "[n]", short board labels);
        // the board name is that token either way, whether the date
        // comes before or after it ("주식한당 12-11" or
        // "12-11 주식한당"). If it names a different board, this row
        // belongs to that board's widget, not to this forum. Scoped to
        // Damoang: on table-based boards the first followingText token
        // is the author nickname, and nicknames such as "AI" or "Rock"
        // are in the vocabulary, so applying this there could drop
        // genuine posts.
        if !isOwnBoardPost, let ownLabels,
           normalizedHost(url) == "damoang.net",
           segments.first(where: { boardLabelVocabulary.contains($0) }) == nil {
            let firstMeaningful = link.followingText.split(separator: " ").map(String.init).first { token in
                token.count >= 1 && token.count <= 20
                    && !isPureNumber(token) && !isDateLike(token) && !isViewsLike(token)
                    && !token.hasPrefix("[") && !boardLabels.contains(token)
                    && token != "공지" && token != "홍보" && token != "N"
            }
            if let firstMeaningful, boardLabelVocabulary.contains(firstMeaningful),
               !ownLabels.contains(firstMeaningful) {
                return nil
            }
        }
        // Some Damoang notices carry no 공지 segment, only a bracketed
        // title prefix ("[긴급] 뮤즈 등 초대·추천 코드는…").
        let isNotice = isNoticeRow

        // Likes: the first segment that is a pure integer of 1–4 digits
        // (Damoang's heart count, e.g. "187"). Never strip a leading
        // number from the title itself — titles like "2026 패스포트…"
        // start with a 4-digit year and must stay intact.
        var likes: Int? = nil
        var likesIndex: Int? = nil
        for (index, segment) in segments.enumerated() {
            if isPureNumber(segment), segment.count <= 4, let value = Int(segment) {
                likes = value
                likesIndex = index
                break
            }
        }

        // Title: prefer the segment right after a board-label segment;
        // otherwise the longest segment that is not the likes, a date, a
        // views number, or a notice/promo label. Falls back to the plain
        // anchor text with a leading likes/board label stripped.
        var titleIndex: Int? = nil
        for (index, segment) in segments.enumerated() {
            guard boardLabels.contains(segment) else { continue }
            // Scan forward from the label: rows whose author has a
            // photo avatar carry the author's name as a segment
            // between the label and the title (the avatar block), and
            // that name repeats later in the meta segments — a real
            // title does not repeat. Skip repeated/short/meta
            // candidates instead of taking the immediate next segment
            // (which rendered the author as the title, e.g. "FV4030").
            var candidate = index + 1
            while candidate < segments.count {
                let text = segments[candidate]
                // Meta segments ([n] comments, views, date) sit after
                // the title — never scan past them, and never let one
                // become the title. "1.5k" is 4 chars and neither a
                // pure number nor a date, so without the views check
                // it was picked as the title whenever the real title
                // was skipped (공감글, 2026-12-15).
                if isCommentCountSegment(text) || isViewsLike(text) || isDateSegment(text)
                    || isLastCommentSegment(text) {
                    break
                }
                let repeatsLater = segments[(candidate + 1)...].contains(text)
                if text.count >= 4, !isPureNumber(text), !boardLabels.contains(text),
                   text != "공지", text != "홍보", text != "N", !repeatsLater {
                    titleIndex = candidate
                    break
                }
                candidate += 1
            }
            if titleIndex != nil { break }
        }
        if titleIndex == nil {
            // Longest remaining segment that is not meta. This recovers
            // titles the scan above skipped: short titles (<4 chars)
            // and repeated titles. Date words inside a title are fine
            // (isDateSegment, not isDateLike); count-like segments
            // ([n], views, pure numbers) and board labels never win.
            var bestLength = 0
            for (index, segment) in segments.enumerated() {
                if index == likesIndex { continue }
                if segment == "공지" || segment == "홍보" || segment == "N" { continue }
                if boardLabels.contains(segment) { continue }
                if isPureNumber(segment) || isDateSegment(segment)
                    || isViewsLike(segment) || isCommentCountSegment(segment)
                    || isLastCommentSegment(segment) { continue }
                if segment.count > bestLength {
                    bestLength = segment.count
                    titleIndex = index
                }
            }
        }
        var cleanTitle: String
        if let titleIndex {
            cleanTitle = segments[titleIndex]
        } else {
            // No usable segments: use the plain anchor text, minus a
            // leading likes number / board label if it matches them.
            cleanTitle = link.title
            if let likes, cleanTitle.hasPrefix("\(likes) ") {
                cleanTitle = String(cleanTitle.dropFirst("\(likes) ".count))
            }
            for label in boardLabels where cleanTitle.hasPrefix(label + " ") {
                cleanTitle = String(cleanTitle.dropFirst(label.count + 1))
                break
            }
            guard cleanTitle.count >= 2 else { return nil }
        }

        // Trailing "[12]" is the comment count; trailing " N" is a
        // new-post marker, not part of the title. On Damoang the comment
        // count is also its own "[12]" segment, not part of the title.
        var commentCount: Int? = nil
        if let regex = try? NSRegularExpression(pattern: "\\[(\\d+)\\]\\s*$", options: []),
           let match = regex.firstMatch(in: cleanTitle, range: NSRange(cleanTitle.startIndex..., in: cleanTitle)),
           let digitsRange = Range(match.range(at: 1), in: cleanTitle),
           let fullRange = Range(match.range, in: cleanTitle) {
            commentCount = Int(cleanTitle[digitsRange])
            cleanTitle = String(cleanTitle[..<fullRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if commentCount == nil {
            for segment in segments {
                guard let regex = try? NSRegularExpression(pattern: "^\\[(\\d+)\\]$", options: []),
                      let match = regex.firstMatch(in: segment, range: NSRange(segment.startIndex..., in: segment)),
                      let digitsRange = Range(match.range(at: 1), in: segment) else { continue }
                commentCount = Int(segment[digitsRange])
                break
            }
        }
        if cleanTitle.hasSuffix(" N") {
            cleanTitle = String(cleanTitle.dropLast(2))
        }
        guard !cleanTitle.isEmpty else { return nil }
        // A count/date token is never a title — drop the row rather
        // than show "1.5k" as one.
        guard !isViewsLike(cleanTitle), !isCommentCountSegment(cleanTitle),
              !isDateSegment(cleanTitle) else { return nil }

        // Author: the first segment after the title that looks like a
        // name (1–20 chars, not a number / date / views / label).
        // Damoang puts a bare "N" new-post marker in its own segment
        // right after the title — that is NOT the author, so skip it
        // (and keep scanning) instead of taking it. Otherwise the first
        // token of the following text (table-based boards put the author
        // in a cell after the title link) — but never on Damoang: its
        // rows are whole-row anchors, so the following text is the
        // NEXT row, and aggregate rows (공감글 etc.) with no author
        // segment showed the next title's first word as the author.
        // Damoang's real author comes from postsData (extractPosts).
        var author: String? = nil
        if let titleIndex {
            for candidate in segments.dropFirst(titleIndex + 1) {
                guard candidate.count >= 1, candidate.count <= 20,
                      !isPureNumber(candidate), !isDateLike(candidate), !isViewsLike(candidate),
                      !candidate.hasPrefix("["), !boardLabels.contains(candidate),
                      candidate != "공지", candidate != "홍보", candidate != "N", !isMetaLabel(candidate) else { continue }
                author = candidate
                break
            }
        }
        if author == nil, !hostMatches(url, domain: "damoang.net") {
            for token in link.followingText.split(separator: " ").map(String.init) {
                guard token.count >= 1, token.count <= 20,
                      !isPureNumber(token), !isDateLike(token), !isViewsLike(token),
                      !token.hasPrefix("["), !boardLabels.contains(token),
                      !boardLabelVocabulary.contains(token),
                      token != "공지", token != "홍보", token != "N", !isMetaLabel(token) else { continue }
                author = token
                break
            }
        }

        // Date + views: search the segments after the title, then the
        // following text, in order. Views is the views-like token that
        // comes right after the date in the same text.
        var dateText: String? = nil
        var viewsText: String? = nil
        let tailSegments: [String]
        if let titleIndex {
            tailSegments = Array(segments.dropFirst(titleIndex + 1))
        } else {
            tailSegments = segments
        }
        let searchTexts = tailSegments + [link.followingText]
        for text in searchTexts {
            if let date = firstDateMatch(in: text) {
                dateText = date
                // Views: first views-like token after the date in this text.
                if let dateRange = text.range(of: date) {
                    let afterDate = String(text[dateRange.upperBound...])
                    for token in afterDate.split(separator: " ").map(String.init) {
                        if isViewsLike(token) {
                            viewsText = token
                            break
                        }
                        // Stop at the next non-number token: views sit
                        // directly after the date, not later in the text.
                        if !isPureNumber(token) { break }
                    }
                }
                break
            }
        }
        // If no date was found but a views-like segment follows the author,
        // take it as views (some boards show views without a date column).
        if viewsText == nil {
            for segment in tailSegments where isViewsLike(segment) && segment != String(likes ?? -1) {
                viewsText = segment
                break
            }
        }

        // Labeled counts ("조회: 1,234") sit outside the date-adjacent
        // position the scan above reads; take the number after the
        // label when views is still missing.
        if viewsText == nil {
            for text in searchTexts {
                if let regex = try? NSRegularExpression(pattern: "조회(?:수)?\\s*[:：]?\\s*([\\d,]+)"),
                   let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                   let range = Range(match.range(at: 1), in: text) {
                    viewsText = String(text[range])
                    break
                }
            }
        }

        return Post(
            title: cleanTitle, url: url, commentCount: commentCount,
            author: author, avatarURL: link.avatarURL,
            dateText: dateText, viewsText: viewsText,
            likes: likes, isNotice: isNotice
        )
    }

    // MARK: - AI site config (generic config-driven parser)

    /// Board groups from a SiteConfig: headings open groups,
    /// anchors whose href matches boardLinkPattern join them.
    func configForumGroups(community: Community, config: SiteConfig, html: String) -> [ForumGroup]? {
        guard config.validationProblems.isEmpty,
              let baseURL = URL(string: config.menuURL ?? config.baseURL)
        else { return nil }
        // Fallback ladder: script -> v1 regex patterns -> built-in
        // parsers (the caller). A script that throws, times out,
        // or returns nothing falls through to the regex rung.
        if config.hasScript,
           let groups = scriptForumGroups(community: community, config: config, html: html, baseURL: baseURL),
           !groups.isEmpty {
            return groups
        }
        guard !config.boardLinkPattern.isEmpty,
              let boardRegex = try? NSRegularExpression(pattern: config.boardLinkPattern, options: [.caseInsensitive])
        else { return nil }
        let headingPattern = config.groupHeadingPattern ?? "<h[234][^>]*>(.*?)</h[234]>"
        let pattern = "(?:\(headingPattern))|<a\\s[^>]*href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>(.*?)</a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        var groups: [ForumGroup] = [ForumGroup(name: "게시판", forums: [])]
        var seen: Set<String> = []
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            // Heading alternative: its capture is group 1 when the
            // heading pattern has one group; anchor href/text are
            // the last two groups either way.
            let last = match.numberOfRanges - 1
            let hrefIndex = last - 1
            if match.range(at: hrefIndex).location == NSNotFound {
                if match.numberOfRanges > 2, match.range(at: 1).location != NSNotFound,
                   let headingRange = Range(match.range(at: 1), in: html) {
                    let name = cleanText(stripTags(String(html[headingRange])))
                    if !name.isEmpty, name.count <= 30,
                       !groups.contains(where: { $0.name == name }) {
                        groups.append(ForumGroup(name: name, forums: []))
                    } else if let existing = groups.firstIndex(where: { $0.name == name }) {
                        let group = groups.remove(at: existing)
                        groups.append(group)
                    }
                }
                continue
            }
            guard let hrefRange = Range(match.range(at: hrefIndex), in: html),
                  let textRange = Range(match.range(at: last), in: html) else { continue }
            let href = String(html[hrefRange]).replacingOccurrences(of: "&amp;", with: "&")
            guard boardRegex.firstMatch(in: href, range: NSRange(href.startIndex..., in: href)) != nil,
                  let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let name = cleanText(stripTags(String(html[textRange])))
            guard !name.isEmpty, name.count <= 60 else { continue }
            let url = normalizedURL(resolved.absoluteString)
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            groups[groups.count - 1].forums.append(
                Forum(name: name, url: url, communityName: community.name, siteConfig: config))
        }
        groups = groups.filter { !$0.forums.isEmpty }
        return groups.isEmpty ? nil : groups
    }

    /// Posts from a SiteConfig: anchors matching postLinkPattern,
    /// title from the anchor, fields from the config's regexes
    /// applied to the surrounding row HTML, with the generic row
    /// classifier filling whatever the config does not specify.
    func configPosts(config: SiteConfig, html: String, baseURL: URL,
                     page: Int = 1, boardName: String? = nil, boardURL: String? = nil) -> [Post]? {
        guard config.validationProblems.isEmpty else { return nil }
        if config.hasScript,
           let posts = scriptPosts(config: config, html: html, baseURL: baseURL,
                                   page: page, boardName: boardName, boardURL: boardURL),
           !posts.isEmpty {
            return posts
        }
        guard !config.postLinkPattern.isEmpty,
              let postRegex = try? NSRegularExpression(pattern: config.postLinkPattern, options: [.caseInsensitive])
        else { return nil }
        var posts: [Post] = []
        var seen: Set<String> = []
        for link in parseRichLinks(html: html, baseURL: baseURL) {
            let href = link.url.replacingOccurrences(of: "&amp;", with: "&")
            guard postRegex.firstMatch(in: href, range: NSRange(href.startIndex..., in: href)) != nil,
                  let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else { continue }
            let url = Self.canonicalURLString(normalizedURL(resolved.absoluteString))
            guard !seen.contains(url) else { continue }
            guard var post = makeRichPost(link: link, url: url) else { continue }
            let context = link.innerHTML + " " + link.followingText
            if let value = configField(config.authorPattern, in: context) { post.author = value }
            if let value = configField(config.datePattern, in: context) { post.dateText = value }
            if let value = configField(config.viewsPattern, in: context) { post.viewsText = value }
            if let value = configField(config.likesPattern, in: context) {
                post.likes = Int(value.replacingOccurrences(of: ",", with: ""))
            }
            if let value = configField(config.commentCountPattern, in: context) {
                post.commentCount = Int(value.replacingOccurrences(of: ",", with: ""))
            }
            seen.insert(url)
            posts.append(post)
            if posts.count >= 100 { break }
        }
        return posts.isEmpty ? nil : posts
    }

    // MARK: - Script config (v2) extraction

    /// Board groups from a v2 script's `boards(html, url)`.
    /// Row URLs resolve against the menu page and canonicalize
    /// like v1 rows; off-host rows are allowed (CDN-hosted
    /// boards exist) — the import preview shows their host so
    /// deceptive links are visible before applying.
    private func scriptForumGroups(community: Community, config: SiteConfig,
                                   html: String, baseURL: URL) -> [ForumGroup]? {
        guard let script = config.script,
              let rows = try? SiteScriptEngine.shared.boards(
                  script: script, html: html, url: baseURL.absoluteString)
        else { return nil }
        var groups: [ForumGroup] = []
        var seen: Set<String> = []
        for row in rows {
            guard let resolved = URL(string: row.url, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            let url = Self.canonicalURLString(normalizedURL(resolved.absoluteString))
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            let forum = Forum(name: row.name, url: url,
                              communityName: community.name, siteConfig: config)
            appendBoards([forum], toGroupNamed: row.group ?? "게시판", in: &groups)
        }
        return groups.isEmpty ? nil : groups
    }

    /// Posts from a v2 script's `posts(html, url, page, board)`.
    /// Same URL rules as script boards; fields the script leaves
    /// absent stay blank.
    private func scriptPosts(config: SiteConfig, html: String, baseURL: URL,
                             page: Int, boardName: String?, boardURL: String?) -> [Post]? {
        guard let script = config.script,
              let rows = try? SiteScriptEngine.shared.posts(
                  script: script, html: html, url: baseURL.absoluteString,
                  page: page, boardName: boardName, boardURL: boardURL)
        else { return nil }
        var posts: [Post] = []
        var seen: Set<String> = []
        for row in rows {
            guard let resolved = URL(string: row.url, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            let url = Self.canonicalURLString(normalizedURL(resolved.absoluteString))
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            posts.append(Post(
                title: row.title, url: url,
                commentCount: row.comments,
                author: row.author,
                dateText: scriptDateText(row.date),
                viewsText: row.views,
                likes: row.likes,
                isNotice: row.notice))
        }
        return posts.isEmpty ? nil : posts
    }

    /// Script dates pass through as shown, except ISO 8601
    /// timestamps (API rows), which format like the built-in
    /// Damoang API rows: "MM.dd HH:mm" local time.
    private func scriptDateText(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFraction = ISO8601DateFormatter()
        isoNoFraction.formatOptions = [.withInternetDateTime]
        guard let date = iso.date(from: raw) ?? isoNoFraction.date(from: raw) else {
            return raw
        }
        let display = DateFormatter()
        display.locale = Locale(identifier: "ko_KR")
        display.timeZone = .current
        display.dateFormat = "MM.dd HH:mm"
        return display.string(from: date)
    }

    /// Where a v2 script wants page N fetched from, or nil when
    /// the script has no fetchURL / returns null / fails (the
    /// caller then uses its normal page URL). The returned URL
    /// is resolved against the board URL and must be http(s);
    /// fetching itself stays native (session/UA/encoding), and
    /// scripts never see cookies or auth headers.
    enum ScriptFetchTarget {
        /// No script / no fetchURL / script failed: use the
        /// caller's normal page URL.
        case useDefault
        /// fetchURL returned null: no more pages.
        case noMorePages
        case url(String)
    }

    func scriptFetchTarget(config: SiteConfig?, boardURL: String, page: Int,
                           boardName: String? = nil) -> ScriptFetchTarget {
        guard let config, config.hasScript, let script = config.script,
              let raw = try? SiteScriptEngine.shared.fetchURL(
                  script: script, url: boardURL, page: page,
                  boardName: boardName, boardURL: boardURL)
        else { return .useDefault }
        guard let raw else { return .noMorePages }
        guard let resolved = URL(string: raw, relativeTo: URL(string: boardURL))?.absoluteURL,
              let scheme = resolved.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { return .useDefault }
        return .url(resolved.absoluteString)
    }

    private func configField(_ pattern: String?, in text: String) -> String? {
        guard let pattern, !pattern.isEmpty,
              let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let value = cleanText(stripTags(String(text[range])))
        return value.isEmpty ? nil : value
    }

    // MARK: - Site structure summary (for AI analysis)

    /// Compact, structure-only summary of a page for an AI to
    /// generate a SiteConfig from: link counts grouped by path
    /// shape with samples, headings, and frequent class names.
    /// No post bodies or personal data — just URL shapes, short
    /// link/heading texts, and sanitized embedded-literal samples
    /// (field names/types/nesting; post titles, authors, and ids
    /// replaced with placeholders).
    func structureSummary(urlString: String, html: String) -> String {
        guard let baseURL = URL(string: urlString) else { return "" }
        var shapes: [String: (count: Int, samples: [String])] = [:]
        var boardLikePaths = Set<String>()
        for link in parseRichLinks(html: html, baseURL: baseURL) {
            guard let resolved = URL(string: link.url, relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            if resolved.path.range(of: "^/[A-Za-z][A-Za-z0-9_-]*(/[A-Za-z][A-Za-z0-9_-]*)?$",
                                   options: .regularExpression) != nil {
                boardLikePaths.insert(resolved.path)
            }
            var shape = resolved.path
            shape = shape.replacingOccurrences(of: "\\d+", with: "{n}", options: .regularExpression)
            if let query = resolved.query, !query.isEmpty {
                let keys = query.split(separator: "&").map { String($0.split(separator: "=").first ?? "") }
                shape += "?" + keys.sorted().joined(separator: "&")
            }
            var entry = shapes[shape] ?? (0, [])
            entry.count += 1
            let sample = "\(resolved.path)\(resolved.query.map { "?\($0)" } ?? "") — \(link.title.prefix(40))"
            if entry.samples.count < 3, !entry.samples.contains(sample) {
                entry.samples.append(sample)
            }
            shapes[shape] = entry
        }
        // Embedded hints first: the analysis sheet truncates the
        // summary (lineLimit), and the ⚠️ v2 warning must be the
        // part the user actually sees, not buried under links.
        let embedded = embeddedDataHints(html: html, boardLinkCount: boardLikePaths.count)
        var lines = ["URL: \(urlString)"]
        if !embedded.isEmpty { lines += [""] + embedded }
        let pagination = paginationHints(html: html, baseURL: baseURL)
        if !pagination.isEmpty { lines += [""] + pagination }
        let apiHints = apiURLHints(html: html)
        if !apiHints.isEmpty { lines += [""] + apiHints }
        lines += ["", "링크 경로 패턴 (개수순):"]
        for (shape, entry) in shapes.sorted(by: { $0.value.count > $1.value.count }).prefix(40) {
            lines.append("- \(shape) ×\(entry.count)")
            for sample in entry.samples { lines.append("    예: \(sample)") }
        }
        if let regex = try? NSRegularExpression(pattern: "<h[1234][^>]*>(.*?)</h[1234]>",
                                                 options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            let headings = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
                .compactMap { match -> String? in
                    guard let range = Range(match.range(at: 1), in: html) else { return nil }
                    let text = cleanText(stripTags(String(html[range])))
                    return text.isEmpty ? nil : text
                }
            if !headings.isEmpty {
                lines.append("")
                lines.append("제목 태그(h1~h4): " + headings.prefix(30).joined(separator: " | "))
            }
        }
        if let regex = try? NSRegularExpression(pattern: "class=\"([^\"]+)\"", options: [.caseInsensitive]) {
            var classes: [String: Int] = [:]
            for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let range = Range(match.range(at: 1), in: html) else { continue }
                for name in html[range].split(separator: " ") {
                    classes[String(name), default: 0] += 1
                }
            }
            let frequent = classes.sorted { $0.value > $1.value }.prefix(30)
                .map { "\($0.key)×\($0.value)" }
            if !frequent.isEmpty {
                lines.append("")
                lines.append("자주 쓰이는 class: " + frequent.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n")
    }


    /// Embedded-data hints for AI analysis: large JS/JSON literals
    /// (menus:[...], postsData, __NEXT_DATA__, application/json…)
    /// that carry board/post names and URLs as data instead of
    /// anchors. A v1 regex config only sees links, so boards that
    /// live only in such a literal (e.g. Damoang 소모임 boards in
    /// menus) silently go missing — surface the literal, its size
    /// and name/url counts, and warn to prefer a v2 script config
    /// when the embedded candidates outnumber board-like links.
    ///
    /// Counts alone left the AI unable to write the v2 script: it
    /// knew `menus` existed but not its field names or nesting, and
    /// the prompt forbids inventing them, so generation stopped.
    /// Each hint therefore carries 2–3 sanitized sample objects —
    /// structure only. Public navigation values (board title/url)
    /// stay, truncated; post titles, authors, member/post ids,
    /// body-like and credential-like fields become placeholders
    /// ("<string>", 123). Total sample text is capped.
    /// Pagination evidence for AI analysis: page links/params in
    /// anchors and any embedded `pagination` object keys. Without
    /// this, AIs saw a `pagination` field in postsData but no URL
    /// rule, refused to invent one, and shipped fetchURL that
    /// returns null past page 1 — a page-1-only config.
    private func paginationHints(html: String, baseURL: URL) -> [String] {
        var patterns: [String: Int] = [:]
        var examples: [String: String] = [:]
        for link in parseRichLinks(html: html, baseURL: baseURL) {
            guard let resolved = URL(string: link.url, relativeTo: baseURL)?.absoluteURL,
                  isSameHost(resolved.absoluteString, as: baseURL) else { continue }
            let path = resolved.path
            let query = resolved.query ?? ""
            var pattern: String? = nil
            if let match = query.range(of: "(?:^|&)(page|p|pg|pageNo|page_no|offset|start)=(\\d+)",
                                        options: .regularExpression) {
                let param = String(query[match]).split(separator: "=").first?
                    .trimmingCharacters(in: CharacterSet(charactersIn: "&")) ?? "page"
                pattern = "\(path)?\(param)={n}"
            } else if path.range(of: "/page/\\d+/?$", options: .regularExpression) != nil {
                pattern = path.replacingOccurrences(of: "\\d+/?$", with: "{n}",
                                                     options: .regularExpression)
            } else if path.range(of: "^/[A-Za-z][A-Za-z0-9_-]*/\\d+/?$",
                                  options: .regularExpression) != nil,
                      // Short nav labels only: a post title that
                      // merely contains 다음/next is a post link
                      // (/free/7937690), not a page pattern.
                      (link.title.trimmingCharacters(in: .whitespaces).count <= 6
                        && ["다음", "이전", "next", "prev", "more"].contains(where: {
                            link.title.lowercased().contains($0)
                        }))
                      || Int(link.title.trimmingCharacters(in: .whitespaces)) != nil {
                pattern = path.replacingOccurrences(of: "\\d+/?$", with: "{n}",
                                                     options: .regularExpression)
            }
            guard let pattern else { continue }
            patterns[pattern, default: 0] += 1
            if examples[pattern] == nil {
                examples[pattern] = "\(path)\(query.isEmpty ? "" : "?\(query)") — \(link.title.prefix(20))"
            }
        }
        var lines: [String] = []
        if !patterns.isEmpty {
            lines.append("페이지네이션 힌트 (실제 링크에서 관찰; fetchURL/paginationParam 근거):")
            for (pattern, count) in patterns.sorted(by: { $0.value > $1.value }).prefix(6) {
                lines.append("- \(pattern) ×\(count)  예: \(examples[pattern] ?? "")")
            }
        }
        if html.range(of: "\"?pagination\"?\\s*[:=]\\s*\\{", options: .regularExpression) != nil {
            lines.append(patterns.isEmpty
                ? "- 내장 pagination 객체 있음 (postsData 샘플/필드 목록 참고). 관찰된 페이지 링크 패턴은 없음."
                : "- 내장 pagination 객체 있음 (postsData 샘플/필드 목록 참고). 페이지 URL 규칙은 위 링크 패턴을 따르세요.")
        }
        return lines
    }

    /// API URL shapes observed in raw HTML (fetch/XHR strings,
    /// not just anchors): quoted /api/... URLs with numeric
    /// path segments generalized to {n} and query keys only
    /// (values dropped, so no tokens/ids leak). Without this,
    /// a board whose pages come from a JSON API showed no
    /// page-link pattern, and AIs fell back to ?page=N on the
    /// HTML URL — which such sites ignore.
    private func apiURLHints(html: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "[\"'`](/api/[^\"'`\\s<>]+)[\"'`]") else { return [] }
        var shapes: [String: Int] = [:]
        for match in regex.matches(in: html,
                                   range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            var raw = String(html[range])
            // Template-literal interpolations and escapes are
            // not part of the shape.
            raw = raw.replacingOccurrences(of: "\\/", with: "/")
            if let cut = raw.range(of: "${") { raw = String(raw[..<cut.lowerBound]) }
            let parts = raw.split(separator: "?", maxSplits: 1)
            var shape = String(parts[0])
            shape = shape.replacingOccurrences(
                of: "/\\d+(?=/|$)", with: "/{n}",
                options: .regularExpression)
            if parts.count > 1 {
                let keys = parts[1].split(separator: "&").map {
                    String($0.split(separator: "=").first ?? "")
                }.filter { !$0.isEmpty }
                if !keys.isEmpty {
                    shape += "?" + keys.sorted().joined(separator: "&")
                }
            }
            guard shape.count <= 120 else { continue }
            shapes[shape, default: 0] += 1
        }
        guard !shapes.isEmpty else { return [] }
        var lines = ["API URL 힌트 (HTML에서 관찰; fetchURL 근거):"]
        for (shape, count) in shapes.sorted(by: { $0.value > $1.value }).prefix(6) {
            lines.append("- \(shape) ×\(count)")
        }
        return lines
    }

    private func embeddedDataHints(html: String, boardLinkCount: Int) -> [String] {
        func count(_ pattern: String, in text: String) -> Int {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
            return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
        /// Bracket-balanced span starting at an opening [ or {,
        /// respecting quoted strings; capped for safety.
        func span(from start: String.Index) -> String? {
            var depth = 0, escaped = false
            var quote: Character? = nil
            var index = start
            let limit = html.index(start, offsetBy: 2_000_000, limitedBy: html.endIndex) ?? html.endIndex
            while index < limit {
                let ch = html[index]
                if let q = quote {
                    if escaped { escaped = false }
                    else if ch == "\\" { escaped = true }
                    else if ch == q { quote = nil }
                } else if ch == "\"" || ch == "'" { quote = ch }
                else if ch == "[" || ch == "{" { depth += 1 }
                else if ch == "]" || ch == "}" {
                    depth -= 1
                    if depth == 0 { return String(html[start...index]) }
                }
                index = html.index(after: index)
            }
            return nil
        }

        // MARK: Sanitized sample objects

        /// Top-level `key: value` fields of one {...} object literal.
        /// Values are raw literal text; nested brackets and quoted
        /// strings are respected, so a children:[...] value stays whole.
        func fields(in object: String) -> [(key: String, value: String)] {
            var result: [(key: String, value: String)] = []
            var index = object.startIndex
            func skipSpaceAndCommas() {
                while index < object.endIndex,
                      object[index].isWhitespace || object[index] == "," {
                    index = object.index(after: index)
                }
            }
            if index < object.endIndex, object[index] == "{" {
                index = object.index(after: index)
            }
            while index < object.endIndex {
                skipSpaceAndCommas()
                guard index < object.endIndex, object[index] != "}" else { break }
                // Key: quoted string or bare identifier.
                var key = ""
                if object[index] == "\"" || object[index] == "'" {
                    let q = object[index]
                    index = object.index(after: index)
                    var escaped = false
                    while index < object.endIndex {
                        let ch = object[index]
                        index = object.index(after: index)
                        if escaped { key.append(ch); escaped = false }
                        else if ch == "\\" { escaped = true }
                        else if ch == q { break }
                        else { key.append(ch) }
                    }
                } else {
                    while index < object.endIndex,
                          object[index].isLetter || object[index].isNumber
                            || object[index] == "_" || object[index] == "$" {
                        key.append(object[index])
                        index = object.index(after: index)
                    }
                }
                while index < object.endIndex, object[index].isWhitespace {
                    index = object.index(after: index)
                }
                guard index < object.endIndex, object[index] == ":" else { break }
                index = object.index(after: index)
                while index < object.endIndex, object[index].isWhitespace {
                    index = object.index(after: index)
                }
                // Value: up to the comma / closing brace at this level.
                let valueStart = index
                var depth = 0, escaped = false
                var quote: Character? = nil
                while index < object.endIndex {
                    let ch = object[index]
                    if let q = quote {
                        if escaped { escaped = false }
                        else if ch == "\\" { escaped = true }
                        else if ch == q { quote = nil }
                    } else if ch == "\"" || ch == "'" { quote = ch }
                    else if ch == "[" || ch == "{" { depth += 1 }
                    else if ch == "]" || ch == "}" {
                        if depth == 0 { break }
                        depth -= 1
                    } else if ch == ",", depth == 0 { break }
                    index = object.index(after: index)
                }
                let value = String(object[valueStart..<index])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty { result.append((key, value)) }
            }
            return result
        }

        /// Elements of one [...] array literal as raw texts.
        func elements(in array: String) -> [String] {
            var result: [String] = []
            var depth = 0, escaped = false
            var quote: Character? = nil
            var start: String.Index? = nil
            var index = array.startIndex
            while index < array.endIndex {
                let ch = array[index]
                if let q = quote {
                    if escaped { escaped = false }
                    else if ch == "\\" { escaped = true }
                    else if ch == q { quote = nil }
                } else if ch == "\"" || ch == "'" {
                    if depth == 1, start == nil { start = index }
                    quote = ch
                }
                else if ch == "[" || ch == "{" {
                    depth += 1
                    if depth == 2, start == nil { start = index }
                } else if ch == "]" || ch == "}" {
                    depth -= 1
                    if depth == 1, let s = start {
                        result.append(String(array[s...index]))
                        start = nil
                    } else if depth == 0, let s = start {
                        result.append(String(array[s..<index]))
                        start = nil
                    }
                } else if depth == 1 {
                    if ch == "," {
                        if let s = start {
                            let text = String(array[s..<index])
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if !text.isEmpty { result.append(text) }
                            start = nil
                        }
                    } else if start == nil, !ch.isWhitespace {
                        start = index
                    }
                }
                index = array.index(after: index)
            }
            return result
        }

        func sanitizedString(key: String, raw: String, literal: String) -> String {
            let lowerKey = key.lowercased()
            let lowerLiteral = literal.lowercased()
            // Never share these values, whatever the literal.
            let sensitive = ["author", "user", "member", "nickname", "email",
                             "phone", "token", "session", "password", "secret",
                             "cookie", "content", "body", "memo", "profile",
                             "avatar", "address", "ip"]
            if sensitive.contains(where: { lowerKey.contains($0) }) {
                return "\"<string>\""
            }
            if lowerKey == "id" || lowerKey.hasSuffix("_id") || lowerKey.hasSuffix("id") && lowerKey.count > 2 && !lowerKey.contains("slug") {
                return "\"<string-id>\""
            }
            // In post data, title/name are a post's title/author —
            // structure only, so placeholder them. In menu/board
            // data they are public navigation labels and stay.
            let postLike = lowerLiteral.contains("post")
            if postLike, ["title", "name", "subject", "writer"].contains(where: { lowerKey.contains($0) }) {
                return "\"<string>\""
            }
            var value = raw
            if value.count >= 2, let first = value.first, first == "\"" || first == "'" {
                value = String(value.dropFirst().dropLast())
            }
            value = cleanText(unescapeJSString(value))
            if ["date", "time", "datetime", "created", "updated"].contains(where: { lowerKey.contains($0) }) {
                // Keep the shape, not the moment: 2026-12-18 -> 0000-00-00.
                let shape = value.map { $0.isNumber ? "0" : $0 }
                return "\"\(String(shape.prefix(32)))\""
            }
            let keepKeys = ["title", "name", "label", "url", "href", "path",
                            "slug", "group", "category", "board", "menu",
                            "type", "kind", "icon", "class"]
            guard keepKeys.contains(where: { lowerKey.contains($0) }) else {
                return "\"<string>\""
            }
            if ["url", "href", "path"].contains(where: { lowerKey.contains($0) }),
               ["token", "session", "auth", "password", "key="].contains(where: { value.lowercased().contains($0) }),
               let q = value.firstIndex(of: "?") {
                value = String(value[..<q]) + "?…"
            }
            let clipped = String(value.prefix(64))
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(clipped)\""
        }

        func sanitizedValue(key: String, raw: String, literal: String, depth: Int) -> String {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = value.first else { return "null" }
            switch first {
            case "{":
                return sanitizedObject(value, literal: literal, depth: depth + 1)
            case "[":
                let items = elements(in: value)
                guard let head = items.first else { return "[]" }
                if depth >= 3 { return "[…(총 \(items.count)개)]" }
                let sample = sanitizedValue(key: key, raw: head, literal: literal, depth: depth + 1)
                return items.count > 1 ? "[\(sample), …(총 \(items.count)개)]" : "[\(sample)]"
            case "\"", "'":
                return sanitizedString(key: key, raw: value, literal: literal)
            default:
                let lowerKey = key.lowercased()
                if value == "true" || value == "false" || value == "null" { return value }
                if Double(value) != nil {
                    if lowerKey == "id" || lowerKey.hasSuffix("_id") { return "123" }
                    if ["date", "time", "created", "updated"].contains(where: { lowerKey.contains($0) }) { return "0" }
                    return String(value.prefix(12))
                }
                return "<value>"
            }
        }

        func sanitizedObject(_ object: String, literal: String, depth: Int) -> String {
            if depth >= 4 { return "{…}" }
            let all = fields(in: object)
            guard !all.isEmpty else { return "{}" }
            let cap = depth == 0 ? 14 : 10
            var parts: [String] = []
            for field in all.prefix(cap) {
                // Numeric / very long keys are ids, not field names.
                let shownKey = (field.key.allSatisfy(\.isNumber) || field.key.count > 40)
                    ? "<key>" : field.key
                parts.append("\(shownKey):\(sanitizedValue(key: field.key, raw: field.value, literal: literal, depth: depth))")
            }
            if all.count > cap { parts.append("…(필드 \(all.count)개)") }
            return "{" + parts.joined(separator: ", ") + "}"
        }

        /// 2–3 diverse sample objects from one literal, size-capped:
        /// the first, one with nested children, one with a different
        /// field set (e.g. a leaf board next to group entries).
        func sampleLines(name: String, blob: String, budget: Int) -> [String] {
            var samples: [String] = []
            if blob.hasPrefix("[") {
                let objects = splitTopLevelObjects(in: blob)
                guard !objects.isEmpty else { return [] }
                var picked: [Int] = [0]
                if let nested = objects.firstIndex(where: {
                    $0.contains("children") || $0.contains(":[{") || $0.contains(": [{")
                }), !picked.contains(nested) {
                    picked.append(nested)
                }
                let firstKeys = Set(fields(in: objects[0]).map(\.key))
                if let different = objects.firstIndex(where: {
                    Set(fields(in: $0).map(\.key)) != firstKeys
                }), !picked.contains(different) {
                    picked.append(different)
                }
                for i in objects.indices where picked.count < 3 && !picked.contains(i) {
                    picked.append(i)
                }
                samples = picked.prefix(3).map { sanitizedObject(objects[$0], literal: name, depth: 0) }
            } else {
                samples = [sanitizedObject(blob, literal: name, depth: 0)]
            }
            var lines: [String] = []
            var used = 0
            for sample in samples {
                let clipped = sample.count > 700 ? String(sample.prefix(700)) + "…" : sample
                if used + clipped.count > budget, !lines.isEmpty { break }
                used += clipped.count
                lines.append("    샘플: \(clipped)")
            }
            return lines
        }

        var hints: [String] = []
        var maxEmbeddedNames = 0
        var seen = Set<String>()
        var sampleBudget = 2600
        // Named JS/JSON literals whose name suggests menu/board data.
        let markerPattern = "([A-Za-z_$][A-Za-z0-9_$]{1,40})\\s*[:=]\\s*([\\[{])"
        if let regex = try? NSRegularExpression(pattern: markerPattern) {
            for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let nameRange = Range(match.range(at: 1), in: html),
                      let openRange = Range(match.range(at: 2), in: html) else { continue }
                let name = String(html[nameRange])
                let lower = name.lowercased()
                let isPostsData = lower.contains("postsdata")
                guard ["menu", "board", "categor", "postsdata", "initial", "state", "next_data", "nuxt", "forum"]
                    .contains(where: { lower.contains($0) }),
                      !seen.contains(name),
                      let blob = span(from: openRange.lowerBound),
                      blob.count >= (isPostsData ? 20 : 500)
                else { continue }
                seen.insert(name)
                let names = count("\"?(?:name|title)\"?\\s*:", in: blob)
                let urls = count("\"/[A-Za-z0-9_][A-Za-z0-9_/-]*\"", in: blob)
                    + count("\"?(?:url|href|slug|path)\"?\\s*:", in: blob)
                // postsData is sampled whenever present — its shape
                // (id/title/author) is what a v2 posts() needs, even
                // on a board page with only a few rows.
                guard names >= 5 || urls >= 5 || isPostsData else { continue }
                maxEmbeddedNames = max(maxEmbeddedNames, names)
                hints.append("- \(name): 약 \(blob.count / 1024)KB 리터럴, name/title 키 \(names)개, URL/경로 후보 \(urls)개")
                if isPostsData, blob.hasPrefix("{") {
                    // Full field inventory: the sanitized sample is
                    // capped at 14 fields, so a comment-count field
                    // past the cap looked "unconfirmed" and AIs
                    // left comments empty. List every key name
                    // (names only, no values) so presence/absence
                    // of e.g. a comment count is explicit.
                    let top = fields(in: blob)
                    hints.append("    \(name) 최상위 필드: \(top.map(\.key).joined(separator: ", "))")
                    for field in top where field.value.hasPrefix("[") {
                        var keys: [String] = []
                        for object in splitTopLevelObjects(in: field.value).prefix(5) {
                            for key in fields(in: object).map(\.key) where !keys.contains(key) {
                                keys.append(key)
                            }
                        }
                        guard !keys.isEmpty else { continue }
                        let commentKeys = keys.filter {
                            let lower = $0.lowercased()
                            // is_comments_disabled etc. are flags,
                            // not counts.
                            return (lower.contains("comment") || lower.contains("reply"))
                                && !lower.hasPrefix("is_") && !lower.hasPrefix("has_")
                                && !lower.contains("disabled") && !lower.contains("enabled")
                        }
                        hints.append("    \(name).\(field.key)[] 필드 전체: \(keys.joined(separator: ", "))"
                            + (commentKeys.isEmpty
                                ? " (댓글수 필드 없음 — comments는 비워 두세요)"
                                : " (댓글수 후보: \(commentKeys.joined(separator: ", ")))"))
                    }
                    // Distinct slug-like values for board-ish
                    // fields across the whole posts/notices
                    // arrays: on a regular board source_board
                    // is empty in the sample, so its slug
                    // format (needed for aggregate-board post
                    // URLs) never reached the AI. Keep-keys
                    // only; author/token-like keys excluded
                    // by construction.
                    var slugValues: [String: [String: Int]] = [:]
                    for field in top
                    where ["posts", "notices"].contains(field.key.lowercased())
                        && field.value.hasPrefix("[") {
                        for object in splitTopLevelObjects(in: field.value) {
                            for item in fields(in: object) {
                                let lowerKey = item.key.lowercased()
                                guard ["board", "category", "slug",
                                       "type", "kind", "group"]
                                    .contains(where: { lowerKey.contains($0) }),
                                      !["author", "user", "member",
                                        "token", "session", "password",
                                        "secret", "cookie", "email"]
                                        .contains(where: { lowerKey.contains($0) })
                                else { continue }
                                var value = item.value
                                    .trimmingCharacters(in: .whitespaces)
                                guard value.count >= 2,
                                      let first = value.first,
                                      first == "\"" || first == "'"
                                else { continue }
                                value = String(value.dropFirst().dropLast())
                                guard value.range(
                                    of: "^[A-Za-z0-9_-]{1,32}$",
                                    options: .regularExpression) != nil
                                else { continue }
                                slugValues[item.key, default: [:]][value, default: 0] += 1
                            }
                        }
                    }
                    for (key, values) in slugValues.sorted(by: { $0.key < $1.key }).prefix(6) {
                        let shown = values.sorted { $0.value > $1.value }
                            .prefix(8)
                            .map { "\($0.key)×\($0.value)" }
                            .joined(separator: ", ")
                        hints.append("    필드 값 예시 (슬러그형만): \(key) = \(shown)")
                    }
                }
                if sampleBudget > 0 {
                    let samples = sampleLines(name: name, blob: blob, budget: sampleBudget)
                    sampleBudget -= samples.reduce(0) { $0 + $1.count }
                    hints += samples
                }
            }
        }
        // JSON script blocks (Next.js etc.): count them, and sample
        // the first board/post-like one the same sanitized way.
        let jsonBlocks = count("<script[^>]*type=\"application/(?:ld\\+)?json\"", in: html)
        if jsonBlocks > 0 {
            hints.append("- application/json 스크립트 블록 \(jsonBlocks)개")
            if sampleBudget > 0,
               let regex = try? NSRegularExpression(
                   pattern: "<script[^>]*type=\"application/(?:ld\\+)?json\"[^>]*>([\\s\\S]*?)</script>",
                   options: [.caseInsensitive]) {
                for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                    guard let range = Range(match.range(at: 1), in: html) else { continue }
                    let blob = String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard blob.count >= 500,
                          blob.hasPrefix("[") || blob.hasPrefix("{"),
                          count("\"?(?:name|title|url|href)\"?\\s*:", in: blob) >= 5
                    else { continue }
                    let samples = sampleLines(name: "application/json", blob: blob, budget: sampleBudget)
                    sampleBudget -= samples.reduce(0) { $0 + $1.count }
                    hints += samples
                    break
                }
            }
        }
        guard !hints.isEmpty else { return [] }
        var lines = ["임베디드 데이터 힌트 (링크가 아닌 JS/JSON 리터럴; 샘플은 구조만 정제한 예시 — \"<string>\"/123은 실제 값이 아닌 자리표시자):"]
            + Array(hints.prefix(16))
        if maxEmbeddedNames >= 10, maxEmbeddedNames > boardLinkCount {
            lines.append("⚠️ 임베디드 데이터의 게시판/글 후보(\(maxEmbeddedNames)개)가 링크로 보이는 게시판 후보(\(boardLinkCount)개)보다 많습니다. 링크만으로 v1 정규식 설정을 만들면 게시판이 누락될 수 있으니 v2 스크립트 설정을 선호하세요.")
        }
        return lines
    }

    /// Prompt asking an AI for a SiteConfig JSON for this site.
    func siteConfigPrompt(community: Community, summary: String, boardSummary: String?, forChatReply: Bool = false, compact: Bool = false) -> String {
        if compact {
            // On-device Apple Intelligence has a ~4k-token context
            // shared by instructions, the @Generable schema, the
            // prompt, and the reply — the full two-page summary
            // overflowed it on 뽐뿌 ("transcript exceeded the
            // model's context size"). The guided-generation schema
            // already names every field, so a short instruction
            // plus the top link patterns is enough.
            // Apple Intelligence stays v1-only: long script
            // strings are weak on-device (small context, guided
            // generation schema has no script field), so v2 is
            // offered via Muse/subscription/API providers only.
            var prompt = """
            커뮤니티 사이트 "\(community.name)" (\(community.url))의 게시판/글 링크 href 정규식을 만들어 주세요. \
            v1 정규식 설정만 만드세요. script 필드나 version 2 설정은 만들지 마세요. \
            boardLinkPattern은 게시판 링크, postLinkPattern은 글 링크에 매칭되어야 하고, \
            필드 패턴(author/date/views/likes/commentCount)은 캡처 그룹 1이 값입니다. \
            확실하지 않은 필드는 빈 문자열로 두세요.

            [메인 페이지 구조]
            \(String(summary.prefix(1800)))
            """
            if let boardSummary {
                prompt += "\n\n[샘플 게시판 구조]\n\(String(boardSummary.prefix(900)))"
            }
            return prompt
        }
        // Two output modes (stage 5): v1 regex config preferred
        // for static HTML; v2 script config when the summary
        // shows SPA/JSON-API signals regexes cannot express.
        // Script configs must never travel by deep link (the
        // app rejects script in a link payload) — file/paste
        // JSON only, through the same preview gate.
        var prompt = """
        아래는 커뮤니티 사이트 "\(community.name)" (\(community.url))의 HTML 구조 요약입니다.
        이 사이트의 게시판 목록과 글 목록을 추출할 수 있는 설정 JSON을 만들어 주세요.
        전체 계약(개정판 3): https://muse.ai/s/commuse-site-config-contract-xri6xq8xdxv3qxgxl/0TpcGoN7q26i3eypI6zcrvm7BYbzT7y3GJ-XxbpIPh8 — 브라우징 가능하면 이 버전을 따르세요. 앱 지원 상한은 개정판 3입니다. 브라우징이 안 되면 아래 인라인 계약만으로 작성하세요.
        스킬: https://github.com/kewlmuse/commuse-config-skill — 브라우징 가능하면 SKILL.md 워크플로와 검증 스크립트(scripts/validate.mjs)로 자가검증한 뒤 반환하세요.
        먼저 구조 요약을 보고 아래 두 모드 중 하나를 고르세요.
        어느 모드든 generatedBy에는 이 설정을 만든 AI인 당신의 이름과
        모델을 적으세요 (예: "ChatGPT (GPT-5)", "Claude Sonnet",
        "Gemini"). 모델명을 모르면 이름만 적고, 그것도 모르면 null로
        두세요. 다른 AI 이름으로 적지 마세요.

        [모드 A: v1 정규식 설정 — 정적 HTML 사이트의 기본값]
        게시판/글 링크가 정적 HTML 앵커로 충분히 보이면 v1을 만드세요.
        스키마 (이 키만 사용, 정규식은 href/행 HTML에 매칭, 필드 패턴은 캡처 그룹 1이 값):
        {
          "version": 1,
          "name": "사이트 이름",
          "baseURL": "https://example.com/",
          "menuURL": "게시판 메뉴/인덱스 페이지 URL 또는 null",
          "boardLinkPattern": "게시판 링크 href 정규식",
          "groupHeadingPattern": "그룹 제목 정규식(그룹 1=제목) 또는 null",
          "postLinkPattern": "글 링크 href 정규식",
          "authorPattern": "작성자 정규식 또는 null",
          "datePattern": "날짜 정규식 또는 null",
          "viewsPattern": "조회수 정규식 또는 null",
          "likesPattern": "추천수 정규식 또는 null",
          "commentCountPattern": "댓글수 정규식 또는 null",
          "paginationParam": "페이지 쿼리 파라미터 이름 또는 null",
          "readerHideSelectors": ["리더 모드에서 숨길 CSS 셀렉터"],
          "generatedBy": "이 설정을 만든 AI의 이름/모델 (예: ChatGPT (GPT-5), Claude, Gemini) 또는 null"
        }

        [모드 B: v2 스크립트 설정 — SPA/JSON-API 사이트]
        구조 요약에 다음 신호가 보이면 v1 대신 v2를 만드세요: 게시판/글
        앵커가 거의 없음, JS 렌더링(SPA)이라 정적 HTML에 목록이 없음,
        API 형태 URL(/api/... 등), 내장 JSON/JS 리터럴(예: postsData,
        menus:[...])에 게시판/글 데이터가 들어 있음, 그룹이 중첩돼
        v1 그룹 제목 정규식으로 표현 불가, 페이지네이션이 ?page= 쿼리가
        아니라 경로 방식(/board/2)이나 API 페이지 방식임. 구조 요약에
        "⚠️ 임베디드 데이터" 경고가 있으면 v2를 선호하세요.
        {
          "version": 2,
          "name": "사이트 이름",
          "baseURL": "https://example.com/",
          "menuURL": "게시판 메뉴/인덱스 페이지 URL 또는 null",
          "boardLinkPattern": "",
          "postLinkPattern": "",
          "paginationParam": "페이지 쿼리 파라미터 이름 또는 null",
          "readerHideSelectors": ["리더 모드에서 숨길 CSS 셀렉터"],
          "script": "아래 계약을 따르는 JavaScript 문자열",
          "generatedBy": "이 설정을 만든 AI의 이름/모델 (예: ChatGPT (GPT-5), Claude, Gemini) 또는 null"
        }
        스크립트 계약 (앱이 fetch하고, 스크립트는 변환만 합니다):
        - function boards(html, url) -> [{name, url, group?}] 표시 순서대로.
          html은 앱이 fetch한 menuURL 본문(HTML 또는 JSON 텍스트)입니다.
        - function posts(html, url, page, board) -> [{title, url, author?,
          date?, views?, likes?, comments?, notice?}]. page는 1부터,
          board는 {name, url} 또는 null. html은 fetchURL이 고른 URL의
          본문이라 HTML일 수도 JSON 텍스트일 수도 있습니다.
        - function fetchURL(url, page, board) -> 문자열 또는 null (선택).
          게시판 N페이지를 fetch할 URL. null이면 더 없음/해당 없음.
          없으면 앱이 게시판 URL + paginationParam으로 fetch합니다.
          구조 요약의 "페이지네이션 힌트"가 실제 링크에서 관찰한
          패턴(?page={n}, /board/{n} 등)이니, 그 패턴대로 fetchURL을
          구현하세요 — 힌트에 근거한 규칙은 지어내기가 아닙니다.
          힌트가 ?page={n} 형태면 paginationParam도 그 파라미터
          이름으로 맞추세요. 페이지 2 이상에서 무조건 null을 반환하면
          1페이지 전용 설정이 되니, 근거가 있는데도 그렇게 하지
          마세요. "API URL 힌트"에 page 파라미터가 있는 API 형태가
          있고 페이지 링크 패턴이 관찰되지 않았으면, ?page=N 폴백보다
          그 API 형태를 fetchURL의 2페이지 이상 URL로 우선하세요
          (게시판 슬러그는 board.url에서 뽑고, posts()가 JSON 응답
          형태도 처리하게 하세요). 힌트가 전혀 없을 때만 흔한
          ?page=N을 paginationParam으로 두고 fetchURL은 생략하세요.
        - 집계 게시판(새글/모아보기/공감글 등) 주의: 글 id만으로
          "게시판 URL/id"를 만들면 원래 게시판이 아닌 집계 경로로
          가서 404가 될 수 있습니다. 샘플에 글별 URL/게시판 경로
          필드(board, slug, url 등)가 있으면 그걸로 글 URL을 만들고,
          없으면 그 한계를 감수하되 작성자는 비워 두세요. 요약의
          "필드 값 예시 (슬러그형만)"에 source_board 같은 필드의
          값이 게시판 슬러그로 보이면 그 값으로 글 URL을 만들어도
          됩니다(글별 URL 필드가 있으면 그쪽을 우선).
        - 변환 전용입니다: fetch/XMLHttpRequest/WebSocket, window/document/
          DOM, localStorage, console, 타이머, 비동기, 호스트 객체를 쓰지
          마세요. 쿠키/세션/인증 헤더는 앱만 다루고 스크립트는 보지 못합니다.
        - 반환값은 평범한 JSON 형태 데이터만. 상대 URL은 앱이 fetch한
          페이지 URL 기준으로 풀어 줍니다.
        - 모르는 필드는 null/생략으로 비워 두세요. 절대 지어내지 마세요.
          집계 게시판(공감글/새글/모아보기 등) 행에 작성자가 없으면
          author를 비워 두고, 옆 행 텍스트로 채우지 마세요. 조회수/추천수/
          댓글수/날짜 같은 메타데이터를 제목으로 쓰지 마세요.
        - 요약에서 확인되지 않은 API 엔드포인트나 필드명을 지어내지 마세요.
          근거가 부족하면 v1이 가능한지 먼저 보고, 스크립트에서는 확인된
          형태만 쓰세요.
        - 구조 요약의 임베디드 데이터 "샘플:" 객체는 실제 리터럴에서
          구조만 정제한 예시입니다. 필드명, 중첩(children 등), 값의
          타입은 이 샘플을 근거로 작성하세요. 예: menus 샘플에
          title/url/children이 있으면 children을 재귀 순회하고,
          postsData 샘플에 id/title/author가 있으면 글 id로 작성자를
          대응시키세요. postsData에는 "필드 전체" 목록이 따로 있으니
          댓글수 등 샘플에서 잘린 필드는 그 목록으로 확인하세요 —
          목록에 댓글수 후보가 있으면 comments에 연결하고, "댓글수
          필드 없음"이라고 적혀 있으면 비워 두세요.
          "<string>", "<string-id>", 123 같은 자리표시자는
          실제 값이 아니니 하드코딩하지 말고, 샘플에 없는 필드는
          있다고 가정하지 마세요. 샘플이 근거를 주면 생성을 멈추지
          말고 그 형태대로 스크립트를 완성하세요.
        - 임베디드 JSON/JS 리터럴은 앱이 제공하는 호스트 헬퍼
          extractLiteral(html, name)을 쓰세요. 괄호 균형을 세어
          리터럴 전체를 추출하고 파싱된 값(배열/객체)을 반환하며,
          없으면 null입니다. 직접 정규식으로 자르지 마세요 — 중첩
          구조를 비탐욕 정규식으로 자르면 첫 닫는 괄호에서 잘려
          게시판 0개가 됩니다. 사용 예:
            var menus = extractLiteral(html, "menus") || [];
            var postsData = extractLiteral(html, "postsData");
          파싱 실패를 catch로 삼켜 빈 배열을 반환하지 마세요.
          확인되지 않은 전역 변수(window.postsData 등)를 지어내지
          말고, 샘플에 있는 이름만 extractLiteral에 넘기세요.
        - 한계: 스크립트 64KB 이하(짧게), 호출당 0.5초 안에 끝나야 함,
          게시판 최대 500개/글 최대 200개/필드 최대 500자로 잘립니다.
          무한 루프와 과도한 정규식 백트래킹을 피하세요.
        형태 예시 (값은 이 사이트의 실제 추출 로직으로 바꾸세요.
        다모앙 패턴: menus 리터럴에서 게시판, postsData에서 작성자,
        JSON API를 fetchURL로 페이지네이션):
          function boards(html, url) {
            var menus = extractLiteral(html, "menus") || [];
            var rows = [];
            (function walk(items, group) {
              (items || []).forEach(function (it) {
                if (!it) return;
                if (it.title && it.url) rows.push({ name: it.title, url: it.url, group: group });
                if (it.children) walk(it.children, it.title || group);
              });
            })(menus, null);
            return rows;
          }
          function posts(html, url, page, board) {
            return [{ title: "글 제목", url: "/free/123", author: null,
                      date: null, views: null, likes: null,
                      comments: null, notice: false }];
          }
          function fetchURL(url, page, board) {
            if (page <= 1) return url;
            return url + (url.indexOf("?") === -1 ? "?" : "&") + "page=" + page;
          }

        확실하지 않은 필드는 null(스크립트 행에서는 null/생략)로 두세요.

        [메인 페이지 구조]
        \(summary)
        """
        if let boardSummary {
            prompt += "\n\n[샘플 게시판 구조]\n\(boardSummary)"
        }
        if forChatReply {
            // Chat providers answer in chat: v1 may come back as
            // a file or a tappable deep link, but a v2 script
            // config is file/paste only — never a deep link.
            prompt += """


            답변 형식:
            - v1 설정이면: 가능하면 위 JSON을 "\(community.name).commuse.json"
              파일 첨부로 제공해 주세요. 사용자가 그 파일을 Commuse 앱으로
              공유/열면 미리보기 후 적용할 수 있습니다. 파일 첨부가 안 되는
              환경이면 JSON을 UTF-8로 인코딩해 base64url(패딩 없음)로 바꾼 뒤,
              commuse://import?config=<base64url> 형태의 링크 하나로 답해
              주세요. 링크는 코드 블록이나 마크다운 링크로 감싸지 말고, 탭할
              수 있게 평문 한 줄로 그대로 적어 주세요. JSON 원문도 함께
              보여 주세요.
            - v2 스크립트 설정이면: 반드시 "\(community.name).commuse.json"
              파일 첨부로만 제공해 주세요. commuse://import 링크로는 절대
              보내지 마세요 — 앱이 링크 안의 스크립트 설정을 거부합니다.
              파일 첨부가 불가능한 환경이면 링크를 만들지 말고, 사용자가
              복사해 붙여넣을 수 있게 JSON 원문만 보여 주세요.
            """
        } else {
            prompt += "\n\n위 규칙대로 고른 모드의 JSON만 출력하세요. 설명이나 코드 펜스는 붙이지 마세요."
        }
        return prompt
    }
}

// MARK: - AI providers for site-config generation

/// Where a SiteConfig can come from. Muse is reached through the
/// share sheet (v1 answers come back as a .commuse.json file
/// attachment or a commuse://import deep link; v2 script configs
/// as a file or pasted JSON only, never a link); Apple
/// Intelligence runs on-device and stays v1-only; Apple
/// Intelligence (클라우드) runs on Private Cloud Compute with a
/// 32K context and generates v1 and v2 alike; Anthropic/OpenAI
/// use the user's own API key, kept in the Keychain — never in
/// code, commits, or chat.
enum SiteConfigAIProvider: String, CaseIterable, Identifiable {
    case Muse = "Muse"
    /// The user's own AI subscription apps (ChatGPT Plus,
    /// Claude Pro, Gemini Advanced, …). Subscriptions grant no
    /// third-party API access, so this goes through the share
    /// sheet / copy-and-open like Muse: a v1 answer comes back
    /// as a file or a commuse://import link the user taps (or
    /// copies); a v2 script config as a file to share/open into
    /// Commuse (or pasted JSON), never a link.
    case subscriptionApps = "구독 앱 (ChatGPT/Claude/Gemini)"
    /// Prototype: ChatGPT web in an embedded WKWebView.
    /// Composer is filled for the user (never auto-sent);
    /// the reply DOM is watched for a config JSON.
    case chatGPTWeb = "ChatGPT (웹)"
    /// Gemini web in an embedded WKWebView, same pattern:
    /// composer filled (never auto-sent), reply DOM watched
    /// for a config JSON or .commuse.json file link.
    case geminiWeb = "Gemini (웹)"
    case appleIntelligence = "Apple Intelligence"
    /// Private Cloud Compute server model (FoundationModels,
    /// iOS/macOS 27+). Needs the managed
    /// com.apple.developer.private-cloud-compute entitlement;
    /// see privateCloudComputeStatus() for the guard.
    case appleIntelligenceCloud = "Apple Intelligence (클라우드)"
    case anthropic = "Anthropic (Claude API)"
    case openAI = "OpenAI"
    var id: String { rawValue }
    var needsAPIKey: Bool { self == .anthropic || self == .openAI }
    /// Answered in a chat app, not generated in-process.
    var isShareBased: Bool {
        self == .Muse || self == .subscriptionApps || self == .chatGPTWeb || self == .geminiWeb
    }
    var defaultModel: String {
        switch self {
        case .anthropic: return "claude-sonnet-4-5"
        case .openAI: return "gpt-5-mini"
        default: return ""
        }
    }
}

/// Private Cloud Compute readiness for the analysis sheet.
/// `message` is the reason when not ready, or a warning (quota
/// approaching) when ready; nil when ready with nothing to say.
/// In-process generation progress for the analysis sheet:
/// a phase label plus an optional detail (characters received
/// while streaming, fields filled for guided generation).
/// Share-based providers never report progress.
struct SiteConfigGenerationProgress: Sendable {
    var phase: String
    var detail: String? = nil
}

struct PrivateCloudComputeStatus {
    var isReady: Bool
    var message: String?
    /// Raw availability reasons + device/OS/locale, shown in
    /// small type when not ready so a screenshot identifies the
    /// exact cause (PCC folds device, region, and language
    /// eligibility into .deviceNotEligible; the on-device
    /// model's reason separates them).
    var diagnostic: String? = nil
}

/// Keychain storage for the user's own AI API keys.
enum AIKeychain {
    private static func query(_ provider: SiteConfigAIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.kewlbear.Commuse.ai",
         kSecAttrAccount as String: provider.rawValue]
    }
    static func key(for provider: SiteConfigAIProvider) -> String? {
        var q = query(provider)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func setKey(_ key: String, for provider: SiteConfigAIProvider) {
        SecItemDelete(query(provider) as CFDictionary)
        guard !key.isEmpty else { return }
        var q = query(provider)
        q[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
}

extension ForumService {
    /// Generate a SiteConfig with an external AI API (user's key).
    func generateSiteConfig(provider: SiteConfigAIProvider, apiKey: String,
                            model: String, prompt: String,
                            onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)? = nil)
        async throws -> SiteConfig {
        onProgress?(SiteConfigGenerationProgress(phase: String(localized: "요청 전송 중…")))
        let text: String
        switch provider {
        case .anthropic:
            text = try await anthropicCompletion(apiKey: apiKey, model: model, prompt: prompt,
                                                 onProgress: onProgress)
        case .openAI:
            text = try await openAICompletion(apiKey: apiKey, model: model, prompt: prompt,
                                              onProgress: onProgress)
        case .appleIntelligence:
            text = try await appleIntelligenceCompletion(prompt: prompt, onProgress: onProgress)
        case .appleIntelligenceCloud:
            text = try await privateCloudComputeCompletion(prompt: prompt, onProgress: onProgress)
        case .Muse, .subscriptionApps, .chatGPTWeb, .geminiWeb:
            throw NSError(domain: "SiteConfigAI", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "공유 시트로 요청하세요")])
        }
        onProgress?(SiteConfigGenerationProgress(phase: String(localized: "응답 파싱 중…")))
        var config = try SiteConfig.fromJSON(text)
        // Stamp the generating AI when the reply omitted
        // generatedBy (in-app providers are known exactly;
        // share-sheet AIs self-report via the prompt).
        if (config.generatedBy ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty {
            config.generatedBy = provider.needsAPIKey && !model.isEmpty
                ? "\(provider.rawValue) (\(model))"
                : provider.rawValue
        }
        return config
    }


    /// Generate a theme (v6) with an in-process AI provider,
    /// mirroring generateSiteConfig: same providers, same
    /// Keychain keys, reply parsed + validated by the app,
    /// previewed before anything is saved.
    func generateTheme(provider: SiteConfigAIProvider,
                       apiKey: String, model: String,
                       prompt: String,
                       onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)? = nil)
        async throws -> AppTheme {
        onProgress?(SiteConfigGenerationProgress(
            phase: String(localized: "요청 전송 중…")))
        let text: String
        switch provider {
        case .anthropic:
            text = try await anthropicCompletion(
                apiKey: apiKey, model: model, prompt: prompt,
                onProgress: onProgress)
        case .openAI:
            text = try await openAICompletion(
                apiKey: apiKey, model: model, prompt: prompt,
                onProgress: onProgress)
        case .appleIntelligence:
            text = try await appleIntelligenceCompletion(
                prompt: prompt, onProgress: onProgress)
        case .appleIntelligenceCloud:
            text = try await privateCloudComputeCompletion(
                prompt: prompt, onProgress: onProgress)
        case .Muse, .subscriptionApps, .chatGPTWeb, .geminiWeb:
            throw NSError(domain: "ThemeAI", code: 2,
                userInfo: [NSLocalizedDescriptionKey:
                    String(localized: "공유 시트로 요청하세요")])
        }
        onProgress?(SiteConfigGenerationProgress(
            phase: String(localized: "응답 파싱 중…")))
        let problems = ThemeAI.validationProblems(forJSON: text)
        guard let parsedTheme = ThemeAI.parseReply(text) else {
            throw NSError(domain: "ThemeAI", code: 3,
                userInfo: [NSLocalizedDescriptionKey:
                    problems.isEmpty
                        ? String(localized: "테마 JSON을 찾지 못했습니다")
                        : problems.joined(separator: "\n")])
        }
        var theme = parsedTheme
        if (theme.generatedBy ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty {
            theme.generatedBy = provider.needsAPIKey
                && !model.isEmpty
                ? "\(provider.rawValue) (\(model))"
                : provider.rawValue
        }
        return theme
    }

    private func postJSON(url: String, headers: [String: String],
                          body: [String: Any]) async throws -> [String: Any] {
        guard let endpoint = URL(string: url) else { throw URLError(.badURL) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 120
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SiteConfigAI", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "AI API 오류 \(http.statusCode): \(detail.prefix(300))")])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        return json
    }

    private func anthropicCompletion(apiKey: String, model: String, prompt: String,
                                     onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)?) async throws -> String {
        onProgress?(SiteConfigGenerationProgress(phase: String(localized: "생성 중…"), detail: String(localized: "Anthropic 응답 대기")))
        let json = try await postJSON(
            url: "https://api.anthropic.com/v1/messages",
            headers: ["x-api-key": apiKey, "anthropic-version": "2023-06-01"],
            body: ["model": model, "max_tokens": 8192,
                   "messages": [["role": "user", "content": prompt]]])
        guard let content = json["content"] as? [[String: Any]],
              let text = content.first(where: { $0["type"] as? String == "text" })?["text"] as? String
        else { throw URLError(.cannotParseResponse) }
        return text
    }

    private func openAICompletion(apiKey: String, model: String, prompt: String,
                                  onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)?) async throws -> String {
        onProgress?(SiteConfigGenerationProgress(phase: String(localized: "생성 중…"), detail: String(localized: "OpenAI 응답 대기")))
        let json = try await postJSON(
            url: "https://api.openai.com/v1/chat/completions",
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: ["model": model,
                   "messages": [["role": "user", "content": prompt]]])
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String
        else { throw URLError(.cannotParseResponse) }
        return text
    }

    /// On-device Apple Intelligence (FoundationModels, iOS/macOS
    /// 26+). Availability is checked at runtime; older systems and
    /// unsupported devices get a clear error, not a crash.
    func appleIntelligenceAvailable() -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    private func appleIntelligenceCompletion(
        prompt: String,
        onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)?) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard SystemLanguageModel.default.availability == .available else {
                throw NSError(domain: "SiteConfigAI", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "이 기기에서 Apple Intelligence를 사용할 수 없습니다")])
            }
            let session = LanguageModelSession(
                instructions: "You generate site extraction config JSON. Output JSON only.")
            // Streamed so the sheet can show fields filling in
            // instead of a silent spinner; the last snapshot is
            // the complete generated config.
            var generated: GeneratedSiteConfig? = nil
            for try await snapshot in session.streamResponse(
                to: prompt, generating: GeneratedSiteConfig.self) {
                let partial = snapshot.content
                let filled = [partial.name, partial.baseURL, partial.menuURL,
                              partial.boardLinkPattern, partial.groupHeadingPattern,
                              partial.postLinkPattern, partial.authorPattern,
                              partial.datePattern, partial.viewsPattern,
                              partial.likesPattern, partial.commentCountPattern,
                              partial.paginationParam]
                    .filter { $0 != nil }.count
                    + (partial.readerHideSelectors == nil ? 0 : 1)
                onProgress?(SiteConfigGenerationProgress(
                    phase: String(localized: "생성 중…"), detail: String(localized: "필드 \(filled)/13")))
                generated = GeneratedSiteConfig(
                    name: partial.name ?? "", baseURL: partial.baseURL ?? "",
                    menuURL: partial.menuURL ?? "",
                    boardLinkPattern: partial.boardLinkPattern ?? "",
                    groupHeadingPattern: partial.groupHeadingPattern ?? "",
                    postLinkPattern: partial.postLinkPattern ?? "",
                    authorPattern: partial.authorPattern ?? "",
                    datePattern: partial.datePattern ?? "",
                    viewsPattern: partial.viewsPattern ?? "",
                    likesPattern: partial.likesPattern ?? "",
                    commentCountPattern: partial.commentCountPattern ?? "",
                    paginationParam: partial.paginationParam ?? "",
                    readerHideSelectors: partial.readerHideSelectors ?? [])
            }
            guard let generated else { throw CancellationError() }
            return generated.jsonString
        }
        #endif
        throw NSError(domain: "SiteConfigAI", code: 3,
                      userInfo: [NSLocalizedDescriptionKey: String(localized: "Apple Intelligence는 iOS/macOS 26 이상이 필요합니다")])
    }

    /// Private Cloud Compute (server Apple Intelligence,
    /// FoundationModels, iOS/macOS 27+).
    ///
    /// Entitlement guard: PCC code compiles only under
    /// PCC_ENTITLEMENT, which project.pbxproj defines in the
    /// same target configurations that set
    /// CODE_SIGN_ENTITLEMENTS to CommunityApp.entitlements
    /// (com.apple.developer.private-cloud-compute). The two
    /// must move together. Without the entitlement the model
    /// still reports .available, and the first prompt crashes
    /// the process with an uncatchable fatalError (reported on
    /// iOS), so a build that cannot sign with the entitlement
    /// must not contain a reachable PCC call at all — removing
    /// CODE_SIGN_ENTITLEMENTS to fix signing also requires
    /// removing PCC_ENTITLEMENT, which turns this provider
    /// into the explanatory message below. compiler(>=6.4)
    /// keeps older Xcodes (no PCC symbols in their SDK)
    /// building the same way.
    /// One-line diagnostic for the analysis sheet: PCC reason,
    /// on-device model reason (separates hardware from
    /// Apple Intelligence being off / model downloading),
    /// hardware identifier, OS, and locale.
    static func pccDiagnostic(pccReason: String) -> String {
        var systemReason = "unknown"
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: systemReason = "available"
            case .unavailable(.deviceNotEligible): systemReason = "deviceNotEligible"
            case .unavailable(.appleIntelligenceNotEnabled): systemReason = "appleIntelligenceNotEnabled"
            case .unavailable(.modelNotReady): systemReason = "modelNotReady"
            case .unavailable(let reason): systemReason = "\(reason)"
            }
        }
        #endif
        var machine = utsname()
        uname(&machine)
        let hardware = withUnsafePointer(to: &machine.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return String(localized: "진단: PCC=\(pccReason), 온디바이스=\(systemReason), 기기=\(hardware), OS=\("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"), 로케일=\(Locale.current.identifier)")
    }

    func privateCloudComputeStatus() -> PrivateCloudComputeStatus {
        #if PCC_ENTITLEMENT && canImport(FoundationModels) && compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) {
            let model = PrivateCloudComputeLanguageModel()
            switch model.availability {
            case .available:
                let quota = model.quotaUsage
                if quota.isLimitReached {
                    let message: String
                    if let resetDate = quota.resetDate {
                        message = String(localized: "Apple Intelligence (클라우드)의 오늘 사용 한도에 도달했습니다. \(resetDate.formatted(date: .abbreviated, time: .shortened)) 이후 다시 시도하거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요.")
                    } else {
                        message = String(localized: "Apple Intelligence (클라우드)의 오늘 사용 한도에 도달했습니다. 한도가 초기화될 때까지 기다리거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요.")
                    }
                    return PrivateCloudComputeStatus(isReady: false, message: message)
                }
                if case .belowLimit(let info) = quota.status, info.isApproachingLimit {
                    return PrivateCloudComputeStatus(
                        isReady: true,
                        message: String(localized: "오늘 사용 한도에 가까워지고 있습니다."))
                }
                return PrivateCloudComputeStatus(isReady: true, message: nil)
            case .unavailable(.deviceNotEligible):
                // PCC reports only deviceNotEligible/systemNotReady;
                // hardware (iPhone 15 Pro / 16 or later), region,
                // and Siri/device language all fold into this case.
                return PrivateCloudComputeStatus(
                    isReady: false,
                    message: String(localized: "이 기기에서는 Apple Intelligence (클라우드)를 사용할 수 없습니다. iPhone 15 Pro·16 이상 등 Apple Intelligence 지원 기기와 지원 언어·지역이 필요합니다. 다른 제공자를 이용해 주세요."),
                    diagnostic: Self.pccDiagnostic(pccReason: "deviceNotEligible"))
            case .unavailable(.systemNotReady):
                return PrivateCloudComputeStatus(
                    isReady: false,
                    message: String(localized: "Apple Intelligence (클라우드)가 아직 준비되지 않았습니다. 설정에서 Apple Intelligence가 켜져 있는지와 네트워크 연결을 확인하거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요."),
                    diagnostic: Self.pccDiagnostic(pccReason: "systemNotReady"))
            case .unavailable(let reason):
                return PrivateCloudComputeStatus(
                    isReady: false,
                    message: String(localized: "지금은 Apple Intelligence (클라우드)를 사용할 수 없습니다. 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요."),
                    diagnostic: Self.pccDiagnostic(pccReason: "\(reason)"))
            }
        }
        return PrivateCloudComputeStatus(
            isReady: false,
            message: String(localized: "Apple Intelligence (클라우드)는 iOS/macOS 27 이상이 필요합니다. 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요."))
        #else
        return PrivateCloudComputeStatus(
            isReady: false,
            message: String(localized: "이 빌드에는 Private Cloud Compute 권한이 포함되지 않아 클라우드 모델을 사용할 수 없습니다. 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요."))
        #endif
    }

    /// Full Mode A/B prompt (no compacting — PCC has a 32K
    /// context), plain-text reply, JSON object extracted for
    /// the shared SiteConfig.fromJSON / preview path. Guided
    /// generation is not used: its schema is v1-only.
    private func privateCloudComputeCompletion(
        prompt: String,
        onProgress: (@Sendable (SiteConfigGenerationProgress) -> Void)?) async throws -> String {
        #if PCC_ENTITLEMENT && canImport(FoundationModels) && compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) {
            let status = privateCloudComputeStatus()
            guard status.isReady else {
                throw NSError(domain: "SiteConfigAI", code: 4,
                              userInfo: [NSLocalizedDescriptionKey: status.message
                                         ?? String(localized: "Apple Intelligence (클라우드)를 사용할 수 없습니다.")])
            }
            let model = PrivateCloudComputeLanguageModel()
            let session = LanguageModelSession(
                model: model,
                instructions: "You generate site extraction config JSON. Output JSON only.")
            do {
                // Streamed: each snapshot is the reply so far, so
                // the sheet shows characters arriving instead of
                // a silent spinner for the whole generation.
                var text = ""
                for try await snapshot in session.streamResponse(to: prompt) {
                    text = snapshot.content
                    onProgress?(SiteConfigGenerationProgress(
                        phase: String(localized: "생성 중…"), detail: String(localized: "\(text.count)자 수신")))
                }
                try Task.checkCancellation()
                return Self.extractJSONObject(from: text) ?? text
            } catch is CancellationError {
                throw CancellationError()
            } catch PrivateCloudComputeLanguageModel.Error.networkFailure(_) {
                throw NSError(domain: "SiteConfigAI", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "네트워크 오류로 Apple Intelligence (클라우드) 요청이 실패했습니다. 연결을 확인하고 다시 시도하거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요.")])
            } catch PrivateCloudComputeLanguageModel.Error.quotaLimitReached(_) {
                throw NSError(domain: "SiteConfigAI", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "Apple Intelligence (클라우드)의 오늘 사용 한도에 도달했습니다. 한도가 초기화될 때까지 기다리거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요.")])
            } catch PrivateCloudComputeLanguageModel.Error.serviceUnavailable(_) {
                throw NSError(domain: "SiteConfigAI", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "Apple Intelligence (클라우드) 서비스를 지금 사용할 수 없습니다. 잠시 후 다시 시도하거나, 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 주세요.")])
            } catch {
                throw NSError(domain: "SiteConfigAI", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "Apple Intelligence (클라우드) 생성 실패: \(error.localizedDescription) 온디바이스 Apple Intelligence(v1)나 다른 제공자를 이용해 보세요.")])
            }
        }
        #endif
        throw NSError(domain: "SiteConfigAI", code: 4,
                      userInfo: [NSLocalizedDescriptionKey: privateCloudComputeStatus().message
                                 ?? String(localized: "Apple Intelligence (클라우드)를 사용할 수 없습니다.")])
    }

    /// First balanced {...} object in a reply that actually
    /// parses as a JSON object, string/escape aware (a v2
    /// script value contains braces inside a JSON string).
    /// Prose before the JSON may contain its own braces
    /// ("{주의}" and the like), so candidates that do not
    /// parse are skipped. Nil when there is no complete
    /// object; the caller then hands the raw reply to
    /// SiteConfig.fromJSON, which reports the parse error.
    static func extractJSONObject(from text: String) -> String? {
        var firstCandidate: String? = nil
        var searchFrom = text.startIndex
        while let start = text[searchFrom...].firstIndex(of: "{") {
            if let candidate = balancedObject(in: text, from: start) {
                if firstCandidate == nil { firstCandidate = candidate }
                if let data = candidate.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: data),
                   object is [String: Any] {
                    return candidate
                }
            }
            searchFrom = text.index(after: start)
        }
        return firstCandidate
    }

    private static func balancedObject(in text: String, from start: String.Index) -> String? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(text[start...index])
                }
            }
            index = text.index(after: index)
        }
        return nil
    }
}

#if canImport(FoundationModels)
import FoundationModels

/// @Generable mirror of SiteConfig for on-device generation.
/// Optional fields are empty strings here ("" = null) because
/// guided generation handles plain strings most reliably.
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GeneratedSiteConfig {
    @Guide(description: "Site display name")
    var name: String
    @Guide(description: "Site root URL, e.g. https://example.com/")
    var baseURL: String
    @Guide(description: "Board menu/index page URL, or empty string")
    var menuURL: String
    @Guide(description: "Regex matching board link hrefs")
    var boardLinkPattern: String
    @Guide(description: "Regex for group headings, capture group 1 is the heading, or empty string")
    var groupHeadingPattern: String
    @Guide(description: "Regex matching post link hrefs")
    var postLinkPattern: String
    @Guide(description: "Regex for author in a post row, capture group 1, or empty string")
    var authorPattern: String
    @Guide(description: "Regex for date in a post row, capture group 1, or empty string")
    var datePattern: String
    @Guide(description: "Regex for view count in a post row, capture group 1, or empty string")
    var viewsPattern: String
    @Guide(description: "Regex for like/recommend count in a post row, capture group 1, or empty string")
    var likesPattern: String
    @Guide(description: "Regex for comment count in a post row, capture group 1, or empty string")
    var commentCountPattern: String
    @Guide(description: "Pagination query parameter name, or empty string")
    var paginationParam: String
    @Guide(description: "CSS selectors to hide in reader mode")
    var readerHideSelectors: [String]

    var jsonString: String {
        func orNil(_ value: String) -> String? { value.isEmpty ? nil : value }
        let config = SiteConfig(
            name: name, baseURL: baseURL, menuURL: orNil(menuURL),
            boardLinkPattern: boardLinkPattern,
            groupHeadingPattern: orNil(groupHeadingPattern),
            postLinkPattern: postLinkPattern,
            authorPattern: orNil(authorPattern),
            datePattern: orNil(datePattern),
            viewsPattern: orNil(viewsPattern),
            likesPattern: orNil(likesPattern),
            commentCountPattern: orNil(commentCountPattern),
            paginationParam: orNil(paginationParam),
            readerHideSelectors: readerHideSelectors)
        return config.jsonString
    }
}
#endif

// MARK: - commuse://import deep link

/// Deep-link import: `commuse://import?config=<base64url JSON>`.
/// An AI (e.g. Muse, answering the shared analysis request)
/// returns this link; tapping it opens Commuse with a preview of
/// what the config extracts, and nothing is applied until the
/// user confirms. Payload is capped so a hostile or garbled link
/// cannot make the app chew on megabytes.
enum SiteConfigDeepLink {
    static let maxPayloadBytes = 32 * 1024

    static func makeURL(for config: SiteConfig) -> URL? {
        // Script configs travel as .commuse.json files (64 KB
        // script cap vs the 32 KB deep-link cap); no link.
        guard !config.hasScript,
              let data = try? JSONEncoder().encode(config),
              data.count <= maxPayloadBytes else { return nil }
        let payload = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "commuse://import?config=\(payload)")
    }

    /// Parse a commuse://import URL, a bare payload, or pasted
    /// text containing either. Throws with a readable message on
    /// malformed/oversized payloads; existing config is untouched.
    static func parse(_ text: String) throws -> SiteConfig {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Plain JSON (pasted or from a file) is accepted as-is.
        if trimmed.hasPrefix("{") {
            return try SiteConfig.fromJSON(trimmed)
        }
        var payload = trimmed
        if let range = trimmed.range(of: "config=") {
            payload = String(trimmed[range.upperBound...])
            if let end = payload.firstIndex(where: { $0 == "&" || $0.isWhitespace }) {
                payload = String(payload[..<end])
            }
        }
        guard !payload.isEmpty, payload.count <= maxPayloadBytes * 2 else {
            throw NSError(domain: "SiteConfigImport", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "가져오기 링크가 비어 있거나 너무 큽니다")])
        }
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64), data.count <= maxPayloadBytes,
              let json = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "SiteConfigImport", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "가져오기 링크를 해독할 수 없습니다")])
        }
        let config = try SiteConfig.fromJSON(json)
        // A deep link must not smuggle executable code past the
        // file channel; script configs import from files (or
        // pasted JSON) through the same preview gate.
        guard !config.hasScript else {
            throw NSError(domain: "SiteConfigImport", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "스크립트 설정은 .commuse.json 파일로 가져와 주세요")])
        }
        return config
    }

    /// Does this text look like an importable config (deep link
    /// or config JSON)? Used for the clipboard suggestion banner.
    static func looksImportable(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A real payload, not the "<base64url>" placeholder in
        // the analysis prompt itself (copied for subscription
        // apps) — that must not trigger the import banner.
        if trimmed.range(of: "commuse://import\\?config=[A-Za-z0-9_-]{20,}",
                         options: .regularExpression) != nil { return true }
        return trimmed.hasPrefix("{") && trimmed.contains("baseURL")
            && ((trimmed.contains("boardLinkPattern") && trimmed.contains("postLinkPattern"))
                || trimmed.contains("\"script\""))
    }
}
