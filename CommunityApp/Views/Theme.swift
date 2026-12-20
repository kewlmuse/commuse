import SwiftUI
import Compression
import CoreTransferable
import UniformTypeIdentifiers

/// Per-element text customization for one row text widget
/// (title, meta, author, date, counts, community/forum name,
/// section header, ...). Every field is optional: nil follows
/// the theme's global font design / size style / weight /
/// color, so an empty style changes nothing.
struct ThemeTextStyle: Codable, Equatable {
    /// default / serif / rounded / monospaced
    var design: String?
    /// Point offset from the element's base text style size.
    var sizeOffset: Double?
    /// light / regular / medium / semibold / bold / heavy
    var weight: String?
    /// text / secondary / tertiary / accent / custom
    var color: String?
    /// Hex used when color == "custom".
    var colorHex: String?
    /// Hide this text widget entirely. Nil = shown.
    var hidden: Bool?

    var isEmpty: Bool {
        design == nil && sizeOffset == nil && weight == nil
            && color == nil && colorHex == nil && hidden == nil
    }
    var hasFont: Bool {
        design != nil || sizeOffset != nil || weight != nil
    }
    /// Field names this style specifies ("design",
    /// "sizeOffset", "weight", "color"; colorHex counts as
    /// color). Used to disable the fields a theme already
    /// specifies in the half-sheet editors.
    var specifiedFields: Set<String> {
        var fields: Set<String> = []
        if design != nil { fields.insert("design") }
        if sizeOffset != nil { fields.insert("sizeOffset") }
        if weight != nil { fields.insert("weight") }
        if color != nil || colorHex != nil {
            fields.insert("color")
        }
        if hidden != nil { fields.insert("hidden") }
        return fields
    }
    /// This style merged field by field over a lower layer:
    /// specified fields win, the rest fall through.
    func merging(over base: ThemeTextStyle) -> ThemeTextStyle {
        ThemeTextStyle(
            design: design ?? base.design,
            sizeOffset: sizeOffset ?? base.sizeOffset,
            weight: weight ?? base.weight,
            color: color ?? base.color,
            colorHex: colorHex ?? base.colorHex,
            hidden: hidden ?? base.hidden)
    }
}

/// A user-selectable app theme: colors, font design, and
/// layout density/corner radius. Built-in samples ship with
/// the app; user themes are stored as JSON in UserDefaults.
struct AppTheme: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// Hex colors; empty = system default.
    var accentHex: String = ""
    var backgroundHex: String = ""
    var textHex: String = ""
    /// default / serif / rounded / monospaced
    var fontDesign: String = "default"
    /// compact / regular / roomy
    var density: String = "regular"
    var cornerRadius: Double = 8
    /// system / light / dark
    var colorScheme: String = "system"
    var isBuiltIn: Bool = false
    // List / reader customization. Optional: nil means the
    // theme does not specify it and the global setting applies.
    // Old exported themes (no such keys) decode as nil.
    /// Forum list row icon / favorite star / list chevron.
    var showForumIcon: Bool?
    var showFavoriteStar: Bool?
    var showListChevron: Bool?
    /// Post row avatar and meta items; hideNotices drops
    /// notice rows from the post list.
    var showPostAvatar: Bool?
    var showPostAuthor: Bool?
    var showPostDate: Bool?
    var showPostViews: Bool?
    var showPostLikes: Bool?
    var showPostComments: Bool?
    var hideNotices: Bool?
    /// Reader typography: same raw values as
    /// ReaderFontSettings (font raw, size value incl.
    /// Dynamic Type negatives, line height, custom CSS
    /// appended after the global CSS so it wins).
    var readerFont: String?
    var readerFontSize: Double?
    var readerLineHeight: Double?
    var readerCSS: String?
    // Deep list / row customization. All optional: nil =
    // app default, so older exported themes still import.
    /// automatic / plain / grouped / insetGrouped
    var listStyle: String?
    /// plain / card (rounded row background)
    var rowStyle: String?
    /// automatic / visible / hidden
    var rowSeparator: String?
    var separatorHex: String?
    var rowBackgroundHex: String?
    var rowVerticalPadding: Double?
    var rowHorizontalPadding: Double?
    /// Spacing between widgets inside a row.
    var rowSpacing: Double?
    /// top / center
    var rowAlignment: String?
    /// automatic / accent / uppercase / small
    var sectionHeaderStyle: String?
    /// caption / subheadline / body / headline
    var titleTextStyle: String?
    /// caption2 / caption / footnote / subheadline
    var metaTextStyle: String?
    var titleLineLimit: Int?
    /// standard / oneLine / metaAbove / metaTrailing
    var postLayout: String?
    /// none / dot / bar, between meta widgets
    var metaSeparator: String?
    /// icon / text / none, for count widgets
    var metaIconStyle: String?
    /// Meta widget order: author, memo, date, views,
    /// likes, comments. Missing kinds keep default order.
    var postMetaOrder: [String]?
    /// leading / trailing
    var avatarPosition: String?
    var avatarSize: Double?
    /// circle / rounded / square
    var avatarShape: String?
    /// beforeTitle / afterTitle / trailing / hidden
    var noticeBadgePosition: String?
    /// capsule / rounded / plain
    var badgeStyle: String?
    var badgeHex: String?
    /// leading / trailing
    var forumStarPosition: String?
    var forumIconPosition: String?
    var communityIconPosition: String?
    var communityIconSize: Double?
    /// standard (description below) / oneLine (trailing)
    var communityLayout: String?
    var showCommunityDescription: Bool?
    /// Text widget styles by element key: title, meta,
    /// author, date, count, communityName,
    /// communityDescription, forumName, sectionHeader.
    /// Missing element/field = existing behavior. author,
    /// date and count fall back to meta; communityName and
    /// forumName fall back to title; communityDescription
    /// falls back to meta (their previous shared fonts).
    var textStyles: [String: ThemeTextStyle]?
    /// Text widget order (element keys). Nil = global order
    /// from the half sheets, else the default order.
    var textElementOrder: [String]?
    /// Global text-widget styles from the half sheets,
    /// attached when the theme is resolved for display
    /// (ThemeStore.current / effective). Not part of the
    /// theme itself: excluded from CodingKeys, so exports
    /// and stored themes never carry it. Resolution is
    /// theme > global > app default, field by field.
    var globalTextStyles: [String: ThemeTextStyle]? = nil
    /// Global text widget order attached on resolve, like
    /// globalTextStyles. Not coded.
    var globalTextElementOrder: [String]? = nil
    /// List-style fields the theme itself specifies, recorded
    /// before the global list-style layer fills the rest on
    /// resolve, so half sheets can disable exactly those.
    /// Not coded.
    var themeSpecifiedListStyleFields: Set<String> = []

    enum CodingKeys: String, CodingKey {
        case id, name, accentHex, backgroundHex, textHex
        case fontDesign, density, cornerRadius, colorScheme
        case isBuiltIn, showForumIcon, showFavoriteStar
        case showListChevron, showPostAvatar, showPostAuthor
        case showPostDate, showPostViews, showPostLikes
        case showPostComments, hideNotices, readerFont
        case readerFontSize, readerLineHeight, readerCSS
        case listStyle, rowStyle, rowSeparator, separatorHex
        case rowBackgroundHex, rowVerticalPadding
        case rowHorizontalPadding, rowSpacing, rowAlignment
        case sectionHeaderStyle, titleTextStyle, metaTextStyle
        case titleLineLimit, postLayout, metaSeparator
        case metaIconStyle, postMetaOrder, avatarPosition
        case avatarSize, avatarShape, noticeBadgePosition
        case badgeStyle, badgeHex, forumStarPosition
        case forumIconPosition, communityIconPosition
        case communityIconSize, communityLayout
        case showCommunityDescription, textStyles
        case textElementOrder
    }

    var accent: Color? { Color(hex: accentHex) }
    var background: Color? { Color(hex: backgroundHex) }
    var text: Color? { Color(hex: textHex) }
    var scheme: ColorScheme? {
        switch colorScheme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    var design: Font.Design {
        switch fontDesign {
        case "serif": return .serif
        case "rounded": return .rounded
        case "monospaced": return .monospaced
        default: return .default
        }
    }
    var minRowHeight: CGFloat {
        switch density {
        case "compact": return 36
        case "roomy": return 60
        default: return 48
        }
    }
    var separatorColor: Color? { Color(hex: separatorHex ?? "") }
    var rowBackground: Color? { Color(hex: rowBackgroundHex ?? "") }
    var badgeColor: Color? { Color(hex: badgeHex ?? "") }
    var isCardRow: Bool { rowStyle == "card" }
    var widgetSpacing: CGFloat { CGFloat(rowSpacing ?? 12) }
    var titleFont: Font { .system(titleBaseStyle, design: design) }
    var metaFont: Font { .system(metaBaseStyle, design: design) }
    static let defaultMetaOrder = ["author", "memo", "date",
                                   "views", "likes", "comments"]
    /// Stored order first (known kinds, de-duplicated), then
    /// any kinds it omitted, in default order.
    /// Effective text widget order: theme > global > default,
    /// completed with any omitted elements in default order.
    var textOrder: [String] {
        var order: [String] = []
        for element in textElementOrder
            ?? globalTextElementOrder ?? []
        where Self.textElements.contains(element)
            && !order.contains(element) {
            order.append(element)
        }
        for element in Self.textElements
        where !order.contains(element) {
            order.append(element)
        }
        return order
    }

    /// Meta kinds implied by the text widget order: author
    /// (with memo), date, and count (views/likes/comments)
    /// in the order their text widgets appear.
    var metaOrderFromTextOrder: [String] {
        var kinds: [String] = []
        for element in textOrder {
            switch element {
            case "author": kinds += ["author", "memo"]
            case "date": kinds.append("date")
            case "count": kinds += ["views", "likes", "comments"]
            default: break
            }
        }
        return kinds
    }

    var metaOrder: [String] {
        var order: [String] = []
        for kind in postMetaOrder ?? metaOrderFromTextOrder
        where Self.defaultMetaOrder.contains(kind)
            && !order.contains(kind) {
            order.append(kind)
        }
        for kind in Self.defaultMetaOrder where !order.contains(kind) {
            order.append(kind)
        }
        return order
    }

    /// Text element keys, in editor order.
    static let textElements = ["title", "meta", "author",
        "date", "count", "communityName",
        "communityDescription", "forumName", "sectionHeader"]

    /// Fallback element whose style an element inherits
    /// field by field (author/date/count and the community
    /// description over meta, community and forum names
    /// over title), matching their previous shared fonts.
    static func fallbackElement(for element: String) -> String? {
        switch element {
        case "author", "date", "count", "communityDescription":
            return "meta"
        case "communityName", "forumName":
            return "title"
        default:
            return nil
        }
    }

    /// Fields the theme itself specifies for an element,
    /// including through its fallback element. The half
    /// sheets disable exactly these fields, since the
    /// theme wins over the global layer there.
    func themeSpecifiedFields(for element: String) -> Set<String> {
        var fields = textStyles?[element]?.specifiedFields ?? []
        if let fallback = Self.fallbackElement(for: element) {
            fields.formUnion(
                textStyles?[fallback]?.specifiedFields ?? [])
        }
        return fields
    }

    /// Effective element style, field by field:
    /// theme element > theme fallback > global element >
    /// global fallback > app default (empty).
    func textStyle(for element: String) -> ThemeTextStyle {
        let fallback = Self.fallbackElement(for: element)
        var style = fallback.flatMap { globalTextStyles?[$0] }
            ?? ThemeTextStyle()
        style = (globalTextStyles?[element] ?? ThemeTextStyle())
            .merging(over: style)
        if let fallback {
            style = (textStyles?[fallback] ?? ThemeTextStyle())
                .merging(over: style)
        }
        return (textStyles?[element] ?? ThemeTextStyle())
            .merging(over: style)
    }

    /// Whether a text widget is hidden by the effective
    /// style (theme over global, fallback included).
    func isTextHidden(_ element: String) -> Bool {
        textStyle(for: element).hidden == true
    }

    /// Editor label for a text element key.
    static func textElementLabel(_ element: String) -> String {
        switch element {
        case "title": return "글 제목"
        case "meta": return "메타 (일반)"
        case "author": return "작성자"
        case "date": return "날짜"
        case "count": return "숫자 (조회·공감·댓글)"
        case "communityName": return "커뮤니티 이름"
        case "communityDescription": return "커뮤니티 설명"
        case "forumName": return "게시판 이름"
        default: return "섹션 제목"
        }
    }

    var hasTextStyles: Bool {
        textStyles?.values.contains { !$0.isEmpty } ?? false
    }

    /// Base point size of a text style, for size offsets.
    static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .caption2: return 11
        case .caption: return 12
        case .footnote: return 13
        case .subheadline: return 15
        case .callout: return 16
        case .body, .headline: return 17
        case .title3: return 20
        case .title2: return 22
        case .title: return 28
        case .largeTitle: return 34
        @unknown default: return 17
        }
    }

    static func weightValue(_ raw: String?) -> Font.Weight? {
        switch raw {
        case "light": return .light
        case "regular": return .regular
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        default: return nil
        }
    }

    func designValue(_ raw: String?) -> Font.Design? {
        switch raw {
        case "default": return .default
        case "serif": return .serif
        case "rounded": return .rounded
        case "monospaced": return .monospaced
        default: return nil
        }
    }

    /// Font for an element over its base text style. Nil when
    /// the element specifies no font field, so callers keep
    /// their exact existing font (and Dynamic Type).
    func textFont(for element: String,
                  base: Font.TextStyle,
                  baseWeight: Font.Weight = .regular) -> Font? {
        let style = textStyle(for: element)
        guard style.hasFont else { return nil }
        let design = designValue(style.design) ?? design
        let weight = Self.weightValue(style.weight) ?? baseWeight
        if let offset = style.sizeOffset {
            return .system(size: max(8, Self.baseSize(base)
                                     + CGFloat(offset)),
                           weight: weight, design: design)
        }
        return .system(base, design: design).weight(weight)
    }

    /// Color for an element. Nil when unspecified, so the
    /// caller keeps its existing/inherited color.
    func textColor(for element: String) -> Color? {
        let style = textStyle(for: element)
        switch style.color {
        case "text": return text ?? Color.primary
        case "secondary": return Color.secondary
        case "tertiary":
            #if os(iOS)
            return Color(uiColor: .tertiaryLabel)
            #else
            return Color(nsColor: .tertiaryLabelColor)
            #endif
        case "accent": return accent ?? Color.accentColor
        case "custom": return Color(hex: style.colorHex ?? "")
        default: return nil
        }
    }

    /// Base text style the title/meta size settings resolve
    /// to, for elements that previously used titleFont /
    /// metaFont.
    var titleBaseStyle: Font.TextStyle {
        switch titleTextStyle {
        case "caption": return .caption
        case "body": return .body
        case "headline": return .headline
        default: return .subheadline
        }
    }
    var metaBaseStyle: Font.TextStyle {
        switch metaTextStyle {
        case "caption2": return .caption2
        case "footnote": return .footnote
        case "subheadline": return .subheadline
        default: return .caption
        }
    }
}

