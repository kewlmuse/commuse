import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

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

    enum CodingKeys: String, CodingKey {
        case id, name, accentHex, backgroundHex, textHex
        case fontDesign, density, cornerRadius, colorScheme
        case isBuiltIn, showForumIcon, showFavoriteStar
        case showListChevron, showPostAvatar, showPostAuthor
        case showPostDate, showPostViews, showPostLikes
        case showPostComments, hideNotices, readerFont
        case readerFontSize, readerLineHeight, readerCSS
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
}

}

enum ThemeStore {
    static let selectedKey = "theme.selectedID"
    static let customKey = "theme.customJSON"

    static let builtIns: [AppTheme] = [
        AppTheme(id: "system", name: "기본", isBuiltIn: true),
        AppTheme(id: "hanji", name: "한지", accentHex: "#B03A2E",
                 backgroundHex: "#F7F0E1", textHex: "#2B2118",
                 fontDesign: "serif", density: "roomy",
                 cornerRadius: 4, colorScheme: "light",
                 isBuiltIn: true, showForumIcon: false,
                 readerFont: "serif", readerFontSize: 18,
                 readerLineHeight: 1.8),
        AppTheme(id: "ink", name: "다크 잉크", accentHex: "#E0B34C",
                 backgroundHex: "#101014", textHex: "#EDEAE2",
                 fontDesign: "serif", density: "regular",
                 cornerRadius: 10, colorScheme: "dark",
                 isBuiltIn: true, showPostViews: false,
                 readerFont: "serif", readerFontSize: 17,
                 readerLineHeight: 1.7),
        AppTheme(id: "pastel", name: "파스텔", accentHex: "#E07AA5",
                 backgroundHex: "#FDF2F7", textHex: "#4A3542",
                 fontDesign: "rounded", density: "roomy",
                 cornerRadius: 16, colorScheme: "light",
                 isBuiltIn: true, showFavoriteStar: false,
                 showListChevron: false, showPostLikes: false,
                 readerFont: "sans", readerLineHeight: 1.6),
        AppTheme(id: "contrast", name: "고대비", accentHex: "#0033CC",
                 backgroundHex: "#FFFFFF", textHex: "#000000",
                 fontDesign: "default", density: "compact",
                 cornerRadius: 0, colorScheme: "light",
                 isBuiltIn: true, showPostAvatar: false,
                 showPostLikes: false, hideNotices: true,
                 readerFont: "sans",
                 readerFontSize: ReaderFontSettings.followSystemValue,
                 readerLineHeight: 1.6),
        AppTheme(id: "forest", name: "숲", accentHex: "#2E7D4F",
                 backgroundHex: "#EEF5EE", textHex: "#1E3325",
                 fontDesign: "rounded", density: "regular",
                 cornerRadius: 12, colorScheme: "light",
                 isBuiltIn: true, showPostComments: false,
                 readerFont: "sans", readerFontSize: 16,
                 readerLineHeight: 1.6),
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

    static func current(selectedID: String,
                        customJSON: String) -> AppTheme {
        all(customJSON: customJSON)
            .first { $0.id == selectedID } ?? builtIns[0]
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
            urlString: urlString)
    }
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
/// color, font design, and row density.
struct ThemedListModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(
                theme.background == nil ? .automatic : .hidden)
            .background(theme.background ?? Color.clear)
            .foregroundStyle(theme.text ?? Color.primary)
            .font(.system(.body, design: theme.design))
            .environment(\.defaultMinListRowHeight,
                         theme.minRowHeight)
    }
}

