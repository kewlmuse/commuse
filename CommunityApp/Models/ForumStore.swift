import Foundation

/// Per-community forum lists, favorites, and per-forum edits, persisted
/// in UserDefaults — mirroring CommunityStore. Forums change rarely, so
/// the extracted list is cached and shown immediately; a background
/// fetch replaces it when it succeeds. Edits are stored separately from
/// the cached extraction and re-applied after every fetch, so a fresh
/// fetch can never resurrect a hidden forum or lose a rename/reorder.
///
/// UserDefaults keys (cache is ".v2" — it now stores groups, not a flat
/// list; the v1 cache never shipped to a tested build, so no migration):
///   forums.cache.v2     — [community URL: CachedForums] (grouped extraction + fetchedAt + usedFallback)
///   forums.hidden.v1    — [forum URL] the user hid (delete)
///   forums.order.v1     — [community URL: [forum URL]] custom display order (flat, across groups)
///   forums.names.v1     — [forum URL: custom name]
///   forums.favorites.v1 — [forum URL] favorite forums
///   forums.icons.v1     — [forum URL: SF Symbol name, or "none"] per-forum icon override
@MainActor
final class ForumStore: ObservableObject {
    private let cacheKey = "forums.cache.v2"
    private let hiddenKey = "forums.hidden.v1"
    private let orderKey = "forums.order.v1"
    private let namesKey = "forums.names.v1"
    private let favoritesKey = "forums.favorites.v1"
    private let iconsKey = "forums.icons.v1"

    struct CachedForums: Codable {
        let groups: [ForumGroup]
        let fetchedAt: Date
        let usedFallback: Bool
    }

    /// Raw extracted groups, keyed by community URL.
    @Published var cache: [String: CachedForums] {
        didSet { generation += 1; save(cache, forKey: cacheKey) }
    }
    /// Forum URLs the user hid. Keyed by forum URL.
    @Published var hidden: Set<String> {
        didSet { generation += 1; save(Array(hidden), forKey: hiddenKey) }
    }
    /// Custom display order, keyed by community URL, as forum URLs.
    @Published var order: [String: [String]] {
        didSet { generation += 1; save(order, forKey: orderKey) }
    }
    /// Custom names, keyed by forum URL.
    @Published var names: [String: String] {
        didSet { generation += 1; save(names, forKey: namesKey) }
    }
    /// Favorite forum URLs.
    @Published var favorites: Set<String> {
        didSet { generation += 1; save(Array(favorites), forKey: favoritesKey) }
    }
    /// Per-forum icon overrides, keyed by forum URL. The value is an
    /// SF Symbol name, or "none" to hide this forum's icon; a forum
    /// with no entry follows the global forum icon style. Like names,
    /// entries are not pruned when a forum disappears from extraction.
    @Published var icons: [String: String] {
        didSet { generation += 1; save(icons, forKey: iconsKey) }
    }

    /// Bumped on every edit/cache change; displayGroups
    /// and hiddenForums are memoized per generation
    /// because list bodies ask for them many times per
    /// render and recomputing over 100+ forums made
    /// opening the forum list feel slow.
    private var generation = 0
    private var displayCache: [String: [ForumGroup]] = [:]
    private var displayCacheGeneration = -1
    private var hiddenCache: [String: [Forum]] = [:]
    private var hiddenCacheGeneration = -1

