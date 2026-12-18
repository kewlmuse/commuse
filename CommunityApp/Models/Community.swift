import Foundation

/// AI-generated (or hand-written / imported) extraction metadata
/// for one community. When present, the generic config-driven
/// parser in ForumService uses these rules; a config is only
/// applied after an in-app preview shows what it extracts, and
/// if it stops matching, extraction falls back to the built-in
/// parsers. All patterns are
/// regular expressions matched against hrefs / row HTML; field
/// patterns must capture the value in group 1. See PARSING.md
/// ("AI site metadata") for the schema and an example.
struct SiteConfig: Codable, Equatable, Identifiable {
    var id: String { baseURL + "|" + boardLinkPattern + "|" + (script.map { String($0.count) } ?? "") }
    /// Script size cap (UTF-8 bytes) in the config JSON. Above
    /// the 32 KB deep-link cap, so script configs travel as
    /// `.commuse.json` files; deep links stay a v1 channel.
    static let maxScriptBytes = 64 * 1024
    var version: Int = 1
    /// Community display name the config was generated for.
    var name: String
    /// Site root, e.g. "https://example.com/".
    var baseURL: String
    /// Page carrying the board menu/index; nil = baseURL.
    var menuURL: String? = nil
    /// Regex an href must match to count as a board link,
    /// e.g. "/board/[^/]+$" or "bo_table=([a-z0-9_]+)".
    var boardLinkPattern: String
    /// Regex for group headings in the menu HTML (group 1 = the
    /// heading text). Nil = h2/h3/h4 headings.
    var groupHeadingPattern: String? = nil
    /// Regex an href must match to count as a post link,
    /// e.g. "/board/[^/]+/\\d+$" or "wr_id=\\d+".
    var postLinkPattern: String
    /// Optional per-field regexes applied to the HTML around a
    /// post link (its row); group 1 is the value. Fields without
    /// a pattern fall back to the generic row classifier, and a
    /// field the page does not show stays blank — never invented.
    var authorPattern: String? = nil
    var datePattern: String? = nil
    var viewsPattern: String? = nil
    var likesPattern: String? = nil
    var commentCountPattern: String? = nil
    /// Query parameter for page N (default "page"; 클리앙 "po").
    var paginationParam: String? = nil
    /// CSS selectors hidden in reader mode on top of the built-in
    /// chrome hiding, e.g. [".site-header", "#sidebar"].
    var readerHideSelectors: [String] = []
    /// V2 script (JavaScript, run sandboxed by SiteScriptEngine):
    /// `boards(html, url)`, `posts(html, url, page, board)`, and
    /// optional `fetchURL(url, page, board)` transform fetched
    /// text into rows for SPA/API sites the regexes cannot
    /// express. Requires `version: 2` so older builds reject the
    /// config instead of silently ignoring the script. Regex
    /// fields may still be present as the fallback rung; with a
    /// script they may also be empty. Extraction only — reader
    /// mode stays hide-selectors, no script hook.
    var script: String? = nil
    /// Which AI generated this config, self-reported in the
    /// JSON (e.g. "ChatGPT (GPT-5)", "Claude", "Apple
    /// Intelligence (클라우드)"). Optional; older configs
    /// without it still decode. Shown in preview/edit and
    /// included in AI feedback text so a fix request goes
    /// back with its author identified.
    var generatedBy: String? = nil