extension View {
    func themedList() -> some View {
        modifier(ThemedListModifier())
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
    @State private var pendingThemeImport: AppTheme?
    @State private var themeImportError: String?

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
                            copy.name = theme.name + " 복사본"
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
                    Label("테마 파일에서 가져오기",
                          systemImage: "square.and.arrow.down")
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
                   let theme = ThemeDeepLink.parse(text) {
                    pendingThemeImport = theme
                } else {
                    themeImportError = String(localized: "테마 파일을 읽을 수 없습니다.")
                }
            case .failure(let error):
                themeImportError = error.localizedDescription
            }
        }
        .sheet(item: $pendingThemeImport) { theme in
            ThemeImportView(theme: theme)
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
                        Text("기본 설정 따르기").tag(String?.none)
                        ForEach(ReaderFontSettings.fonts,
                                id: \.raw) { font in
                            Text(LocalizedStringKey(font.label))
                                .tag(String?.some(font.raw))
                        }
                    }
                    Picker("글자 크기 (최소)",
                           selection: $theme.readerFontSize) {
                        Text("기본 설정 따르기").tag(Double?.none)
                        ForEach(ReaderFontSettings.sizeOptions,
                                id: \.value) { option in
                            Text(LocalizedStringKey(option.label))
                                .tag(Double?.some(option.value))
                        }
                    }
                    Picker("줄간격", selection: $theme.readerLineHeight) {
                        Text("기본 설정 따르기").tag(Double?.none)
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
                Section("미리보기") {
                    HStack(spacing: 12) {
                        RoundedRectangle(
                            cornerRadius: theme.cornerRadius)
                            .fill(theme.accent ?? Color.accentColor)
                            .frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("커뮤니티 이름")
                                .font(.system(.body,
                                              design: theme.design))
                            Text("설명 문구 미리보기")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical,
                             theme.density == "roomy" ? 10
                             : theme.density == "compact" ? 0 : 5)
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

    /// nil = follow the global setting, so a theme only
    /// overrides the axes it explicitly specifies.
    private func triState(_ label: String,
                          value: Binding<Bool?>) -> some View {
        Picker(LocalizedStringKey(label), selection: value) {
            Text("기본 설정 따르기").tag(Bool?.none)
            Text("표시").tag(Bool?.some(true))
            Text("숨김").tag(Bool?.some(false))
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
    var version: Int = 2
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
                          urlString: String) -> AppTheme {
        if let key = hostKey(for: urlString),
           let overrideID = overrides(from: overridesJSON)[key],
           let theme = all(customJSON: customJSON)
               .first(where: { $0.id == overrideID }) {
            return theme
        }
        return current(selectedID: selectedID, customJSON: customJSON)
    }

    /// Validate/normalize an imported theme. Returns nil for
    /// anything unusable; unknown enum values fall back.
    static func sanitized(_ theme: AppTheme) -> AppTheme? {
        var theme = theme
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

/// commuse://theme?data=<base64url> sharing, same shape and
/// size cap as the site-config deep link. Themes carry no
/// code, so the link channel is safe; import still previews.
enum ThemeDeepLink {
    static let maxPayloadBytes = 32 * 1024

    static func makeURL(for theme: AppTheme) -> URL? {
        guard let data = try? JSONEncoder()
            .encode(ThemeExport(theme: theme)),
              data.count <= maxPayloadBytes else { return nil }
        let payload = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "commuse://theme?data=\(payload)")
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
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              data.count <= maxPayloadBytes,
              let json = String(data: data, encoding: .utf8)
        else { return nil }
        return ThemeStore.parseExport(json)
    }

    static func looksImportable(_ text: String) -> Bool {
        text.range(of: "commuse://theme\\?data=[A-Za-z0-9_-]{20,}",
                   options: .regularExpression) != nil
            || (text.contains("\"commuse-theme\""))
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

    func body(content: Content) -> some View {
        let theme = ThemeStore.effective(
            selectedID: selectedID, customJSON: customJSON,
            overridesJSON: overridesJSON, urlString: urlString)
        content
            .environment(\.appTheme, theme)
            .tint(theme.accent)
            .preferredColorScheme(theme.scheme)
    }
}

extension View {
    func siteTheme(urlString: String) -> some View {
        modifier(SiteThemeModifier(urlString: urlString))
    }
}

/// Import preview for a theme arriving by link, file, or
/// clipboard. Nothing saves until the user confirms.
struct ThemeImportView: View {
    let theme: AppTheme
    @AppStorage(ThemeStore.selectedKey) private var selectedID = "system"
    @AppStorage(ThemeStore.customKey) private var customJSON = "[]"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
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
        dismiss()
    }
}