extension AppTheme {
/// Lenient decoding: every field falls back to its
/// default when absent, so themes exported by older
/// builds (and hand-written ones) still import.
init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decodeIfPresent(String.self, forKey: .id)
        ?? UUID().uuidString
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? ""
    backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex) ?? ""
    textHex = try c.decodeIfPresent(String.self, forKey: .textHex) ?? ""
    fontDesign = try c.decodeIfPresent(String.self, forKey: .fontDesign) ?? "default"
    density = try c.decodeIfPresent(String.self, forKey: .density) ?? "regular"
    cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 8
    colorScheme = try c.decodeIfPresent(String.self, forKey: .colorScheme) ?? "system"
    isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
    showForumIcon = try c.decodeIfPresent(Bool.self, forKey: .showForumIcon)
    showFavoriteStar = try c.decodeIfPresent(Bool.self, forKey: .showFavoriteStar)
    showListChevron = try c.decodeIfPresent(Bool.self, forKey: .showListChevron)
    showPostAvatar = try c.decodeIfPresent(Bool.self, forKey: .showPostAvatar)
    showPostAuthor = try c.decodeIfPresent(Bool.self, forKey: .showPostAuthor)
    showPostDate = try c.decodeIfPresent(Bool.self, forKey: .showPostDate)
    showPostViews = try c.decodeIfPresent(Bool.self, forKey: .showPostViews)
    showPostLikes = try c.decodeIfPresent(Bool.self, forKey: .showPostLikes)
    showPostComments = try c.decodeIfPresent(Bool.self, forKey: .showPostComments)
    hideNotices = try c.decodeIfPresent(Bool.self, forKey: .hideNotices)
    readerFont = try c.decodeIfPresent(String.self, forKey: .readerFont)
    readerFontSize = try c.decodeIfPresent(Double.self, forKey: .readerFontSize)
    readerLineHeight = try c.decodeIfPresent(Double.self, forKey: .readerLineHeight)
    readerCSS = try c.decodeIfPresent(String.self, forKey: .readerCSS)
    listStyle = try c.decodeIfPresent(String.self, forKey: .listStyle)
    rowStyle = try c.decodeIfPresent(String.self, forKey: .rowStyle)
    rowSeparator = try c.decodeIfPresent(String.self, forKey: .rowSeparator)
    separatorHex = try c.decodeIfPresent(String.self, forKey: .separatorHex)
    rowBackgroundHex = try c.decodeIfPresent(String.self, forKey: .rowBackgroundHex)
    rowVerticalPadding = try c.decodeIfPresent(Double.self, forKey: .rowVerticalPadding)
    rowHorizontalPadding = try c.decodeIfPresent(Double.self, forKey: .rowHorizontalPadding)
    rowSpacing = try c.decodeIfPresent(Double.self, forKey: .rowSpacing)
    rowAlignment = try c.decodeIfPresent(String.self, forKey: .rowAlignment)
    sectionHeaderStyle = try c.decodeIfPresent(String.self, forKey: .sectionHeaderStyle)
    titleTextStyle = try c.decodeIfPresent(String.self, forKey: .titleTextStyle)
    metaTextStyle = try c.decodeIfPresent(String.self, forKey: .metaTextStyle)
    titleLineLimit = try c.decodeIfPresent(Int.self, forKey: .titleLineLimit)
    postLayout = try c.decodeIfPresent(String.self, forKey: .postLayout)
    metaSeparator = try c.decodeIfPresent(String.self, forKey: .metaSeparator)
    metaIconStyle = try c.decodeIfPresent(String.self, forKey: .metaIconStyle)
    postMetaOrder = try c.decodeIfPresent([String].self, forKey: .postMetaOrder)
    avatarPosition = try c.decodeIfPresent(String.self, forKey: .avatarPosition)
    avatarSize = try c.decodeIfPresent(Double.self, forKey: .avatarSize)
    avatarShape = try c.decodeIfPresent(String.self, forKey: .avatarShape)
    noticeBadgePosition = try c.decodeIfPresent(String.self, forKey: .noticeBadgePosition)
    badgeStyle = try c.decodeIfPresent(String.self, forKey: .badgeStyle)
    badgeHex = try c.decodeIfPresent(String.self, forKey: .badgeHex)
    forumStarPosition = try c.decodeIfPresent(String.self, forKey: .forumStarPosition)
    forumIconPosition = try c.decodeIfPresent(String.self, forKey: .forumIconPosition)
    communityIconPosition = try c.decodeIfPresent(String.self, forKey: .communityIconPosition)
    communityIconSize = try c.decodeIfPresent(Double.self, forKey: .communityIconSize)
    communityLayout = try c.decodeIfPresent(String.self, forKey: .communityLayout)
    showCommunityDescription = try c.decodeIfPresent(Bool.self, forKey: .showCommunityDescription)
    textStyles = try c.decodeIfPresent([String: ThemeTextStyle].self, forKey: .textStyles)
    textElementOrder = try c.decodeIfPresent([String].self, forKey: .textElementOrder)
    globalTextStyles = nil
    globalTextElementOrder = nil
    themeSpecifiedListStyleFields = []
}

}

/// Global text-widget styles edited from the screen half
/// sheets, stored as JSON in UserDefaults. This is the
/// layer under the theme: a field the theme specifies
/// (directly or through the element's fallback) wins over
/// the global value, exactly like the display toggles.
enum GlobalTextStyleSettings {
    static let key = "textStyles.globalJSON"

    static func styles(from json: String)
        -> [String: ThemeTextStyle] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(
                [String: ThemeTextStyle].self, from: data)
        else { return [:] }
        var cleaned: [String: ThemeTextStyle] = [:]
        for (element, style) in decoded
        where AppTheme.textElements.contains(element) {
            var style = style
            if let design = style.design,
               !["default", "serif", "rounded", "monospaced"]
                .contains(design) { style.design = nil }
            if let offset = style.sizeOffset {
                style.sizeOffset = min(max(offset, -4), 8)
            }
            if let weight = style.weight,
               AppTheme.weightValue(weight) == nil {
                style.weight = nil
            }
            if let color = style.color,
               !["text", "secondary", "tertiary", "accent",
                 "custom"].contains(color) {
                style.color = nil
            }
            if let hex = style.colorHex, Color(hex: hex) == nil {
                style.colorHex = nil
            }
            if !style.isEmpty { cleaned[element] = style }
        }
        return cleaned
    }

    static func encode(_ styles: [String: ThemeTextStyle])
        -> String {
        let cleaned = styles.filter { !$0.value.isEmpty }
        guard !cleaned.isEmpty,
              let data = try? JSONEncoder().encode(cleaned),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    static func fromDefaults() -> [String: ThemeTextStyle] {
        styles(from: UserDefaults.standard.string(forKey: key)
               ?? "{}")
    }
}

/// Global text widget order edited by dragging / moving rows
/// in the half sheets' text tab. Stored as a JSON array of
/// element keys; the layer under a theme's textElementOrder.
enum GlobalTextOrderSettings {
    static let key = "textStyles.orderJSON"

    static func order(from json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(
                [String].self, from: data)
        else { return [] }
        var order: [String] = []
        for element in decoded
        where AppTheme.textElements.contains(element)
            && !order.contains(element) {
            order.append(element)
        }
        return order
    }

    static func encode(_ order: [String]) -> String {
        let cleaned = order.filter {
            AppTheme.textElements.contains($0)
        }
        guard let data = try? JSONEncoder().encode(cleaned),
              let json = String(data: data, encoding: .utf8)
        else { return "[]" }
        return json
    }

    static func fromDefaults() -> [String] {
        order(from: UserDefaults.standard.string(forKey: key)
              ?? "[]")
    }
}

/// Global list-style settings edited in the half sheets'
/// style tab, stored as JSON in UserDefaults. Same layering
/// as the text widgets: a field the theme specifies wins,
/// the global value fills the rest.
struct GlobalListStyleSettings: Codable, Equatable {
    static let key = "listStyle.globalJSON"
    var listStyle: String?
    var rowStyle: String?
    var rowSeparator: String?
    var separatorHex: String?
    var rowBackgroundHex: String?
    var sectionHeaderStyle: String?
    var rowVerticalPadding: Double?
    var rowHorizontalPadding: Double?
    var rowSpacing: Double?
    var rowAlignment: String?

    var isEmpty: Bool {
        listStyle == nil && rowStyle == nil
            && rowSeparator == nil && separatorHex == nil
            && rowBackgroundHex == nil
            && sectionHeaderStyle == nil
            && rowVerticalPadding == nil
            && rowHorizontalPadding == nil
            && rowSpacing == nil && rowAlignment == nil
    }

    static func settings(from json: String)
        -> GlobalListStyleSettings {
        guard let data = json.data(using: .utf8),
              var decoded = try? JSONDecoder().decode(
                GlobalListStyleSettings.self, from: data)
        else { return GlobalListStyleSettings() }
        func check(_ value: inout String?,
                   _ allowed: [String]) {
            if let v = value, !allowed.contains(v) {
                value = nil
            }
        }
        check(&decoded.listStyle,
              ["automatic", "plain", "grouped", "insetGrouped"])
        check(&decoded.rowStyle, ["plain", "card"])
        check(&decoded.rowSeparator,
              ["automatic", "visible", "hidden"])
        check(&decoded.sectionHeaderStyle,
              ["automatic", "accent", "uppercase", "small"])
        check(&decoded.rowAlignment, ["top", "center"])
        if let hex = decoded.separatorHex,
           Color(hex: hex) == nil { decoded.separatorHex = nil }
        if let hex = decoded.rowBackgroundHex,
           Color(hex: hex) == nil {
            decoded.rowBackgroundHex = nil
        }
        func clamp(_ value: inout Double?,
                   _ range: ClosedRange<Double>) {
            if let v = value {
                value = min(max(v, range.lowerBound),
                            range.upperBound)
            }
        }
        clamp(&decoded.rowVerticalPadding, 0...24)
        clamp(&decoded.rowHorizontalPadding, 0...32)
        clamp(&decoded.rowSpacing, 0...32)
        return decoded
    }

    static func encode(_ settings: GlobalListStyleSettings)
        -> String {
        guard !settings.isEmpty,
              let data = try? JSONEncoder().encode(settings),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    static func fromDefaults() -> GlobalListStyleSettings {
        settings(from: UserDefaults.standard.string(forKey: key)
                 ?? "{}")
    }
}

enum ThemeStore {
    static let selectedKey = "theme.selectedID"
    static let customKey = "theme.customJSON"
    /// Imported theme being previewed before it is saved.
    /// While set, current/effective resolve to it everywhere
    /// (root list, site views, reader, customization sheets),
    /// so the import preview is the real app wearing the
    /// theme. Cleared when the preview ends or the import
    /// sheet dismisses; never persisted. Setting it posts
    /// a notification so the root view re-renders with (or
    /// without) the preview theme — a plain static would
    /// leave the list behind the sheet stale on cancel.
    static var previewOverride: AppTheme? {
        didSet {
            NotificationCenter.default.post(
                name: .themePreviewOverrideChanged, object: nil)
        }
    }
    /// Per-site themes of a bundle being previewed, by
    /// host. While set they win over previewOverride on
    /// their sites, so a bundle preview shows the master
    /// theme globally and each site theme on its site —
    /// exactly as applying the bundle would.
    static var previewSiteThemes: [String: AppTheme] = [:] {
        didSet {
            NotificationCenter.default.post(
                name: .themePreviewOverrideChanged, object: nil)
        }
    }
    /// A preview (theme or bundle) is running. A bundle
    /// with only site themes/configs has no master
    /// override, so this flag — not previewOverride —
    /// drives the floating 미리보기 종료 button and the
    /// edit/add/menu hiding.
    static var previewActive = false {
        didSet {
            NotificationCenter.default.post(
                name: .themePreviewOverrideChanged, object: nil)
        }
    }
    /// Ordered hosts a preset preview filters the
    /// community list to; nil = no filtering.
    static var previewSiteFilter: [String]? {
        didSet {
            NotificationCenter.default.post(
                name: .themePreviewOverrideChanged, object: nil)
        }
    }
    /// Name of what is being previewed (preset / skin),
    /// for the community-list banner.
    static var previewLabel: String?
    static var isPreviewing: Bool {
        previewActive || previewOverride != nil
            || !previewSiteThemes.isEmpty
            || previewSiteFilter != nil
    }

