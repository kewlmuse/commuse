import Foundation
import WebKit

/// Login page URLs and logout (clear this site's web data) for the
/// communities. The login WebView uses the shared WKWebsiteDataStore
/// (via CommunityWebView), so the login persists for the post and web
/// views, exactly like logging in on the site itself.
enum SiteAuth {
    /// Best-effort login page for a community, by host (leading "www."
    /// stripped). These are the usual login paths for each site — mostly
    /// unverified live, so they are guesses, not confirmed URLs. Unknown
    /// hosts fall back to the community's main page.
    static func loginURL(for community: Community) -> String {
        guard let host = bareHost(community.url) else { return community.url }
        switch host {
        case "damoang.net": return "https://www.damoang.net/login"
        case "clien.net": return "https://www.clien.net/service/login"
        case "fmkorea.com": return "https://www.fmkorea.com/login"
        case "ruliweb.com": return "https://www.ruliweb.com/login"
        case "dcinside.com": return "https://www.dcinside.com/login"
        case "ppomppu.co.kr": return "https://www.ppomppu.co.kr/login"
        case "theqoo.net": return "https://theqoo.net/login"
        case "inven.co.kr": return "https://www.inven.co.kr/member/login"
        case "arca.live": return "https://arca.live/login"
        case "todayhumor.co.kr": return "https://www.todayhumor.co.kr/login"
        default: return community.url
        }
    }

    /// Clear cookies and other website data for this community's host
    /// only — other sites' data is untouched. Best-effort: if no
    /// records match the host, this is a no-op and still succeeds.
    /// WKWebsiteDataStore is MainActor-isolated in Swift 6 mode, so
    /// this runs on the main actor. WebKit has no async variants
    /// here, so the completion-handler APIs are bridged with
    /// continuations. Note the record-based removeData takes only
    /// (ofTypes:for:completionHandler:) — there is no modifiedSince
    /// parameter on that overload.
    @MainActor
    static func logout(community: Community) async {
        guard let host = bareHost(community.url) else { return }
        let types: Set<String> = [
            WKWebsiteDataTypeCookies,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeSessionStorage,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeWebSQLDatabases,
        ]
        let store = WKWebsiteDataStore.default()
        let records: [WKWebsiteDataRecord] = await withCheckedContinuation { continuation in
            store.fetchDataRecords(ofTypes: types, completionHandler: { records in
                continuation.resume(returning: records)
            })
        }
        let matching = records.filter { record in
            let name = record.displayName.lowercased()
            return name.contains(host) || host.contains(name)
        }
        guard !matching.isEmpty else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: types, for: matching, completionHandler: {
                continuation.resume()
            })
        }
    }

    /// Best-effort signed-in check: a session/auth-looking cookie for
    /// this host in the shared data store. Sites name session cookies
    /// differently, so this is a heuristic — analytics/preference
    /// cookies don't count.
    @MainActor
    static func isSignedIn(community: Community) async -> Bool {
        await isSignedIn(urlString: community.url)
    }

    @MainActor
    static func isSignedIn(urlString: String) async -> Bool {
        guard let host = bareHost(urlString) else { return false }
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
        let hints = ["session", "auth", "token", "login", "member", "sid", "user"]
        return cookies.contains { cookie in
            let domain = cookie.domain.lowercased()
            guard domain.contains(host) || host.contains(domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) else { return false }
            let name = cookie.name.lowercased()
            return hints.contains { name.contains($0) }
        }
    }

    /// Best-effort "write a post" page for a board, by host — same
    /// spirit as loginURL: known shapes for the built-in sites,
    /// nil for unknown hosts (the caller then relies on a write
    /// link discovered in the board HTML). Aggregate boards
    /// (공감글/새글/모아보기, 핫게, 베스트) are not writable, so
    /// they return nil even on known hosts.
    static func writeURL(for forum: Forum) -> String? {
        guard let host = bareHost(forum.url),
              var components = URLComponents(string: forum.url)
        else { return nil }
        let path = components.path
        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first })
        func finish(_ path: String, _ items: [URLQueryItem]? = nil) -> String? {
            components.path = path
            components.queryItems = items
            components.fragment = nil
            return components.string
        }
        switch host {
        case "damoang.net", "clien.net", "arca.live":
            // /{board} -> /{board}/write (아카: /b/{channel}/write).
            let slug = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !slug.isEmpty,
                  !["feed", "new", "best", "hot"].contains(slug.split(separator: "/").last.map(String.init) ?? "")
            else { return nil }
            return finish("/\(slug)/write")
        case "theqoo.net", "fmkorea.com":
            // XE boards: /{mid} -> ?mid={mid}&act=dispBoardWrite.
            let mid = query["mid"] ?? path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !mid.isEmpty, !mid.contains("/"),
                  !["hot", "best"].contains(mid) else { return nil }
            return finish("/index.php", [
                URLQueryItem(name: "mid", value: mid),
                URLQueryItem(name: "act", value: "dispBoardWrite"),
            ])
        case "dcinside.com":
            // /board/lists/?id=X -> /board/write/?id=X (mini/mgallery
            // prefixes preserved); 실시간 베스트 (dcbest) is read-only.
            guard let id = query["id"], id != "dcbest",
                  path.contains("/board/lists") else { return nil }
            return finish(path.replacingOccurrences(of: "/board/lists", with: "/board/write"),
                          [URLQueryItem(name: "id", value: id)])
        case "ppomppu.co.kr":
            guard let id = query["id"] else { return nil }
            return finish("/new/bbs_write.php", [URLQueryItem(name: "id", value: id)])
        case "todayhumor.co.kr":
            guard let table = query["table"] else { return nil }
            return finish("/board/write.php", [URLQueryItem(name: "table", value: table)])
        default:
            return nil
        }
    }

    /// Find a write-post link in board HTML: an href whose path or
    /// query says write (dispBoardWrite, bbs_write, /write) or whose
    /// link text is 글쓰기. A signed-in board page usually carries
    /// one, and the site's own link beats the guessed patterns
    /// above. Login/register links never count.
    static func discoveredWriteURL(html: String, boardURL: String) -> String? {
        let pattern = #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return nil }
        let ns = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let href = ns.substring(with: match.range(at: 1))
                .replacingOccurrences(of: "&amp;", with: "&")
            let text = ns.substring(with: match.range(at: 2))
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = href.lowercased()
            guard !lower.contains("login"), !lower.contains("register"),
                  lower.contains("write") || text == "글쓰기"
            else { continue }
            if let resolved = URL(string: href, relativeTo: URL(string: boardURL)) {
                return resolved.absoluteString
            }
        }
        return nil
    }

    /// Host with a leading "www." stripped, for login-URL lookup and
    /// data-record matching.
    private static func bareHost(_ urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
