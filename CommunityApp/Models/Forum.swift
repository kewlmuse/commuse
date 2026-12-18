import Foundation

struct Forum: Identifiable, Codable, Equatable {
    var id: String { url }
    let name: String
    let url: String
    let communityName: String
    /// The community's AI site config, carried so the post list
    /// and reader mode can apply its rules. Nil = built-in parsing.
    var siteConfig: SiteConfig? = nil
}

/// One of the site's own forum groups (e.g. Damoang's "커뮤",
/// "소모임", "안내"): the group name is the site's menu heading, and
/// forums are the boards listed under it. The single-group fallback
/// (sites whose menu can't be parsed) is named "게시판".
struct ForumGroup: Identifiable, Codable, Equatable {
    var id: String { name }
    let name: String
    var forums: [Forum]
}

struct Post: Identifiable, Codable, Equatable {
    var id: String { url }
    var title: String
    let url: String
    var commentCount: Int? = nil
    /// Original poster's display name, when the board page shows one.
    var author: String? = nil
    /// Avatar image URL, only when the post row itself carries an
    /// avatar/profile image (Damoang rows have none — the row then shows
    /// an initials circle instead).
    var avatarURL: String? = nil
    /// Date as shown by the site (e.g. "11.02", "15:07", "오늘"), kept as text.
    var dateText: String? = nil
    /// View count as shown by the site (e.g. "501", "1.4k"), kept as text.
    var viewsText: String? = nil
    /// Like (공감) count, when the row shows one.
    var likes: Int? = nil
    /// True for pinned/announcement rows (a "공지" label in the row).
    var isNotice: Bool = false
    /// Damoang member id of the author (from embedded postsData),
    /// used to look up the signed-in user's memo about them.
    var authorID: String? = nil
    /// The signed-in user's memo about this author, when signed in.
    var memo: String? = nil
    var memoColor: String? = nil
}