    var hasScript: Bool {
        !(script ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(name: String, baseURL: String, menuURL: String? = nil,
         boardLinkPattern: String, groupHeadingPattern: String? = nil,
         postLinkPattern: String, authorPattern: String? = nil,
         datePattern: String? = nil, viewsPattern: String? = nil,
         likesPattern: String? = nil, commentCountPattern: String? = nil,
         paginationParam: String? = nil, readerHideSelectors: [String] = [],
         script: String? = nil, version: Int = 1,
         generatedBy: String? = nil) {
        self.name = name
        self.baseURL = baseURL
        self.menuURL = menuURL
        self.boardLinkPattern = boardLinkPattern
        self.groupHeadingPattern = groupHeadingPattern
        self.postLinkPattern = postLinkPattern
        self.authorPattern = authorPattern
        self.datePattern = datePattern
        self.viewsPattern = viewsPattern
        self.likesPattern = likesPattern
        self.commentCountPattern = commentCountPattern
        self.paginationParam = paginationParam
        self.readerHideSelectors = readerHideSelectors
        self.script = script
        self.generatedBy = generatedBy
        self.version = (script != nil && version == 1) ? 2 : version
    }

    /// Lenient decoding: AI/imported JSON may omit any field that
    /// has a sensible default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        menuURL = try c.decodeIfPresent(String.self, forKey: .menuURL)
        boardLinkPattern = try c.decodeIfPresent(String.self, forKey: .boardLinkPattern) ?? ""
        groupHeadingPattern = try c.decodeIfPresent(String.self, forKey: .groupHeadingPattern)
        postLinkPattern = try c.decodeIfPresent(String.self, forKey: .postLinkPattern) ?? ""
        authorPattern = try c.decodeIfPresent(String.self, forKey: .authorPattern)
        datePattern = try c.decodeIfPresent(String.self, forKey: .datePattern)
        viewsPattern = try c.decodeIfPresent(String.self, forKey: .viewsPattern)
        likesPattern = try c.decodeIfPresent(String.self, forKey: .likesPattern)
        commentCountPattern = try c.decodeIfPresent(String.self, forKey: .commentCountPattern)
        paginationParam = try c.decodeIfPresent(String.self, forKey: .paginationParam)
        readerHideSelectors = try c.decodeIfPresent([String].self, forKey: .readerHideSelectors) ?? []
        script = try c.decodeIfPresent(String.self, forKey: .script)
        generatedBy = try c.decodeIfPresent(String.self, forKey: .generatedBy)
    }

    /// Human-readable validation problems; empty = usable. Bad
    /// regexes/URLs are reported, never silently applied.
    var validationProblems: [String] {
        var problems: [String] = []
        if version > 2 { problems.append(String(localized: "지원하지 않는 설정 버전입니다 (version \(version))")) }
        if hasScript, version != 2 {
            problems.append(String(localized: "스크립트 설정은 version 2여야 합니다"))
        }
        if let script, script.utf8.count > Self.maxScriptBytes {
            problems.append(String(localized: "스크립트가 너무 큽니다 (최대 64KB)"))
        }
        if let generatedBy, generatedBy.count > 100 {
            problems.append(String(localized: "generatedBy가 너무 깁니다 (최대 100자)"))
        }
        if URL(string: baseURL)?.host == nil { problems.append(String(localized: "baseURL이 올바른 주소가 아닙니다")) }
        if let menuURL, URL(string: menuURL)?.host == nil { problems.append(String(localized: "menuURL이 올바른 주소가 아닙니다")) }
        let patterns: [(String, String?)] = [
            ("boardLinkPattern", boardLinkPattern),
            ("postLinkPattern", postLinkPattern),
            ("groupHeadingPattern", groupHeadingPattern),
            ("authorPattern", authorPattern),
            ("datePattern", datePattern),
            ("viewsPattern", viewsPattern),
            ("likesPattern", likesPattern),
            ("commentCountPattern", commentCountPattern),
        ]
        for (field, pattern) in patterns {
            guard let pattern, !pattern.isEmpty else {
                // With a script, the regex rung is optional.
                if !hasScript, field == "boardLinkPattern" || field == "postLinkPattern" {
                    problems.append(String(localized: "\(field)이 비어 있습니다"))
                }
                continue
            }
            if (try? NSRegularExpression(pattern: pattern)) == nil {
                problems.append(String(localized: "\(field) 정규식이 잘못됐습니다"))
            }
        }
        return problems
    }

    var jsonString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    /// Parse config JSON, tolerating a markdown code fence around
    /// it (what chat AIs usually return).
    static func fromJSON(_ text: String) throws -> SiteConfig {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            cleaned = cleaned
                .replacingOccurrences(of: "^```[a-zA-Z]*\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\s*```\\s*$", with: "", options: .regularExpression)
        }
        guard let data = cleaned.data(using: .utf8) else {
            throw NSError(domain: "SiteConfig", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "JSON을 읽을 수 없습니다")])
        }
        return try JSONDecoder().decode(SiteConfig.self, from: data)
    }
}