    init() {
        cache = Self.load([String: CachedForums].self, forKey: cacheKey) ?? [:]
        hidden = Set(Self.load([String].self, forKey: hiddenKey) ?? [])
        order = Self.load([String: [String]].self, forKey: orderKey) ?? [:]
        names = Self.load([String: String].self, forKey: namesKey) ?? [:]
        favorites = Set(Self.load([String].self, forKey: favoritesKey) ?? [])
        icons = Self.load([String: String].self, forKey: iconsKey) ?? [:]
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    // MARK: - Cache

    func cachedEntry(for community: Community) -> CachedForums? {
        cache[community.url]
    }

    /// Replace the cached extraction for a community. The stored order
    /// is pruned to forums that still exist (new forums are appended in
    /// extraction order by displayGroups, never lost); hidden, renamed,
    /// and favorite entries are deliberately NOT pruned, so a forum that
    /// temporarily disappears from extraction keeps its edits if it
    /// comes back.
    func setCache(_ groups: [ForumGroup], usedFallback: Bool, for community: Community) {
        cache[community.url] = CachedForums(groups: groups, fetchedAt: Date(), usedFallback: usedFallback)
        if let orderList = order[community.url] {
            let urls = Set(groups.flatMap { $0.forums }.map { $0.url })
            order[community.url] = orderList.filter { urls.contains($0) }
        }
    }

    // MARK: - Displayed groups (cache + overrides)

    /// The groups ForumListView shows: cached extraction, minus hidden
    /// forums, with custom names applied, in the custom order within
    /// each group (forums not in the stored order keep their extraction
    /// order at the end of their group). A fresh fetch only replaces the
    /// raw extraction — hidden forums stay hidden, renames stay, and
    /// the order stays. Groups are kept even when empty, so a section
    /// never appears/disappears in the same update that changes row
    /// counts (that combination crashed the iOS list).
    func displayGroups(for community: Community) -> [ForumGroup] {
        if displayCacheGeneration != generation {
            displayCache = [:]
            displayCacheGeneration = generation
        }
        if let hit = displayCache[community.url] {
            return hit
        }
        let result = computeDisplayGroups(for: community)
        displayCache[community.url] = result
        return result
    }

    private func computeDisplayGroups(
        for community: Community) -> [ForumGroup] {
        guard let entry = cache[community.url] else { return [] }
        let rank: [String: Int]?
        if let orderList = order[community.url], !orderList.isEmpty {
            rank = Dictionary(uniqueKeysWithValues: orderList.enumerated().map { ($1, $0) })
        } else {
            rank = nil
        }
        return entry.groups.map { group in
            var list = group.forums
                .filter { !hidden.contains($0.url) }
                .map { forum -> Forum in
                    guard let custom = names[forum.url], !custom.isEmpty else { return forum }
                    return Forum(name: custom, url: forum.url, communityName: forum.communityName)
                }
            if let rank {
                list = list.enumerated()
                    .sorted { a, b in
                        let ra = rank[a.element.url] ?? Int.max
                        let rb = rank[b.element.url] ?? Int.max
                        if ra != rb { return ra < rb }
                        return a.offset < b.offset
                    }
                    .map { $0.element }
            }
            return ForumGroup(name: group.name, forums: list)
        }
    }

    /// Favorite forums across all groups, in display order (for the
    /// Favorites section). Hidden forums never appear here, because
    /// displayGroups already filters them.
    func favoriteForums(for community: Community) -> [Forum] {
        displayGroups(for: community).flatMap { $0.forums }.filter { favorites.contains($0.url) }
    }

    /// Forums the user hid in this community, in extraction order
    /// with custom names applied, for the 숨긴 게시판 restore
    /// section. Only forums still present in the cached extraction
    /// can be named; a hidden URL with no cached row stays hidden
    /// (and keeps its edits) until extraction finds it again.
    func hiddenForums(for community: Community) -> [Forum] {
        if hiddenCacheGeneration != generation {
            hiddenCache = [:]
            hiddenCacheGeneration = generation
        }
        if let hit = hiddenCache[community.url] {
            return hit
        }
        let result = computeHiddenForums(for: community)
        hiddenCache[community.url] = result
        return result
    }

    private func computeHiddenForums(
        for community: Community) -> [Forum] {
        guard let entry = cache[community.url] else { return [] }
        var seen: Set<String> = []
        return entry.groups.flatMap { $0.forums }
            .filter { hidden.contains($0.url) && seen.insert($0.url).inserted }
            .map { forum in
                guard let custom = names[forum.url], !custom.isEmpty else { return forum }
                return Forum(name: custom, url: forum.url,
                             communityName: forum.communityName)
            }
    }

    func isHidden(_ forum: Forum) -> Bool {
        hidden.contains(forum.url)
    }

    // MARK: - Favorites

    func isFavorite(_ forum: Forum) -> Bool {
        favorites.contains(forum.url)
    }

    func toggleFavorite(_ forum: Forum) {
        setFavorite(forum, isFavorite: !isFavorite(forum))
    }

    func setFavorite(_ forum: Forum, isFavorite: Bool) {
        if isFavorite {
            favorites.insert(forum.url)
        } else {
            favorites.remove(forum.url)
        }
    }

    // MARK: - Per-forum icons

    /// This forum's icon override: an SF Symbol name, "none" for
    /// hidden, or nil to follow the global forum icon style.
    func iconOverride(for forum: Forum) -> String? {
        icons[forum.url]
    }

    /// Set (symbol name or "none") or clear (nil) a forum's icon.
    func setIcon(_ icon: String?, for forum: Forum) {
        if let icon {
            icons[forum.url] = icon
        } else {
            icons.removeValue(forKey: forum.url)
        }
    }

    // MARK: - Edits

    /// Hide a forum. Hidden forums are filtered out of the
    /// displayed list — including the favorites section — and a fresh
    /// fetch cannot resurrect them. Hiding also removes the favorite.
    /// Reversible from the 숨긴 게시판 section via unhide(_:).
    func hide(_ forum: Forum) {
        hidden.insert(forum.url)
        favorites.remove(forum.url)
    }

    /// Restore a hidden forum to the displayed list. The favorite
    /// removed by hide(_:) is not restored; the user can re-star it.
    func unhide(_ forum: Forum) {
        hidden.remove(forum.url)
    }

    /// Rename a forum. An empty name clears the custom name and restores
    /// the extracted name on the next display.
    func rename(_ forum: Forum, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            names.removeValue(forKey: forum.url)
        } else {
            names[forum.url] = trimmed
        }
    }

    /// Persist a reorder of ONE group's displayed forums (edit mode).
    /// The stored order is one flat URL list per community, so the moved
    /// group is spliced back into the flat display order at the position
    /// its forums occupy — groups stay contiguous in the flat order,
    /// because moves never cross groups. The caller must pass the
    /// group's UNFILTERED displayed forums (edit mode does not search).
    func move(inGroup groupForums: [Forum], from source: IndexSet, to destination: Int, for community: Community) {
        var groupList = groupForums
        groupList.move(fromOffsets: source, toOffset: destination)
        var flat = displayGroups(for: community).flatMap { $0.forums }
        let groupURLs = Set(groupForums.map { $0.url })
        guard let first = flat.firstIndex(where: { groupURLs.contains($0.url) }) else { return }
        flat.removeAll { groupURLs.contains($0.url) }
        flat.insert(contentsOf: groupList, at: min(first, flat.count))
        order[community.url] = flat.map { $0.url }
    }
}