    /// Clear every preview layer (theme or package).
    static func endPreview() {
        previewSiteThemes = [:]
        previewOverride = nil
        previewSiteFilter = nil
        previewLabel = nil
        previewActive = false
    }

    /// Switch the running app into theme preview mode:
    /// the imported theme applies to the existing view
    /// hierarchy (no separate preview hierarchy), and the
    /// app root shows the floating 미리보기 종료 button.
    /// Ending the preview presents the import summary.
    static func beginPreview(_ theme: AppTheme) {
        previewSiteThemes = [:]
        previewSiteFilter = nil
        previewLabel = theme.name
        previewOverride = theme
        previewActive = true
        NotificationCenter.default.post(
            name: .themePreviewBegan, object: theme)
    }

    static let builtIns: [AppTheme] = [
        AppTheme(id: "system", name: "기본", isBuiltIn: true),
        AppTheme(id: "hanji", name: "한지", accentHex: "#B03A2E",
                 backgroundHex: "#F7F0E1", textHex: "#2B2118",
                 fontDesign: "serif", density: "roomy",
                 cornerRadius: 4, colorScheme: "light",
                 isBuiltIn: true, showForumIcon: false,
                 readerFont: "serif", readerFontSize: 18,
                 readerLineHeight: 1.8,
                 listStyle: "grouped", rowStyle: "card",
                 rowSeparator: "hidden",
                 rowBackgroundHex: "#FFF9EC",
                 rowVerticalPadding: 10, rowHorizontalPadding: 16,
                 sectionHeaderStyle: "accent",
                 metaSeparator: "dot", avatarSize: 40,
                 avatarShape: "rounded", badgeStyle: "rounded",
                 badgeHex: "#B03A2E",
                 textStyles: [
                    "title": ThemeTextStyle(sizeOffset: 2,
                                            weight: "bold"),
                    "author": ThemeTextStyle(weight: "semibold",
                                             color: "custom",
                                             colorHex: "#8C4A2F"),
                    "count": ThemeTextStyle(weight: "bold",
                                            color: "accent"),
                    "sectionHeader": ThemeTextStyle(
                        sizeOffset: 1, weight: "bold"),
                 ]),
        AppTheme(id: "ink", name: "다크 잉크", accentHex: "#E0B34C",
                 backgroundHex: "#101014", textHex: "#EDEAE2",
                 fontDesign: "serif", density: "regular",
                 cornerRadius: 10, colorScheme: "dark",
                 isBuiltIn: true, showPostViews: false,
                 readerFont: "serif", readerFontSize: 17,
                 readerLineHeight: 1.7,
                 listStyle: "plain", rowSeparator: "visible",
                 separatorHex: "#33333A",
                 sectionHeaderStyle: "small",
                 postLayout: "metaAbove", metaSeparator: "bar",
                 metaIconStyle: "text",
                 postMetaOrder: ["comments", "likes", "author",
                                 "date", "views", "memo"],
                 textStyles: [
                    "title": ThemeTextStyle(sizeOffset: 1),
                    "author": ThemeTextStyle(weight: "medium",
                                             color: "text"),
                    "date": ThemeTextStyle(design: "monospaced"),
                    "count": ThemeTextStyle(design: "monospaced",
                                            weight: "bold",
                                            color: "accent"),
                 ]),
        AppTheme(id: "pastel", name: "파스텔", accentHex: "#E07AA5",
                 backgroundHex: "#FDF2F7", textHex: "#4A3542",
                 fontDesign: "rounded", density: "roomy",
                 cornerRadius: 16, colorScheme: "light",
                 isBuiltIn: true, showFavoriteStar: false,
                 showListChevron: false, showPostLikes: false,
                 readerFont: "sans", readerLineHeight: 1.6,
                 listStyle: "insetGrouped", rowStyle: "card",
                 rowSeparator: "hidden",
                 rowBackgroundHex: "#FFFFFF",
                 rowVerticalPadding: 10, rowHorizontalPadding: 16,
                 rowSpacing: 14, metaSeparator: "dot",
                 avatarShape: "rounded", badgeHex: "#E07AA5",
                 communityLayout: "oneLine",
                 textStyles: [
                    "title": ThemeTextStyle(sizeOffset: 2,
                                            weight: "bold",
                                            color: "custom",
                                            colorHex: "#8E3A63"),
                    "communityName": ThemeTextStyle(
                        sizeOffset: 2, weight: "bold"),
                    "count": ThemeTextStyle(weight: "bold",
                                            color: "accent"),
                    "sectionHeader": ThemeTextStyle(
                        weight: "bold", color: "accent"),
                 ]),
        AppTheme(id: "contrast", name: "고대비", accentHex: "#0033CC",
                 backgroundHex: "#FFFFFF", textHex: "#000000",
                 fontDesign: "default", density: "compact",
                 cornerRadius: 0, colorScheme: "light",
                 isBuiltIn: true, showPostAvatar: false,
                 showPostLikes: false, hideNotices: true,
                 readerFont: "sans",
                 readerFontSize: ReaderFontSettings.followSystemValue,
                 readerLineHeight: 1.6,
                 listStyle: "plain", rowSeparator: "visible",
                 separatorHex: "#000000",
                 sectionHeaderStyle: "uppercase",
                 titleTextStyle: "headline",
                 metaTextStyle: "footnote", titleLineLimit: 1,
                 postLayout: "oneLine", metaIconStyle: "text",
                 avatarShape: "square", badgeStyle: "plain",
                 badgeHex: "#0033CC",
                 textStyles: [
                    "title": ThemeTextStyle(sizeOffset: 2,
                                            weight: "bold",
                                            color: "text"),
                    "author": ThemeTextStyle(weight: "bold",
                                             color: "text"),
                    "count": ThemeTextStyle(sizeOffset: 1,
                                            weight: "bold",
                                            color: "accent"),
                    "meta": ThemeTextStyle(color: "text"),
                 ]),
        AppTheme(id: "forest", name: "숲", accentHex: "#2E7D4F",
                 backgroundHex: "#EEF5EE", textHex: "#1E3325",
                 fontDesign: "rounded", density: "regular",
                 cornerRadius: 12, colorScheme: "light",
                 isBuiltIn: true, showPostComments: false,
                 readerFont: "sans", readerFontSize: 16,
                 readerLineHeight: 1.6,
                 listStyle: "grouped", rowStyle: "card",
                 rowSeparator: "hidden",
                 rowBackgroundHex: "#F7FBF7",
                 postLayout: "metaTrailing",
                 metaSeparator: "dot", badgeHex: "#2E7D4F",
                 forumStarPosition: "leading",
                 textStyles: [
                    "communityName": ThemeTextStyle(
                        weight: "bold", color: "accent"),
                    "forumName": ThemeTextStyle(weight: "semibold"),
                    "author": ThemeTextStyle(weight: "semibold"),
                 ]),
    ]

    static func customThemes(from json: String) -> [AppTheme] {
        guard let data = json.data(using: .utf8),
              let themes = try? JSONDecoder()
                .decode([AppTheme].self, from: data)
        else { return [] }
        return themes
    }

    static func encode(_ themes: [AppTheme]) -> String {
        guard let data = try? JSONEncoder().encode(themes),
              let json = String(data: data, encoding: .utf8)
        else { return "[]" }
        return json
    }

    static func all(customJSON: String) -> [AppTheme] {
        builtIns + customThemes(from: customJSON)
    }

    /// Selected theme with the global text-widget layer
    /// attached for display. Pass globalJSON from an
    /// @AppStorage observation so half-sheet edits
    /// re-render the screen behind the sheet live; nil
    /// leaves the layer off (theme editing / export).
    /// Attach the global half-sheet layers (text styles,
    /// text order, list style) to a theme for display.
    /// List-style fields the theme leaves unspecified are
    /// filled from the global layer; the theme-specified
    /// field names are recorded first so the style tab can
    /// disable exactly those.
    static func attachingGlobals(
        to theme: AppTheme,
        globalJSON: String? = nil,
        listStyleJSON: String? = nil,
        textOrderJSON: String? = nil) -> AppTheme {
        var theme = theme
        if let globalJSON {
            let global = GlobalTextStyleSettings
                .styles(from: globalJSON)
            theme.globalTextStyles = global.isEmpty ? nil : global
        }
        if let textOrderJSON {
            let order = GlobalTextOrderSettings
                .order(from: textOrderJSON)
            theme.globalTextElementOrder =
                order.isEmpty ? nil : order
        }
        if let listStyleJSON {
            let global = GlobalListStyleSettings
                .settings(from: listStyleJSON)
            var specified: Set<String> = []
            func fill<T>(_ field: String,
                         _ themeValue: inout T?,
                         _ globalValue: T?) {
                if themeValue != nil {
                    specified.insert(field)
                } else {
                    themeValue = globalValue
                }
            }
            fill("listStyle", &theme.listStyle, global.listStyle)
            fill("rowStyle", &theme.rowStyle, global.rowStyle)
            fill("rowSeparator", &theme.rowSeparator,
                 global.rowSeparator)
            fill("separatorHex", &theme.separatorHex,
                 global.separatorHex)
            fill("rowBackgroundHex", &theme.rowBackgroundHex,
                 global.rowBackgroundHex)
            fill("sectionHeaderStyle",
                 &theme.sectionHeaderStyle,
                 global.sectionHeaderStyle)
            fill("rowVerticalPadding",
                 &theme.rowVerticalPadding,
                 global.rowVerticalPadding)
            fill("rowHorizontalPadding",
                 &theme.rowHorizontalPadding,
                 global.rowHorizontalPadding)
            fill("rowSpacing", &theme.rowSpacing,
                 global.rowSpacing)
            fill("rowAlignment", &theme.rowAlignment,
                 global.rowAlignment)
            theme.themeSpecifiedListStyleFields = specified
        }
        return theme
    }

    static func current(selectedID: String,
                        customJSON: String,
                        globalJSON: String? = nil,
                        listStyleJSON: String? = nil,
                        textOrderJSON: String? = nil) -> AppTheme {
        if let previewOverride {
            return attachingGlobals(
                to: previewOverride,
                globalJSON: globalJSON,
                listStyleJSON: listStyleJSON,
                textOrderJSON: textOrderJSON)
        }
        return attachingGlobals(
            to: all(customJSON: customJSON)
                .first { $0.id == selectedID } ?? builtIns[0],
            globalJSON: globalJSON,
            listStyleJSON: listStyleJSON,
            textOrderJSON: textOrderJSON)
    }

