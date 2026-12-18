import SwiftUI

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

enum ThemeStore {
    static let selectedKey = "theme.selectedID"
    static let customKey = "theme.customJSON"

    static let builtIns: [AppTheme] = [
        AppTheme(id: "system", name: "기본", isBuiltIn: true),
        AppTheme(id: "hanji", name: "한지", accentHex: "#B03A2E",
                 backgroundHex: "#F7F0E1", textHex: "#2B2118",
                 fontDesign: "serif", density: "roomy",
                 cornerRadius: 4, colorScheme: "light",
                 isBuiltIn: true),
        AppTheme(id: "ink", name: "다크 잉크", accentHex: "#E0B34C",
                 backgroundHex: "#101014", textHex: "#EDEAE2",
                 fontDesign: "serif", density: "regular",
                 cornerRadius: 10, colorScheme: "dark",
                 isBuiltIn: true),
        AppTheme(id: "pastel", name: "파스텔", accentHex: "#E07AA5",
                 backgroundHex: "#FDF2F7", textHex: "#4A3542",
                 fontDesign: "rounded", density: "roomy",
                 cornerRadius: 16, colorScheme: "light",
                 isBuiltIn: true),
        AppTheme(id: "contrast", name: "고대비", accentHex: "#0033CC",
                 backgroundHex: "#FFFFFF", textHex: "#000000",
                 fontDesign: "default", density: "compact",
                 cornerRadius: 0, colorScheme: "light",
                 isBuiltIn: true),
        AppTheme(id: "forest", name: "숲", accentHex: "#2E7D4F",
                 backgroundHex: "#EEF5EE", textHex: "#1E3325",
                 fontDesign: "rounded", density: "regular",
                 cornerRadius: 12, colorScheme: "light",
                 isBuiltIn: true),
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
        }
        .themedList()
        .navigationTitle("테마")
        .sheet(item: $editing) { theme in
            ThemeEditView(theme: theme) { saved in
                save(saved)
            }
        }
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
