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
        guard let host = bareHost(community.url) else { return false }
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

    /// Host with a leading "www." stripped, for login-URL lookup and
    /// data-record matching.
    private static func bareHost(_ urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