    /// Snapshot of the current look as a new theme: the
    /// selected theme plus every global customization value
    /// baked into the axes the theme left unspecified, so
    /// the saved theme reproduces the current forum/post
    /// list, community description, and reader settings
    /// even after the global settings change.
    static func snapshotCurrent(name: String,
                                selectedID: String,
                                customJSON: String) -> AppTheme {
        let defaults = UserDefaults.standard
        func bool(_ key: String, default fallback: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? fallback
        }
        var theme = current(selectedID: selectedID,
                            customJSON: customJSON)
        theme.id = UUID().uuidString
        theme.name = name
        theme.isBuiltIn = false
        if theme.showForumIcon == nil {
            theme.showForumIcon = bool(
                ForumListDisplaySettings.showIconKey, default: true)
        }
        if theme.showFavoriteStar == nil {
            theme.showFavoriteStar = bool(
                ForumListDisplaySettings.showStarKey, default: true)
        }
        if theme.showListChevron == nil {
            theme.showListChevron = bool(
                ListDisplaySettings.showChevronKey, default: true)
        }
        if theme.showPostAvatar == nil {
            theme.showPostAvatar = bool("postList.showAvatar",
                                        default: true)
        }
        if theme.showPostAuthor == nil {
            theme.showPostAuthor = bool("postList.showAuthor",
                                        default: true)
        }
        if theme.showPostDate == nil {
            theme.showPostDate = bool("postList.showDate",
                                      default: true)
        }
        if theme.showPostViews == nil {
            theme.showPostViews = bool("postList.showViews",
                                       default: true)
        }
        if theme.showPostLikes == nil {
            theme.showPostLikes = bool("postList.showLikes",
                                       default: true)
        }
        if theme.showPostComments == nil {
            theme.showPostComments = bool("postList.showComments",
                                          default: true)
        }
        if theme.hideNotices == nil {
            theme.hideNotices = bool("postList.hideNotices",
                                     default: false)
        }
        if theme.showCommunityDescription == nil {
            theme.showCommunityDescription = bool(
                CommunityListSettings.showDescriptionKey,
                default: true)
        }
        if theme.readerFont == nil {
            theme.readerFont = defaults.string(
                forKey: ReaderFontSettings.fontKey) ?? "site"
        }
        if theme.readerFontSize == nil {
            theme.readerFontSize = defaults.object(
                forKey: ReaderFontSettings.sizeKey) as? Double ?? 0
        }
        if theme.readerLineHeight == nil {
            theme.readerLineHeight = defaults.object(
                forKey: ReaderFontSettings.lineHeightKey)
                as? Double ?? 0
        }
        if theme.readerCSS == nil {
            let css = defaults.string(
                forKey: ReaderFontSettings.customCSSKey) ?? ""
            if !css.isEmpty { theme.readerCSS = css }
        }
        // Bake the global text-widget layer into the axes
        // the theme left unspecified, field by field. A
        // global field is skipped when the theme specifies
        // it through the element's fallback, since the
        // theme value already wins there and baking the
        // global one onto the element would flip it.
        let global = GlobalTextStyleSettings.fromDefaults()
        if !global.isEmpty {
            var baked = theme.textStyles ?? [:]
            for element in AppTheme.textElements {
                guard let globalStyle = global[element],
                      !globalStyle.isEmpty else { continue }
                let themeFields = theme
                    .themeSpecifiedFields(for: element)
                var style = baked[element] ?? ThemeTextStyle()
                if !themeFields.contains("design") {
                    style.design = globalStyle.design
                }
                if !themeFields.contains("sizeOffset") {
                    style.sizeOffset = globalStyle.sizeOffset
                }
                if !themeFields.contains("weight") {
                    style.weight = globalStyle.weight
                }
                if !themeFields.contains("color") {
                    style.color = globalStyle.color
                    style.colorHex = globalStyle.colorHex
                }
                if !themeFields.contains("hidden") {
                    style.hidden = globalStyle.hidden
                }
                if style.isEmpty {
                    baked.removeValue(forKey: element)
                } else {
                    baked[element] = style
                }
            }
            theme.textStyles = baked.isEmpty ? nil : baked
        }
        // Bake the global list style into unspecified axes.
        let globalList = GlobalListStyleSettings.fromDefaults()
        if theme.listStyle == nil {
            theme.listStyle = globalList.listStyle
        }
        if theme.rowStyle == nil {
            theme.rowStyle = globalList.rowStyle
        }
        if theme.rowSeparator == nil {
            theme.rowSeparator = globalList.rowSeparator
        }
        if theme.separatorHex == nil {
            theme.separatorHex = globalList.separatorHex
        }
        if theme.rowBackgroundHex == nil {
            theme.rowBackgroundHex = globalList.rowBackgroundHex
        }
        if theme.sectionHeaderStyle == nil {
            theme.sectionHeaderStyle =
                globalList.sectionHeaderStyle
        }
        if theme.rowVerticalPadding == nil {
            theme.rowVerticalPadding =
                globalList.rowVerticalPadding
        }
        if theme.rowHorizontalPadding == nil {
            theme.rowHorizontalPadding =
                globalList.rowHorizontalPadding
        }
        if theme.rowSpacing == nil {
            theme.rowSpacing = globalList.rowSpacing
        }
        if theme.rowAlignment == nil {
            theme.rowAlignment = globalList.rowAlignment
        }
        if theme.textElementOrder == nil {
            let order = GlobalTextOrderSettings.fromDefaults()
            if !order.isEmpty {
                theme.textElementOrder = order
            }
        }
        theme.globalTextStyles = nil
        theme.globalTextElementOrder = nil
        theme.themeSpecifiedListStyleFields = []
        return theme
    }

    /// Effective theme for a URL straight from UserDefaults,
    /// for non-view code (the reader web view model) and
    /// views whose environment theme is the global one.
    static func effectiveFromDefaults(urlString: String) -> AppTheme {
        let defaults = UserDefaults.standard
        return effective(
            selectedID: defaults.string(forKey: selectedKey) ?? "system",
            customJSON: defaults.string(forKey: customKey) ?? "[]",
            overridesJSON: defaults.string(forKey: siteOverridesKey) ?? "{}",
            urlString: urlString,
            globalJSON: defaults.string(
                forKey: GlobalTextStyleSettings.key) ?? "{}",
            listStyleJSON: defaults.string(
                forKey: GlobalListStyleSettings.key) ?? "{}",
            textOrderJSON: defaults.string(
                forKey: GlobalTextOrderSettings.key) ?? "[]")
    }
}

extension Notification.Name {
    static let themePreviewOverrideChanged =
        Notification.Name("theme.previewOverrideChanged")
    static let themePreviewBegan =
        Notification.Name("theme.previewBegan")
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = ThemeStore.builtIns[0]
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

extension Color {
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6,
              let number = UInt64(value, radix: 16)
        else { return nil }
        self.init(red: Double((number >> 16) & 0xFF) / 255,
                  green: Double((number >> 8) & 0xFF) / 255,
                  blue: Double(number & 0xFF) / 255)
    }

    var hexString: String {
        #if os(iOS)
        let color = UIColor(self)
        #else
        let color = NSColor(self)
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if os(iOS)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        #else
        color.usingColorSpace(.sRGB)?
            .getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif
        return String(format: "#%02X%02X%02X",
                      Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

/// Applies the current theme to a list: background, text
/// color, font design, row density, and list style.
struct ThemedListModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    func body(content: Content) -> some View {
        let base = content
            .scrollContentBackground(
                theme.background == nil ? .automatic : .hidden)
            .background(theme.background ?? Color.clear)
            .foregroundStyle(theme.text ?? Color.primary)
            .font(.system(.body, design: theme.design))
            .environment(\.defaultMinListRowHeight,
                         theme.minRowHeight)
        switch theme.listStyle {
        case "plain": return AnyView(base.listStyle(.plain))
        #if os(iOS)
        case "grouped": return AnyView(base.listStyle(.grouped))
        case "insetGrouped":
            return AnyView(base.listStyle(.insetGrouped))
        #else
        // `.grouped` / `.insetGrouped` are iOS-only; on macOS
        // those themes fall back to the plain list style.
        case "grouped", "insetGrouped":
            return AnyView(base.listStyle(.plain))
        #endif
        default: return AnyView(base)
        }
    }
}

/// Per-row theme styling: insets/padding, separator
/// visibility and tint, plain or card row background.
struct ThemedRowModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(
                top: theme.rowVerticalPadding
                    ?? (theme.isCardRow ? 8 : 0),
                leading: theme.rowHorizontalPadding
                    ?? (theme.isCardRow ? 16 : 0),
                bottom: theme.rowVerticalPadding
                    ?? (theme.isCardRow ? 8 : 0),
                trailing: theme.rowHorizontalPadding
                    ?? (theme.isCardRow ? 16 : 0)))
            .listRowSeparator(
                theme.rowSeparator == "hidden" || theme.isCardRow
                    ? .hidden
                    : theme.rowSeparator == "visible"
                        ? .visible : .automatic)
            .listRowSeparatorTint(theme.separatorColor)
            .listRowBackground(rowBackground)
    }

    @ViewBuilder
    private var rowBackground: some View {
        if theme.isCardRow {
            RoundedRectangle(cornerRadius: theme.cornerRadius,
                             style: .continuous)
                .fill(theme.rowBackground ?? theme.background
                      ?? Color.secondary.opacity(0.08))
                .overlay(RoundedRectangle(
                    cornerRadius: theme.cornerRadius,
                    style: .continuous)
                    .strokeBorder(theme.separatorColor
                                  ?? Color.primary.opacity(0.08)))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
        } else if let color = theme.rowBackground {
            color
        } else {
            Color.clear
        }
    }
}

/// Applies one text element's effective style (theme over
/// global, see AppTheme.textStyle) over the element's base
/// text style. The modifier owns the font and color:
/// callers must not set .font/.foregroundStyle on the text
/// itself, since an inner font/color wins over this
/// modifier's and the element style would never show.
/// Unspecified fields keep the base style (theme font
/// design, Dynamic Type) and the caller's base color.
struct ThemedTextModifier: ViewModifier {
    let element: String
    var base: Font.TextStyle
    var baseWeight: Font.Weight = .regular
    var baseColor: Color? = nil
    @Environment(\.appTheme) private var theme
    func body(content: Content) -> some View {
        let font = theme.textFont(for: element, base: base,
                                  baseWeight: baseWeight)
            ?? .system(base, design: theme.design)
                .weight(baseWeight)
        let color = theme.textColor(for: element) ?? baseColor
        return Group {
            if theme.isTextHidden(element) {
                EmptyView()
            } else if let color {
                content.font(font).foregroundStyle(color)
            } else {
                content.font(font)
            }
        }
    }
}

/// Section header text in the theme's header style, with the
/// sectionHeader text element applied on top.
struct ThemedSectionHeader: View {
    let title: String
    @Environment(\.appTheme) private var theme
    var body: some View {
        switch theme.sectionHeaderStyle {
        case "accent":
            Text(LocalizedStringKey(title))
                .themedText("sectionHeader", base: .subheadline,
                            baseWeight: .semibold,
                            baseColor: theme.accent
                                ?? Color.accentColor)
                .textCase(nil)
        case "uppercase":
            Text(verbatim: NSLocalizedString(title, comment: "").uppercased())
                .themedText("sectionHeader", base: .caption,
                            baseWeight: .bold)
                .textCase(nil)
        case "small":
            Text(LocalizedStringKey(title))
                .themedText("sectionHeader", base: .caption2,
                            baseColor: .secondary)
                .textCase(nil)
        default:
            Text(LocalizedStringKey(title))
                .themedText("sectionHeader", base: .footnote,
                            baseWeight: .semibold)
        }
    }
}

extension View {
    func themedList() -> some View {
        modifier(ThemedListModifier())
    }
    func themedListRow() -> some View {
        modifier(ThemedRowModifier())
    }
    /// Effective text style for one row text element over
    /// its base text style (see ThemeTextStyle). Do not set
    /// .font/.foregroundStyle on the same text; pass the
    /// defaults as baseWeight/baseColor instead.
    func themedText(_ element: String, base: Font.TextStyle,
                    baseWeight: Font.Weight = .regular,
                    baseColor: Color? = nil) -> some View {
        modifier(ThemedTextModifier(element: element, base: base,
                                    baseWeight: baseWeight,
                                    baseColor: baseColor))
    }
}


/// Editor for one text element's style, shared by the
/// theme editor (editing the theme's own layer) and the
/// screen half sheets (editing the global layer). Fields
/// in disabledFields are specified by the theme, so the
/// global value would not apply; they show disabled.
struct ThemeTextStyleEditor: View {
    @Binding var style: ThemeTextStyle
    var disabledFields: Set<String> = []

    var body: some View {
        enumPicker("글꼴 디자인", value: $style.design,
                   options: [("default", "기본"), ("serif", "명조"),
                             ("rounded", "둥근 글꼴"),
                             ("monospaced", "고정폭")])
            .disabled(disabledFields.contains("design"))
        Picker("크기 조절", selection: $style.sizeOffset) {
            Text("기본").tag(Double?.none)
            ForEach([-4.0, -3, -2, -1, 0, 1, 2, 3, 4, 6, 8],
                    id: \.self) { offset in
                Text(offset == 0 ? "±0pt"
                     : String(format: "%+gpt", offset))
                    .tag(Double?.some(offset))
            }
        }
        .disabled(disabledFields.contains("sizeOffset"))
        enumPicker("굵기", value: $style.weight,
                   options: [("light", "가늘게"),
                             ("regular", "보통"),
                             ("medium", "중간"),
                             ("semibold", "약간 굵게"),
                             ("bold", "굵게"),
                             ("heavy", "아주 굵게")])
            .disabled(disabledFields.contains("weight"))
        enumPicker("색상", value: $style.color,
                   options: [("text", "테마 텍스트"),
                             ("secondary", "보조"),
                             ("tertiary", "흐리게"),
                             ("accent", "강조 색상"),
                             ("custom", "사용자 지정")])
            .disabled(disabledFields.contains("color"))
        if style.color == "custom" {
            ColorPicker("사용자 지정 색상", selection: Binding(
                get: { Color(hex: style.colorHex ?? "")
                    ?? Color.accentColor },
                set: { style.colorHex = $0.hexString }),
                supportsOpacity: false)
                .disabled(disabledFields.contains("color"))
        }
        Toggle("숨김", isOn: Binding(
            get: { style.hidden == true },
            set: { style.hidden = $0 ? true : nil }))
            .disabled(disabledFields.contains("hidden"))
        if !style.isEmpty {
            Button("이 요소 기본값으로") {
                style = ThemeTextStyle()
            }
        }
    }

    /// Optional enum picker: nil follows the layer below.
    private func enumPicker(_ label: String,
                            value: Binding<String?>,
                            options: [(String, String)])
        -> some View {
        Picker(LocalizedStringKey(label), selection: value) {
            Text("기본").tag(String?.none)
            ForEach(options, id: \.0) { option in
                Text(LocalizedStringKey(option.1))
                    .tag(String?.some(option.0))
            }
        }
    }
}