struct Community: Identifiable, Codable, Equatable {
    var id: String { url }
    let name: String
    let url: String
    let description: String
    let icon: String
    var isCustom: Bool = false
    var isFavorite: Bool = false
    /// AI-generated extraction metadata, when the user analyzed
    /// this site (or imported a config). Nil for built-in parsing.
    var siteConfig: SiteConfig? = nil

    static let defaults: [Community] = [
        Community(name: "다모앙", url: "https://www.damoang.net/", description: "자유게시판 · 새소식 · 사용기", icon: "person.3.fill"),
        Community(name: "클리앙", url: "https://www.clien.net/", description: "IT · 생활 정보 커뮤니티", icon: "cpu.fill"),
        Community(name: "에펨코리아", url: "https://www.fmkorea.com/", description: "유머 · 축구 · 종합", icon: "sportscourt.fill"),
        Community(name: "루리웹", url: "https://www.ruliweb.com/", description: "게임 · 콘솔 · 서브컬처", icon: "gamecontroller.fill"),
        Community(name: "디시인사이드", url: "https://www.dcinside.com/", description: "갤러리별 초대형 게시판", icon: "photo.on.rectangle.angled"),
        Community(name: "뽐뿌", url: "https://www.ppomppu.co.kr/", description: "핫딜 · 쇼핑 정보", icon: "tag.fill"),
        Community(name: "더쿠", url: "https://theqoo.net/", description: "연예 · 드라마 · 이슈", icon: "star.fill"),
        Community(name: "인벤", url: "https://www.inven.co.kr/", description: "게임 공략 · 뉴스", icon: "newspaper.fill"),
        Community(name: "아카라이브", url: "https://arca.live/", description: "채널 기반 커뮤니티", icon: "bubble.left.and.bubble.right.fill"),
        Community(name: "오늘의유머", url: "https://m.todayhumor.co.kr/", description: "유머 · 종합", icon: "face.smiling.fill"),
    ]
}

@MainActor
final class CommunityStore: ObservableObject {
    @Published var communities: [Community] {
        didSet { save() }
    }
    private let key = "communities.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Community].self, from: data),
           !decoded.isEmpty {
            communities = decoded
        } else {
            communities = Community.defaults
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(communities) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func toggleFavorite(_ community: Community) {
        guard let i = communities.firstIndex(of: community) else { return }
        communities[i].isFavorite.toggle()
    }

    func addCustom(name: String, urlString: String) -> Bool {
        var url = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.lowercased().hasPrefix("http") { url = "https://" + url }
        guard let parsed = URL(string: url), parsed.host != nil else { return false }
        let clean = Community(name: name.trimmingCharacters(in: .whitespacesAndNewlines), url: parsed.absoluteString, description: parsed.host ?? url, icon: "globe", isCustom: true)
        guard !communities.contains(clean) else { return false }
        communities.append(clean)
        return true
    }

    /// Remove any community — defaults and custom ones alike.
    func remove(_ community: Community) {
        communities.removeAll { $0 == community }
    }

    func remove(at offsets: IndexSet) {
        communities.remove(atOffsets: offsets)
    }

    /// Replace the community identified by `old.url` (its id) with `updated`.
    /// Favorite / custom flags are kept from the old entry unless the caller
    /// set them on `updated` — in practice the edit sheet copies them over.
    func updateCommunity(_ old: Community, with updated: Community) {
        guard let i = communities.firstIndex(where: { $0.url == old.url }) else { return }
        var replacement = updated
        replacement.isFavorite = old.isFavorite
        replacement.isCustom = old.isCustom
        // The edit sheet does not carry the AI site config; keep it.
        if replacement.siteConfig == nil { replacement.siteConfig = old.siteConfig }
        communities[i] = replacement
    }

    /// Attach (or clear) AI-generated extraction metadata.
    func setSiteConfig(_ config: SiteConfig?, for community: Community) {
        guard let i = communities.firstIndex(where: { $0.url == community.url }) else { return }
        communities[i].siteConfig = config
    }

    func move(from source: IndexSet, to destination: Int) {
        communities.move(fromOffsets: source, toOffset: destination)
    }

    func reset() { communities = Community.defaults }
}