/// One group of text widgets in a half sheet's text tab
/// (e.g. the post row's title, then its meta widgets).
struct TextWidgetGroup {
    let title: String
    let elements: [String]
}

/// List customization half sheet: the title is a segmented
/// control with eye / style / text icons. Eye lists the
/// screen's display toggles, style edits the global list
/// style, text lists the screen's text widgets grouped —
/// reorderable, hideable, and customizable per widget.
/// All three write the same defaults the screen behind the
/// sheet reads, so the background preview updates live.
struct ListCustomizationSheetScaffold<EyeContent: View>: View {
    let theme: AppTheme
    let groups: [TextWidgetGroup]
    /// Groups whose order the theme already fixes (e.g. a
    /// theme postMetaOrder for the meta group): rows there
    /// cannot be reordered from the sheet.
    var reorderDisabledGroups: Set<String> = []
    @ViewBuilder let eyeContent: () -> EyeContent
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab = .eye

    enum Tab: String, CaseIterable {
        case eye, style, text
    }

    var body: some View {
        NavigationStack {
            List {
                switch tab {
                case .eye:
                    eyeContent()
                case .style:
                    ListStyleCustomizationSection(theme: theme)
                case .text:
                    TextWidgetGroupsSection(
                        groups: groups, theme: theme,
                        reorderDisabledGroups:
                            reorderDisabledGroups)
                }
            }
            .themedList()
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("목록 커스터마이징", selection: $tab) {
                        Image(systemName: "eye")
                            .accessibilityLabel("표시")
                            .tag(Tab.eye)
                        Image(systemName: "paintpalette")
                            .accessibilityLabel("스타일")
                            .tag(Tab.style)
                        Image(systemName: "textformat")
                            .accessibilityLabel("텍스트")
                            .tag(Tab.text)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }
}

/// Style tab: global list-style settings. Fields the
/// effective theme specifies show disabled with a badge;
/// edit those in the theme.
struct ListStyleCustomizationSection: View {
    let theme: AppTheme
    @AppStorage(GlobalListStyleSettings.key)
    private var globalJSON = "{}"

    private var settings: GlobalListStyleSettings {
        GlobalListStyleSettings.settings(from: globalJSON)
    }
    private var specified: Set<String> {
        theme.themeSpecifiedListStyleFields
    }

    var body: some View {
        Section {
            enumPicker("목록 스타일", field: "listStyle",
                       value: binding(\.listStyle),
                       options: [("automatic", "자동"),
                                 ("plain", "일반"),
                                 ("grouped", "그룹"),
                                 ("insetGrouped", "인셋 그룹")])
            enumPicker("행 스타일", field: "rowStyle",
                       value: binding(\.rowStyle),
                       options: [("plain", "일반"),
                                 ("card", "카드")])
            enumPicker("구분선", field: "rowSeparator",
                       value: binding(\.rowSeparator),
                       options: [("automatic", "자동"),
                                 ("visible", "표시"),
                                 ("hidden", "숨김")])
            colorRow("구분선 색상", field: "separatorHex",
                     hex: binding(\.separatorHex))
            colorRow("행 배경 색상", field: "rowBackgroundHex",
                     hex: binding(\.rowBackgroundHex))
            enumPicker("섹션 제목", field: "sectionHeaderStyle",
                       value: binding(\.sectionHeaderStyle),
                       options: [("automatic", "자동"),
                                 ("accent", "강조 색상"),
                                 ("uppercase", "대문자"),
                                 ("small", "작게")])
            doublePicker("행 위아래 여백",
                         field: "rowVerticalPadding",
                         value: binding(\.rowVerticalPadding),
                         options: [0, 4, 8, 12, 16])
            doublePicker("행 좌우 여백",
                         field: "rowHorizontalPadding",
                         value: binding(\.rowHorizontalPadding),
                         options: [0, 8, 16, 20, 24])
            doublePicker("위젯 간격", field: "rowSpacing",
                         value: binding(\.rowSpacing),
                         options: [4, 8, 12, 16, 20])
            enumPicker("행 정렬", field: "rowAlignment",
                       value: binding(\.rowAlignment),
                       options: [("top", "위"),
                                 ("center", "가운데")])
            if !settings.isEmpty {
                Button("목록 스타일 기본값으로") {
                    globalJSON = "{}"
                }
            }
        } header: {
            Text("목록 스타일")
        } footer: {
            Text("여기서 바꾼 값은 모든 목록에 적용됩니다. 테마에서 지정한 항목은 여기서 바꿀 수 없으니 테마 편집에서 조정하세요.")
        }
    }

    private func binding<T>(
        _ keyPath: WritableKeyPath<GlobalListStyleSettings, T?>)
        -> Binding<T?> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { value in
                var updated = settings
                updated[keyPath: keyPath] = value
                globalJSON = GlobalListStyleSettings
                    .encode(updated)
            })
    }

    private func enumPicker(_ label: String, field: String,
                            value: Binding<String?>,
                            options: [(String, String)])
        -> some View {
        HStack {
            Picker(LocalizedStringKey(label), selection: value) {
                Text("기본").tag(String?.none)
                ForEach(options, id: \.0) { option in
                    Text(LocalizedStringKey(option.1))
                        .tag(String?.some(option.0))
                }
            }
            if specified.contains(field) {
                Text("테마 지정")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(specified.contains(field))
    }

    private func doublePicker(_ label: String, field: String,
                              value: Binding<Double?>,
                              options: [Double]) -> some View {
        HStack {
            Picker(LocalizedStringKey(label), selection: value) {
                Text("기본").tag(Double?.none)
                ForEach(options, id: \.self) { option in
                    Text("\(Int(option))")
                        .tag(Double?.some(option))
                }
            }
            if specified.contains(field) {
                Text("테마 지정")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(specified.contains(field))
    }

    @ViewBuilder
    private func colorRow(_ label: String, field: String,
                          hex: Binding<String?>) -> some View {
        HStack {
            ColorPicker(LocalizedStringKey(label),
                        selection: Binding(
                            get: { Color(hex: hex.wrappedValue
                                         ?? "")
                                ?? Color.accentColor },
                            set: { hex.wrappedValue
                                = $0.hexString }),
                        supportsOpacity: false)
            if specified.contains(field) {
                Text("테마 지정")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if hex.wrappedValue != nil {
                Button("기본값") { hex.wrappedValue = nil }
                    .font(.caption)
            }
        }
        .disabled(specified.contains(field))
    }
}

/// Text tab: the screen's text widgets, grouped. Rows can
/// be reordered within their group (drag handle or the
/// up/down buttons), hidden with the eye button, and
/// expanded to customize font/size/weight/color. Edits go
/// to the global layer; fields the theme specifies are
/// disabled.
struct TextWidgetGroupsSection: View {
    let groups: [TextWidgetGroup]
    let theme: AppTheme
    var reorderDisabledGroups: Set<String> = []
    @AppStorage(GlobalTextStyleSettings.key)
    private var globalJSON = "{}"
    @AppStorage(GlobalTextOrderSettings.key)
    private var orderJSON = "[]"

    /// Effective widget order (theme > global > default).
    private var effectiveOrder: [String] { theme.textOrder }
    private var reorderDisabled: Bool {
        theme.textElementOrder != nil
    }

    var body: some View {
        ForEach(groups, id: \.title) { group in
            Section {
                ForEach(ordered(group), id: \.self) { element in
                    widgetRow(element, group: group)
                }
                .onMove { offsets, destination in
                    move(group, from: offsets, to: destination)
                }
            } header: {
                Text(LocalizedStringKey(group.title))
            } footer: {
                if group.title == groups.last?.title {
                    Text("순서를 바꾸면 행 안 위젯 순서에 반영됩니다. 여기서 바꾼 값은 모든 화면에 적용되고, 테마에서 지정한 항목은 테마 편집에서 조정하세요.")
                }
            }
        }
    }

    private func ordered(_ group: TextWidgetGroup) -> [String] {
        effectiveOrder.filter { group.elements.contains($0) }
    }

    @ViewBuilder
    private func widgetRow(_ element: String,
                           group: TextWidgetGroup) -> some View {
        let disabled = theme.themeSpecifiedFields(for: element)
        let hidden = theme.isTextHidden(element)
        let elements = ordered(group)
        let index = elements.firstIndex(of: element) ?? 0
        let canReorder = !reorderDisabled
            && !reorderDisabledGroups.contains(group.title)
        DisclosureGroup {
            ThemeTextStyleEditor(
                style: styleBinding(element),
                disabledFields: disabled)
        } label: {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(
                    AppTheme.textElementLabel(element)))
                    .foregroundStyle(hidden
                                     ? Color.secondary
                                     : Color.primary)
                if !disabled.isEmpty {
                    Text("테마 지정")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if GlobalTextStyleSettings
                    .styles(from: globalJSON)[element]?
                    .isEmpty == false {
                    Text("사용자 지정")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    move(element, in: group, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(!canReorder || index == 0)
                .accessibilityLabel("위로 이동")
                Button {
                    move(element, in: group, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(!canReorder
                          || index == elements.count - 1)
                .accessibilityLabel("아래로 이동")
                Button {
                    setHidden(element, !hidden)
                } label: {
                    Image(systemName: hidden
                          ? "eye.slash" : "eye")
                }
                .disabled(disabled.contains("hidden"))
                .accessibilityLabel(hidden
                                    ? "표시하기" : "숨기기")
            }
            .buttonStyle(.borderless)
        }
    }

    /// Swap a widget with its group neighbour in the global
    /// order, seeding the stored order from the effective
    /// one so untouched widgets keep their places.
    private func move(_ element: String,
                      in group: TextWidgetGroup, by offset: Int) {
        let elements = ordered(group)
        guard let index = elements.firstIndex(of: element),
              elements.indices.contains(index + offset)
        else { return }
        var order = effectiveOrder
        guard let a = order.firstIndex(of: element),
              let b = order.firstIndex(
                of: elements[index + offset])
        else { return }
        order.swapAt(a, b)
        orderJSON = GlobalTextOrderSettings.encode(order)
    }

    private func move(_ group: TextWidgetGroup,
                      from offsets: IndexSet, to destination: Int) {
        var elements = ordered(group)
        elements.move(fromOffsets: offsets,
                      toOffset: destination)
        var order = effectiveOrder
        // Rewrite the group's slots in the full order with
        // the group's new sequence.
        var iterator = elements.makeIterator()
        order = order.map { element in
            group.elements.contains(element)
                ? iterator.next() ?? element
                : element
        }
        orderJSON = GlobalTextOrderSettings.encode(order)
    }

    private func setHidden(_ element: String, _ hidden: Bool) {
        var styles = GlobalTextStyleSettings
            .styles(from: globalJSON)
        var style = styles[element] ?? ThemeTextStyle()
        // Explicit false so unhiding wins over a hidden
        // fallback element (e.g. meta) in the global layer.
        style.hidden = hidden ? true : false
        styles[element] = style
        globalJSON = GlobalTextStyleSettings.encode(styles)
    }

    /// Binding to one element's global style; writing an
    /// empty style removes it, so unspecified stays
    /// unspecified.
    private func styleBinding(
        _ element: String) -> Binding<ThemeTextStyle> {
        Binding(
            get: {
                GlobalTextStyleSettings.styles(from: globalJSON)[element]
                    ?? ThemeTextStyle()
            },
            set: { style in
                var styles = GlobalTextStyleSettings
                    .styles(from: globalJSON)
                if style.isEmpty {
                    styles.removeValue(forKey: element)
                } else {
                    styles[element] = style
                }
                globalJSON = GlobalTextStyleSettings
                    .encode(styles)
            })
    }
}

/// Theme picker + editor, reached from Settings.
struct ThemeSettingsView: View {
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @State private var editing: AppTheme?
    @EnvironmentObject private var store: CommunityStore
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @State private var showThemeImporter = false
    @State private var themeImportError: String?
    @State private var showSaveCurrent = false
    @State private var showSkinPackExport = false
    @State private var saveCurrentName = ""

    private var themes: [AppTheme] {
        ThemeStore.all(customJSON: customJSON)
    }

    var body: some View {
        List {
            Section("테마") {
                ForEach(themes) { theme in
                    Button {
                        selectedID = theme.id
                    } label: {
                        HStack(spacing: 12) {
                            swatches(theme)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(theme.name))
                                    .font(.system(.body,
                                                  design: theme.design))
                                Text(theme.isBuiltIn
                                     ? LocalizedStringKey("기본 제공")
                                     : LocalizedStringKey("사용자 테마"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedID == theme.id {
                                Image(systemName: "checkmark")
                                    .fontWeight(.bold)
                                    .foregroundStyle(theme.accent ?? Color.accentColor)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .contextMenu {
                        if let link = ThemeDeepLink.makeURL(for: theme) {
                            ShareLink(item: link.absoluteString) {
                                Label("테마 링크 공유", systemImage: "link")
                            }
                        }
                        ShareLink(item: ThemeFile(theme: theme),
                                  preview: SharePreview(ThemeFile(theme: theme).fileName)) {
                            Label("테마 파일 내보내기 (.commuse-theme.json)",
                                  systemImage: "square.and.arrow.up")
                        }
                        Button("복제해서 편집") {
                            var copy = theme
                            copy.id = UUID().uuidString
                            copy.name = String(localized: "\(theme.name) 복사본")
                            copy.isBuiltIn = false
                            editing = copy
                        }
                        if !theme.isBuiltIn {
                            Button("편집") { editing = theme }
                            Button("삭제", role: .destructive) {
                                delete(theme)
                            }
                        }
                    }
                }
            }
            Section {
                Button {
                    var theme = ThemeStore.builtIns[0]
                    theme.id = UUID().uuidString
                    theme.name = "새 테마"
                    theme.isBuiltIn = false
                    editing = theme
                } label: {
                    Label("새 테마 만들기",
                          systemImage: "plus.circle")
                }
                Button {
                    saveCurrentName = String(localized: "내 테마")
                    showSaveCurrent = true
                } label: {
                    Label("현재 커스터마이징을 테마로 저장",
                          systemImage: "square.and.arrow.down.on.square")
                }
            }
            Section("사이트별 테마") {
                ForEach(store.communities) { community in
                    Picker(community.name,
                           selection: overrideBinding(for: community)) {
                        Text("전체 테마 따르기").tag("")
                        ForEach(themes) { theme in
                            Text(LocalizedStringKey(theme.name))
                                .tag(theme.id)
                        }
                    }
                }
            }
            Section("가져오기") {
                Button {
                    showThemeImporter = true
                } label: {
                    Label("테마·스킨 팩 파일에서 가져오기",
                          systemImage: "square.and.arrow.down")
                }
                Button {
                    showSkinPackExport = true
                } label: {
                    Label("스킨 팩 내보내기",
                          systemImage: "shippingbox")
                }
            }
        }
        .themedList()
        .navigationTitle("테마")
        .fileImporter(isPresented: $showThemeImporter,
                      allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8),
                   let package = PackImport.parseAny(text) {
                    ThemeStore.beginPackPreview(package)
                } else if let text = try? String(contentsOf: url, encoding: .utf8),
                   let theme = ThemeDeepLink.parse(text) {
                    ThemeStore.beginPreview(theme)
                } else {
                    themeImportError = String(localized: "테마 파일을 읽을 수 없습니다.")
                }
            case .failure(let error):
                themeImportError = error.localizedDescription
            }
        }
        .alert("테마를 가져오지 못했습니다", isPresented: Binding(
            get: { themeImportError != nil },
            set: { if !$0 { themeImportError = nil } }
        )) {
            Button("확인", role: .cancel) { themeImportError = nil }
        } message: {
            Text(LocalizedStringKey(themeImportError ?? ""))
        }
        .sheet(item: $editing) { theme in
            ThemeEditView(theme: theme) { saved in
                save(saved)
            }
        }
        .sheet(isPresented: $showSkinPackExport) {
            SkinPackExportView()
        }
        .alert("현재 커스터마이징을 테마로 저장",
               isPresented: $showSaveCurrent) {
            TextField("테마 이름", text: $saveCurrentName)
            Button("저장") {
                let name = saveCurrentName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                save(ThemeStore.snapshotCurrent(
                    name: name.isEmpty
                        ? String(localized: "내 테마") : name,
                    selectedID: selectedID,
                    customJSON: customJSON))
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("현재 테마와 목록·글·리더 커스터마이징 설정을 새 테마로 저장하고 바로 적용합니다.")
        }
    }

    private func overrideBinding(for community: Community) -> Binding<String> {
        Binding(
            get: {
                guard let key = ThemeStore.hostKey(for: community.url)
                else { return "" }
                return ThemeStore.overrides(from: overridesJSON)[key] ?? ""
            },
            set: { themeID in
                guard let key = ThemeStore.hostKey(for: community.url)
                else { return }
                var dict = ThemeStore.overrides(from: overridesJSON)
                if themeID.isEmpty {
                    dict.removeValue(forKey: key)
                } else {
                    dict[key] = themeID
                }
                overridesJSON = ThemeStore.encodeOverrides(dict)
            })
    }

    private func swatches(_ theme: AppTheme) -> some View {
        HStack(spacing: 4) {
            ForEach([theme.accent, theme.background, theme.text],
                    id: \.self) { color in
                RoundedRectangle(
                    cornerRadius: min(theme.cornerRadius, 8))
                    .fill(color ?? Color.secondary.opacity(0.25))
                    .frame(width: 18, height: 18)
                    .overlay(
                        RoundedRectangle(
                            cornerRadius: min(theme.cornerRadius, 8))
                            .strokeBorder(Color.primary.opacity(0.12)))
            }
        }
    }

    private func save(_ theme: AppTheme) {
        var custom = ThemeStore.customThemes(from: customJSON)
        if let index = custom.firstIndex(where: { $0.id == theme.id }) {
            custom[index] = theme
        } else {
            custom.append(theme)
        }
        customJSON = ThemeStore.encode(custom)
        selectedID = theme.id
    }

    private func delete(_ theme: AppTheme) {
        var custom = ThemeStore.customThemes(from: customJSON)
        custom.removeAll { $0.id == theme.id }
        customJSON = ThemeStore.encode(custom)
        if selectedID == theme.id { selectedID = "system" }
    }
}

private struct ThemeEditView: View {
    @State var theme: AppTheme
    var onSave: (AppTheme) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("이름") {
                    TextField("테마 이름", text: $theme.name)
                }
                Section("색상") {
                    colorRow("강조 색상", hex: $theme.accentHex)
                    colorRow("배경 색상", hex: $theme.backgroundHex)
                    colorRow("텍스트 색상", hex: $theme.textHex)
                }
                Section("글꼴과 레이아웃") {
                    Picker("글꼴", selection: $theme.fontDesign) {
                        Text("기본").tag("default")
                        Text("명조").tag("serif")
                        Text("둥근 글꼴").tag("rounded")
                        Text("고정폭").tag("monospaced")
                    }
                    Picker("행 밀도", selection: $theme.density) {
                        Text("촘촘하게").tag("compact")
                        Text("보통").tag("regular")
                        Text("넉넉하게").tag("roomy")
                    }
                    Picker("화면 모드", selection: $theme.colorScheme) {
                        Text("시스템").tag("system")
                        Text("라이트").tag("light")
                        Text("다크").tag("dark")
                    }
                    VStack(alignment: .leading) {
                        Text("모서리 둥글기 \(Int(theme.cornerRadius))")
                        Slider(value: $theme.cornerRadius,
                               in: 0...20, step: 1)
                    }
                }
                Section("게시판 목록") {
                    triState("아이콘 표시", value: $theme.showForumIcon)
                    triState("즐겨찾기 별 표시",
                             value: $theme.showFavoriteStar)
                    triState("목록 꺾쇠 표시",
                             value: $theme.showListChevron)
                }
                Section("글 목록") {
                    triState("아바타 표시", value: $theme.showPostAvatar)
                    triState("작성자 표시", value: $theme.showPostAuthor)
                    triState("날짜 표시", value: $theme.showPostDate)
                    triState("조회수 표시", value: $theme.showPostViews)
                    triState("공감수 표시", value: $theme.showPostLikes)
                    triState("댓글수 표시", value: $theme.showPostComments)
                    triState("공지 숨기기", value: $theme.hideNotices)
                }
                Section("리더 모드") {
                    Picker("글꼴", selection: $theme.readerFont) {
                        Text("기본").tag(String?.none)
                        ForEach(ReaderFontSettings.fonts,
                                id: \.raw) { font in
                            Text(LocalizedStringKey(font.label))
                                .tag(String?.some(font.raw))
                        }
                    }
                    Picker("글자 크기 (최소)",
                           selection: $theme.readerFontSize) {
                        Text("기본").tag(Double?.none)
                        ForEach(ReaderFontSettings.sizeOptions,
                                id: \.value) { option in
                            Text(LocalizedStringKey(option.label))
                                .tag(Double?.some(option.value))
                        }
                    }
                    Picker("줄간격", selection: $theme.readerLineHeight) {
                        Text("기본").tag(Double?.none)
                        Text("사이트 기본").tag(Double?.some(0))
                        ForEach([1.4, 1.6, 1.8, 2.0], id: \.self) { h in
                            Text(String(format: "%.1f", h))
                                .tag(Double?.some(h))
                        }
                    }
                    Toggle("사용자 지정 CSS 포함", isOn: Binding(
                        get: { theme.readerCSS != nil },
                        set: { theme.readerCSS = $0 ? (theme.readerCSS ?? "") : nil }))
                    if theme.readerCSS != nil {
                        TextEditor(text: Binding(
                            get: { theme.readerCSS ?? "" },
                            set: { theme.readerCSS = $0 }))
                            .font(.system(.footnote, design: .monospaced))
                            .frame(minHeight: 90)
                            .autocorrectionDisabled()
                    }
                }
                Section("목록 스타일") {
                    enumPicker("목록 스타일", value: $theme.listStyle,
                               options: [("automatic", "자동"),
                                         ("plain", "일반"),
                                         ("grouped", "그룹"),
                                         ("insetGrouped", "인셋 그룹")])
                    enumPicker("행 스타일", value: $theme.rowStyle,
                               options: [("plain", "일반"),
                                         ("card", "카드")])
                    enumPicker("구분선", value: $theme.rowSeparator,
                               options: [("automatic", "자동"),
                                         ("visible", "표시"),
                                         ("hidden", "숨김")])
                    optionalColorRow("구분선 색상",
                                     hex: $theme.separatorHex)
                    optionalColorRow("행 배경 색상",
                                     hex: $theme.rowBackgroundHex)
                    enumPicker("섹션 제목", value: $theme.sectionHeaderStyle,
                               options: [("automatic", "자동"),
                                         ("accent", "강조 색상"),
                                         ("uppercase", "대문자"),
                                         ("small", "작게")])
                    doublePicker("행 위아래 여백",
                                 value: $theme.rowVerticalPadding,
                                 options: [0, 4, 8, 12, 16])
                    doublePicker("행 좌우 여백",
                                 value: $theme.rowHorizontalPadding,
                                 options: [0, 8, 16, 20, 24])
                    doublePicker("위젯 간격", value: $theme.rowSpacing,
                                 options: [4, 8, 12, 16, 20])
                    enumPicker("행 정렬", value: $theme.rowAlignment,
                               options: [("top", "위"),
                                         ("center", "가운데")])
                }
                Section("행 레이아웃") {
                    enumPicker("제목 크기", value: $theme.titleTextStyle,
                               options: [("caption", "캡션"),
                                         ("subheadline", "작은 본문"),
                                         ("body", "본문"),
                                         ("headline", "제목")])
                    enumPicker("메타 크기", value: $theme.metaTextStyle,
                               options: [("caption2", "아주 작은 캡션"),
                                         ("caption", "캡션"),
                                         ("footnote", "각주"),
                                         ("subheadline", "작은 본문")])
                    Picker("제목 줄 수", selection: $theme.titleLineLimit) {
                        Text("기본").tag(Int?.none)
                        ForEach([1, 2, 3, 4], id: \.self) { n in
                            Text("\(n)줄").tag(Int?.some(n))
                        }
                    }
                    enumPicker("글 행 레이아웃", value: $theme.postLayout,
                               options: [("standard", "제목 + 메타 아래"),
                                         ("oneLine", "한 줄"),
                                         ("metaAbove", "메타 위"),
                                         ("metaTrailing", "메타 오른쪽")])
                    enumPicker("커뮤니티 행 레이아웃",
                               value: $theme.communityLayout,
                               options: [("standard", "설명 아래"),
                                         ("oneLine", "한 줄")])
                    triState("커뮤니티 설명 표시",
                             value: $theme.showCommunityDescription)
                }
                Section("글 행 위젯") {
                    enumPicker("메타 구분자", value: $theme.metaSeparator,
                               options: [("none", "없음"),
                                         ("dot", "가운데 점"),
                                         ("bar", "세로줄")])
                    enumPicker("메타 아이콘", value: $theme.metaIconStyle,
                               options: [("icon", "아이콘"),
                                         ("text", "글자"),
                                         ("none", "없음")])
                    enumPicker("아바타 위치", value: $theme.avatarPosition,
                               options: [("leading", "왼쪽"),
                                         ("trailing", "오른쪽")])
                    doublePicker("아바타 크기", value: $theme.avatarSize,
                                 options: [24, 28, 36, 44, 52])
                    enumPicker("아바타 모양", value: $theme.avatarShape,
                               options: [("circle", "원"),
                                         ("rounded", "둥근 사각형"),
                                         ("square", "사각형")])
                    enumPicker("공지 배지 위치",
                               value: $theme.noticeBadgePosition,
                               options: [("beforeTitle", "제목 앞"),
                                         ("afterTitle", "제목 뒤"),
                                         ("trailing", "오른쪽 끝"),
                                         ("hidden", "숨김")])
                    enumPicker("배지 모양", value: $theme.badgeStyle,
                               options: [("capsule", "캡슐"),
                                         ("rounded", "둥근 사각형"),
                                         ("plain", "글자만")])
                    optionalColorRow("배지 색상", hex: $theme.badgeHex)
                    ForEach(Array(theme.metaOrder.enumerated()),
                            id: \.element) { index, kind in
                        HStack {
                            Text(LocalizedStringKey(metaKindLabel(kind)))
                            Spacer()
                            Button {
                                moveMeta(kind, by: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .disabled(index == 0)
                            Button {
                                moveMeta(kind, by: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .disabled(index == theme.metaOrder.count - 1)
                        }
                        .buttonStyle(.borderless)
                    }
                    if theme.postMetaOrder != nil {
                        Button("메타 순서 기본값으로") {
                            theme.postMetaOrder = nil
                        }
                    }
                }
                Section("게시판·커뮤니티 위젯") {
                    enumPicker("즐겨찾기 별 위치",
                               value: $theme.forumStarPosition,
                               options: [("leading", "왼쪽"),
                                         ("trailing", "오른쪽")])
                    enumPicker("게시판 아이콘 위치",
                               value: $theme.forumIconPosition,
                               options: [("leading", "왼쪽"),
                                         ("trailing", "오른쪽")])
                    enumPicker("커뮤니티 아이콘 위치",
                               value: $theme.communityIconPosition,
                               options: [("leading", "왼쪽"),
                                         ("trailing", "오른쪽")])
                    doublePicker("커뮤니티 아이콘 크기",
                                 value: $theme.communityIconSize,
                                 options: [20, 24, 28, 36, 44])
                }
                Section("텍스트 위젯") {
                    ForEach(AppTheme.textElements, id: \.self) { element in
                        DisclosureGroup {
                            ThemeTextStyleEditor(
                                style: textStyleBinding(element))
                        } label: {
                            HStack {
                                Text(LocalizedStringKey(
                                    AppTheme.textElementLabel(element)))
                                Spacer()
                                if theme.textStyles?[element]?
                                        .isEmpty == false {
                                    Text("사용자 지정")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section("미리보기") {
                    HStack(spacing: 12) {
                        RoundedRectangle(
                            cornerRadius: theme.cornerRadius)
                            .fill(theme.accent ?? Color.accentColor)
                            .frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("커뮤니티 이름")
                                .themedText("communityName",
                                            base: theme.titleBaseStyle)
                            Text("설명 문구 미리보기")
                                .themedText("communityDescription",
                                            base: theme.metaBaseStyle,
                                            baseColor: .secondary)
                        }
                        .environment(\.appTheme, theme)
                    }
                    .padding(.vertical,
                             theme.density == "roomy" ? 10
                             : theme.density == "compact" ? 0 : 5)
                    .listRowBackground(theme.background)
                    .foregroundStyle(theme.text ?? Color.primary)
                    PostRowView(post: Post(
                        title: "미리보기 글 제목입니다",
                        url: "https://example.com/1",
                        commentCount: 3, author: "작성자",
                        dateText: "12:30", viewsText: "123",
                        likes: 4, isNotice: true),
                        showViews: theme.showPostViews ?? true,
                        showLikes: theme.showPostLikes ?? true,
                        showComments: theme.showPostComments ?? true,
                        showAvatar: theme.showPostAvatar ?? true,
                        showAuthor: theme.showPostAuthor ?? true,
                        showDate: theme.showPostDate ?? true)
                        .environment(\.appTheme, theme)
                        .themedListRow()
                    HStack {
                        ThemedSectionHeader(title: "섹션 제목")
                        Spacer()
                        Text("게시판 이름")
                            .themedText("forumName",
                                        base: theme.titleBaseStyle)
                    }
                    .environment(\.appTheme, theme)
                    .listRowBackground(theme.background)
                    .foregroundStyle(theme.text ?? Color.primary)
                }
            }
            .navigationTitle("테마 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        onSave(theme)
                        dismiss()
                    }
                    .disabled(theme.name
                        .trimmingCharacters(in: .whitespaces)
                        .isEmpty)
                }
            }
        }
    }


    /// Binding to one element's style; writing an empty style
    /// removes it, so unspecified stays unspecified.
    private func textStyleBinding(
        _ element: String) -> Binding<ThemeTextStyle> {
        Binding(
            get: { theme.textStyles?[element] ?? ThemeTextStyle() },
            set: { style in
                var styles = theme.textStyles ?? [:]
                if style.isEmpty {
                    styles.removeValue(forKey: element)
                } else {
                    styles[element] = style
                }
                theme.textStyles = styles.isEmpty ? nil : styles
            })
    }

    /// nil = follow the global setting, so a theme only
    /// overrides the axes it explicitly specifies.
    private func triState(_ label: String,
                          value: Binding<Bool?>) -> some View {
        Picker(LocalizedStringKey(label), selection: value) {
            Text("기본").tag(Bool?.none)
            Text("표시").tag(Bool?.some(true))
            Text("숨김").tag(Bool?.some(false))
        }
    }

    /// Optional enum picker: nil follows the app default.
    private func enumPicker(_ label: String,
                            value: Binding<String?>,
                            options: [(String, String)]) -> some View {
        Picker(LocalizedStringKey(label), selection: value) {
            Text("기본").tag(String?.none)
            ForEach(options, id: \.0) { option in
                Text(LocalizedStringKey(option.1))
                    .tag(String?.some(option.0))
            }
        }
    }

    private func doublePicker(_ label: String,
                              value: Binding<Double?>,
                              options: [Double]) -> some View {
        Picker(LocalizedStringKey(label), selection: value) {
            Text("기본").tag(Double?.none)
            ForEach(options, id: \.self) { option in
                Text("\(Int(option))").tag(Double?.some(option))
            }
        }
    }

    private func metaKindLabel(_ kind: String) -> String {
        switch kind {
        case "author": return "작성자"
        case "memo": return "메모"
        case "date": return "날짜"
        case "views": return "조회수"
        case "likes": return "공감수"
        default: return "댓글수"
        }
    }

    private func moveMeta(_ kind: String, by offset: Int) {
        var order = theme.metaOrder
        guard let index = order.firstIndex(of: kind) else { return }
        let target = index + offset
        guard order.indices.contains(target) else { return }
        order.swapAt(index, target)
        theme.postMetaOrder = order
    }

    @ViewBuilder
    private func optionalColorRow(_ label: String,
                                  hex: Binding<String?>) -> some View {
        HStack {
            ColorPicker(LocalizedStringKey(label),
                        selection: Binding(
                            get: { Color(hex: hex.wrappedValue ?? "")
                                ?? Color.accentColor },
                            set: { hex.wrappedValue = $0.hexString }),
                        supportsOpacity: false)
            if hex.wrappedValue != nil {
                Button("기본값") { hex.wrappedValue = nil }
                    .font(.caption)
            }
        }
    }

    @ViewBuilder
    private func colorRow(_ label: String,
                          hex: Binding<String>) -> some View {
        HStack {
            ColorPicker(LocalizedStringKey(label),
                        selection: Binding(
                            get: { Color(hex: hex.wrappedValue)
                                ?? Color.accentColor },
                            set: { hex.wrappedValue = $0.hexString }),
                        supportsOpacity: false)
            if !hex.wrappedValue.isEmpty {
                Button("기본값") { hex.wrappedValue = "" }
                    .font(.caption)
            }
        }
    }
}

/// Wrapper for an exported theme file / deep-link payload, so
/// import can tell a theme apart from a site config.
struct ThemeExport: Codable {
    var kind: String = "commuse-theme"
    var version: Int = 5
    var theme: AppTheme
}

extension ThemeStore {
    static let siteOverridesKey = "theme.siteOverridesJSON"

    static func overrides(from json: String) -> [String: String] {
        guard let data = json.data(using: .utf8),
              let dict = try? JSONDecoder()
                .decode([String: String].self, from: data)
        else { return [:] }
        return dict
    }

    static func encodeOverrides(_ dict: [String: String]) -> String {
        guard let data = try? JSONEncoder().encode(dict),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    /// Host key for a site override: lowercased host without a
    /// leading www./m. so mobile and desktop hosts share one.
    static func hostKey(for urlString: String) -> String? {
        guard var host = URL(string: urlString)?.host?.lowercased()
        else { return nil }
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        return host
    }

    /// Effective theme for a site: its override when set and
    /// still existing, otherwise the globally selected theme.
    static func effective(selectedID: String, customJSON: String,
                          overridesJSON: String,
                          urlString: String,
                          globalJSON: String? = nil,
                          listStyleJSON: String? = nil,
                          textOrderJSON: String? = nil) -> AppTheme {
        // A bundle preview's per-site theme wins on its
        // site; the preview master wins everywhere else.
        if let key = hostKey(for: urlString),
           let sitePreview = previewSiteThemes[key] {
            return attachingGlobals(
                to: sitePreview, globalJSON: globalJSON,
                listStyleJSON: listStyleJSON,
                textOrderJSON: textOrderJSON)
        }
        // A theme import preview wins over site overrides:
        // the point is seeing the imported theme everywhere.
        if previewOverride != nil {
            return current(selectedID: selectedID,
                           customJSON: customJSON,
                           globalJSON: globalJSON,
                           listStyleJSON: listStyleJSON,
                           textOrderJSON: textOrderJSON)
        }
        if let key = hostKey(for: urlString),
           let overrideID = overrides(from: overridesJSON)[key],
           let theme = all(customJSON: customJSON)
               .first(where: { $0.id == overrideID }) {
            return attachingGlobals(
                to: theme, globalJSON: globalJSON,
                listStyleJSON: listStyleJSON,
                textOrderJSON: textOrderJSON)
        }
        return current(selectedID: selectedID,
                       customJSON: customJSON,
                       globalJSON: globalJSON,
                       listStyleJSON: listStyleJSON,
                       textOrderJSON: textOrderJSON)
    }

    /// Validate/normalize an imported theme. Returns nil for
    /// anything unusable; unknown enum values fall back.
    static func sanitized(_ theme: AppTheme) -> AppTheme? {
        var theme = theme
        // The global layer is local display state, never
        // part of an imported/exported theme.
        theme.globalTextStyles = nil
        theme.globalTextElementOrder = nil
        theme.themeSpecifiedListStyleFields = []
        if let order = theme.textElementOrder {
            var cleaned: [String] = []
            for element in order
            where AppTheme.textElements.contains(element)
                && !cleaned.contains(element) {
                cleaned.append(element)
            }
            theme.textElementOrder =
                cleaned.isEmpty ? nil : cleaned
        }
        theme.name = theme.name
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !theme.name.isEmpty, theme.name.count <= 60
        else { return nil }
        for hex in [theme.accentHex, theme.backgroundHex,
                    theme.textHex]
        where !hex.isEmpty && Color(hex: hex) == nil {
            return nil
        }
        if !["default", "serif", "rounded", "monospaced"]
            .contains(theme.fontDesign) { theme.fontDesign = "default" }
        if !["compact", "regular", "roomy"]
            .contains(theme.density) { theme.density = "regular" }
        if !["system", "light", "dark"]
            .contains(theme.colorScheme) { theme.colorScheme = "system" }
        theme.cornerRadius = min(max(theme.cornerRadius, 0), 20)
        if let font = theme.readerFont,
           !ReaderFontSettings.fonts.contains(where: { $0.raw == font }) {
            theme.readerFont = nil
        }
        if let size = theme.readerFontSize,
           !(size == ReaderFontSettings.followSystemValue
             || (-12...60).contains(size)) {
            theme.readerFontSize = nil
        }
        if let height = theme.readerLineHeight,
           !(0...2.4).contains(height) {
            theme.readerLineHeight = nil
        }
        if let css = theme.readerCSS {
            theme.readerCSS = String(css.prefix(20_000))
        }
        func validEnum(_ value: String?,
                       _ allowed: [String]) -> String? {
            guard let value, allowed.contains(value) else { return nil }
            return value
        }
        theme.listStyle = validEnum(theme.listStyle,
            ["automatic", "plain", "grouped", "insetGrouped"])
        theme.rowStyle = validEnum(theme.rowStyle, ["plain", "card"])
        theme.rowSeparator = validEnum(theme.rowSeparator,
            ["automatic", "visible", "hidden"])
        theme.rowAlignment = validEnum(theme.rowAlignment,
            ["top", "center"])
        theme.sectionHeaderStyle = validEnum(theme.sectionHeaderStyle,
            ["automatic", "accent", "uppercase", "small"])
        theme.titleTextStyle = validEnum(theme.titleTextStyle,
            ["caption", "subheadline", "body", "headline"])
        theme.metaTextStyle = validEnum(theme.metaTextStyle,
            ["caption2", "caption", "footnote", "subheadline"])
        theme.postLayout = validEnum(theme.postLayout,
            ["standard", "oneLine", "metaAbove", "metaTrailing"])
        theme.metaSeparator = validEnum(theme.metaSeparator,
            ["none", "dot", "bar"])
        theme.metaIconStyle = validEnum(theme.metaIconStyle,
            ["icon", "text", "none"])
        theme.avatarPosition = validEnum(theme.avatarPosition,
            ["leading", "trailing"])
        theme.avatarShape = validEnum(theme.avatarShape,
            ["circle", "rounded", "square"])
        theme.noticeBadgePosition = validEnum(
            theme.noticeBadgePosition,
            ["beforeTitle", "afterTitle", "trailing", "hidden"])
        theme.badgeStyle = validEnum(theme.badgeStyle,
            ["capsule", "rounded", "plain"])
        theme.forumStarPosition = validEnum(theme.forumStarPosition,
            ["leading", "trailing"])
        theme.forumIconPosition = validEnum(theme.forumIconPosition,
            ["leading", "trailing"])
        theme.communityIconPosition = validEnum(
            theme.communityIconPosition, ["leading", "trailing"])
        theme.communityLayout = validEnum(theme.communityLayout,
            ["standard", "oneLine"])
        for keyPath in [\AppTheme.separatorHex,
                        \AppTheme.rowBackgroundHex,
                        \AppTheme.badgeHex] {
            if let hex = theme[keyPath: keyPath],
               !hex.isEmpty, Color(hex: hex) == nil {
                theme[keyPath: keyPath] = nil
            }
        }
        func clamped(_ value: Double?,
                     _ range: ClosedRange<Double>) -> Double? {
            value.map { min(max($0, range.lowerBound),
                            range.upperBound) }
        }
        theme.rowVerticalPadding = clamped(
            theme.rowVerticalPadding, 0...32)
        theme.rowHorizontalPadding = clamped(
            theme.rowHorizontalPadding, 0...40)
        theme.rowSpacing = clamped(theme.rowSpacing, 0...32)
        theme.avatarSize = clamped(theme.avatarSize, 16...64)
        theme.communityIconSize = clamped(
            theme.communityIconSize, 14...64)
        if let limit = theme.titleLineLimit,
           !(1...4).contains(limit) {
            theme.titleLineLimit = nil
        }
        if theme.postMetaOrder != nil {
            theme.postMetaOrder = theme.metaOrder
        }
        if let styles = theme.textStyles {
            var cleaned: [String: ThemeTextStyle] = [:]
            for (element, rawStyle) in styles
            where AppTheme.textElements.contains(element) {
                var style = rawStyle
                style.design = validEnum(style.design,
                    ["default", "serif", "rounded", "monospaced"])
                style.weight = validEnum(style.weight,
                    ["light", "regular", "medium", "semibold",
                     "bold", "heavy"])
                style.color = validEnum(style.color,
                    ["text", "secondary", "tertiary", "accent",
                     "custom"])
                if let hex = style.colorHex,
                   Color(hex: hex) == nil {
                    style.colorHex = nil
                    if style.color == "custom" { style.color = nil }
                }
                style.sizeOffset = clamped(style.sizeOffset,
                                           -6...12)
                if !style.isEmpty { cleaned[element] = style }
            }
            theme.textStyles = cleaned.isEmpty ? nil : cleaned
        }
        theme.isBuiltIn = false
        return theme
    }

    static func exportJSON(_ theme: AppTheme) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(ThemeExport(theme: theme)),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    /// Parse theme JSON (wrapper or bare theme). Nil when the
    /// text is not a theme (e.g. a site config).
    static func parseExport(_ text: String) -> AppTheme? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8) else { return nil }
        if let wrapper = try? JSONDecoder()
            .decode(ThemeExport.self, from: data),
           wrapper.kind == "commuse-theme" {
            return sanitized(wrapper.theme)
        }
        if trimmed.contains("accentHex") || trimmed.contains("fontDesign"),
           let theme = try? JSONDecoder().decode(AppTheme.self, from: data) {
            return sanitized(theme)
        }
        return nil
    }
}

/// commuse://theme?data=<payload> sharing. Themes carry no
/// code, so the link channel is safe; import still previews.
/// New links compress the JSON (zlib) before base64url and
/// mark the payload with a "z." prefix — the dot cannot occur
/// in a legacy payload, so old uncompressed links (plain
/// base64url JSON) keep parsing unchanged. Long uncompressed
/// links were getting truncated when pasted/shared; the
/// compressed form is roughly 60% shorter.
enum ThemeDeepLink {
    static let maxPayloadBytes = 32 * 1024
    private static let compressedPrefix = "z."

    static func makeURL(for theme: AppTheme) -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder
            .encode(ThemeExport(theme: theme)),
              data.count <= maxPayloadBytes else { return nil }
        // Only use the compressed form when it actually wins
        // (tiny themes can grow); the plain form stays valid.
        if let compressed = zlib(data, operation: COMPRESSION_STREAM_ENCODE),
           compressed.count + compressedPrefix.count < data.count {
            return URL(string: "commuse://theme?data="
                + compressedPrefix + base64URL(compressed))
        }
        return URL(string: "commuse://theme?data=\(base64URL(data))")
    }

    static func parse(_ text: String) -> AppTheme? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let theme = ThemeStore.parseExport(trimmed) { return theme }
        guard let range = trimmed.range(of: "data=") else { return nil }
        var payload = String(trimmed[range.upperBound...])
        if let end = payload.firstIndex(where: { $0 == "&" || $0.isWhitespace }) {
            payload = String(payload[..<end])
        }
        guard !payload.isEmpty, payload.count <= maxPayloadBytes * 2
        else { return nil }
        let isCompressed = payload.hasPrefix(compressedPrefix)
        if isCompressed {
            payload = String(payload.dropFirst(compressedPrefix.count))
        }
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let decoded = Data(base64Encoded: base64),
              decoded.count <= maxPayloadBytes else { return nil }
        let data: Data
        if isCompressed {
            // Decompression is capped at maxPayloadBytes, so a
            // crafted payload cannot expand without bound.
            guard let inflated = zlib(
                decoded, operation: COMPRESSION_STREAM_DECODE)
            else { return nil }
            data = inflated
        } else {
            data = decoded
        }
        guard data.count <= maxPayloadBytes,
              let json = String(data: data, encoding: .utf8)
        else { return nil }
        return ThemeStore.parseExport(json)
    }

    static func looksImportable(_ text: String) -> Bool {
        text.range(
            of: "commuse://theme\\?data=(z\\.)?[A-Za-z0-9_-]{20,}",
            options: .regularExpression) != nil
            || (text.contains("\"commuse-theme\""))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// zlib encode/decode via the Compression framework.
    /// Output is capped at maxPayloadBytes; nil on error or
    /// when the output would exceed the cap.
    ///
    /// COMPRESSION_ZLIB is raw deflate (no zlib header or
    /// Adler-32 trailer), which is what this app emits.
    /// External generators following the documented "zlib"
    /// format produce the wrapped form (0x78 header), so
    /// decoding also accepts that by stripping the wrapper
    /// and retrying; app-made raw links parse unchanged.
    static func zlib(
        _ input: Data,
        operation: compression_stream_operation,
        cap: Int = maxPayloadBytes
    ) -> Data? {
        if let result = zlibStream(
            input, operation: operation, cap: cap) {
            return result
        }
        guard operation == COMPRESSION_STREAM_DECODE,
              input.count > 6, input.first == 0x78
        else { return nil }
        return zlibStream(
            Data(input.dropFirst(2).dropLast(4)),
            operation: operation, cap: cap)
    }

    private static func zlibStream(
        _ input: Data,
        operation: compression_stream_operation,
        cap: Int
    ) -> Data? {
        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0, state: nil)
        guard compression_stream_init(
            &stream, operation, COMPRESSION_ZLIB)
            == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }

        var output = Data()
        let chunkSize = 16 * 1024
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
                if output.count > cap {
                    status = COMPRESSION_STATUS_ERROR
                    break
                }
            } while status == COMPRESSION_STATUS_OK
        }
        guard status == COMPRESSION_STATUS_END,
              output.count <= cap else { return nil }
        return output
    }
}

/// A theme as a shareable `이름.commuse-theme.json` file.
struct ThemeFile: Transferable {
    let theme: AppTheme

    var fileName: String {
        let cleaned = theme.name
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? "theme" : cleaned).commuse-theme.json"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(file.fileName)
            try Data(ThemeStore.exportJSON(file.theme).utf8)
                .write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// Applies the effective theme for a site (override or global)
/// to a pushed view and everything under it.
struct SiteThemeModifier: ViewModifier {
    let urlString: String
    @AppStorage(ThemeStore.selectedKey) private var selectedID = "system"
    @AppStorage(ThemeStore.customKey) private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @AppStorage(GlobalTextStyleSettings.key)
    private var globalTextStylesJSON = "{}"
    @AppStorage(GlobalListStyleSettings.key)
    private var globalListStyleJSON = "{}"
    @AppStorage(GlobalTextOrderSettings.key)
    private var globalTextOrderJSON = "[]"

    func body(content: Content) -> some View {
        let theme = ThemeStore.effective(
            selectedID: selectedID, customJSON: customJSON,
            overridesJSON: overridesJSON, urlString: urlString,
            globalJSON: globalTextStylesJSON,
            listStyleJSON: globalListStyleJSON,
            textOrderJSON: globalTextOrderJSON)
        content
            .environment(\.appTheme, theme)
            .tint(theme.accent)
            .preferredColorScheme(theme.scheme)
            // The navigation bar belongs to the stack, whose
            // scheme follows the master theme; without this a
            // dark site theme under a light master leaves a
            // dark title over the dark list. iOS-only: macOS
            // has no navigationBar toolbar placement.
#if os(iOS)
            .toolbarColorScheme(theme.scheme, for: .navigationBar)
#endif
    }
}

extension View {
    func siteTheme(urlString: String) -> some View {
        modifier(SiteThemeModifier(urlString: urlString))
    }
}

/// Import summary for a theme arriving by link, file, or
/// clipboard, presented when the theme preview mode ends.
/// The preview itself is the running app wearing the
/// imported theme (ThemeStore.beginPreview); this sheet
/// only carries the summary and the import actions.
/// Nothing saves until the user confirms here.
struct ThemeImportView: View {
    let theme: AppTheme
    /// Re-enter theme preview mode with this theme.
    var onPreview: () -> Void = {}
    @AppStorage(ThemeStore.selectedKey) private var selectedID = "system"
    @AppStorage(ThemeStore.customKey) private var customJSON = "[]"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        summary
    }

    private var summary: some View {
        NavigationStack {
            List {
                Section("테마 가져오기") {
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            ForEach([theme.accent, theme.background,
                                     theme.text], id: \.self) { color in
                                RoundedRectangle(
                                    cornerRadius: min(theme.cornerRadius, 8))
                                    .fill(color ?? Color.secondary.opacity(0.25))
                                    .frame(width: 22, height: 22)
                                    .overlay(RoundedRectangle(
                                        cornerRadius: min(theme.cornerRadius, 8))
                                        .strokeBorder(Color.primary.opacity(0.12)))
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(theme.name)
                                .font(.system(.body, design: theme.design))
                            Text(verbatim: "\(theme.fontDesign) · \(theme.density) · \(theme.colorScheme)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical,
                             theme.density == "roomy" ? 10
                             : theme.density == "compact" ? 0 : 5)
                    .listRowBackground(theme.background)
                    .foregroundStyle(theme.text ?? Color.primary)
                    if let summary = customizationSummary {
                        Text(summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let css = theme.readerCSS,
                       !css.trimmingCharacters(
                           in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("리더 사용자 지정 CSS 포함",
                                  systemImage: "curlybraces")
                                .font(.footnote.weight(.semibold))
                            Text(css)
                                .font(.system(.caption2,
                                              design: .monospaced))
                                .lineLimit(8)
                        }
                    }
                }
                Section {
                    Button {
                        dismiss()
                        onPreview()
                    } label: {
                        Label("미리보기", systemImage: "eye")
                    }
                    Button("가져와서 적용") { save(select: true) }
                    Button("가져오기만") { save(select: false) }
                }
            }
            .navigationTitle("테마 가져오기")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
            }
        }
    }

    private var customizationSummary: String? {
        var parts: [String] = []
        if theme.showForumIcon != nil || theme.showFavoriteStar != nil
            || theme.showListChevron != nil {
            parts.append(String(localized: "게시판 목록 표시"))
        }
        if theme.showPostAvatar != nil || theme.showPostAuthor != nil
            || theme.showPostDate != nil || theme.showPostViews != nil
            || theme.showPostLikes != nil
            || theme.showPostComments != nil
            || theme.hideNotices != nil {
            parts.append(String(localized: "글 목록 메타"))
        }
        if theme.readerFont != nil || theme.readerFontSize != nil
            || theme.readerLineHeight != nil {
            parts.append(String(localized: "리더 글꼴"))
        }
        if theme.listStyle != nil || theme.rowStyle != nil
            || theme.rowSeparator != nil
            || theme.rowBackgroundHex != nil
            || theme.sectionHeaderStyle != nil {
            parts.append(String(localized: "목록 스타일"))
        }
        if theme.postLayout != nil || theme.postMetaOrder != nil
            || theme.avatarPosition != nil
            || theme.noticeBadgePosition != nil
            || theme.communityLayout != nil {
            parts.append(String(localized: "행 레이아웃·위젯"))
        }
        if theme.hasTextStyles {
            parts.append(String(localized: "텍스트 위젯"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func save(select: Bool) {
        var imported = theme
        var custom = ThemeStore.customThemes(from: customJSON)
        // Never overwrite a built-in or an existing custom theme
        // that happens to share the id.
        if ThemeStore.builtIns.contains(where: { $0.id == imported.id })
            || custom.contains(where: { $0.id == imported.id }) {
            imported.id = UUID().uuidString
        }
        custom.append(imported)
        customJSON = ThemeStore.encode(custom)
        if select { selectedID = imported.id }
        ThemeStore.endPreview()
        dismiss()
    }
}
