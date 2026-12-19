import SwiftUI
import Compression
import CoreTransferable
import UniformTypeIdentifiers

/// A shareable bundle: any combination of the master
/// (globally selected) theme, per-site theme assignments,
/// and site configs. Themes are stored once in `themes`
/// and referenced by id, so a theme used as both master
/// and a site override travels once. Site assignments are
/// keyed by host (www./m. stripped, like ThemeStore
/// overrides), so they apply even if that community is
/// added later. Site configs carry their own baseURL;
/// importing one for an unknown host adds the community,
/// same as a single-config import.
///
/// File form: `이름.commuse-bundle.json`. Link form:
/// `commuse://bundle?data=z.…` (zlib + base64url, like
/// theme links). A bundle containing a script (v2) site
/// config has no link form — scripts travel as files only,
/// same rule as single configs.
struct CommuseBundle: Codable, Identifiable {
    var kind: String = "commuse-bundle"
    var version: Int = 1
    var id: String = UUID().uuidString
    var name: String = ""
    var themes: [AppTheme] = []
    var masterThemeID: String? = nil
    /// host -> theme id
    var siteThemes: [String: String] = [:]
    var siteConfigs: [SiteConfig] = []

    var masterTheme: AppTheme? {
        guard let masterThemeID else { return nil }
        return themes.first { $0.id == masterThemeID }
    }

    /// Site assignments resolved to themes, sorted by host.
    var siteThemeEntries: [(host: String, theme: AppTheme)] {
        siteThemes.keys.sorted().compactMap { host in
            guard let theme = themes.first(
                where: { $0.id == siteThemes[host] })
            else { return nil }
            return (host, theme)
        }
    }

    var hasScriptConfig: Bool {
        siteConfigs.contains { $0.hasScript }
    }

    var isEmpty: Bool {
        masterTheme == nil && siteThemeEntries.isEmpty
            && siteConfigs.isEmpty
    }

    /// Validate/normalize an imported bundle. Themes go
    /// through the same sanitizer as a theme import;
    /// assignments pointing at missing themes and
    /// unusable hosts drop out. Site configs keep their
    /// validation problems for the summary to show (they
    /// just cannot be applied), mirroring single-config
    /// import. Nil when nothing usable remains.
    func sanitized() -> CommuseBundle? {
        guard version <= 1 else { return nil }
        var bundle = self
        bundle.name = String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(60))
        if bundle.name.isEmpty {
            bundle.name = String(localized: "번들")
        }
        var seen: Set<String> = []
        bundle.themes = themes.prefix(50).compactMap { theme in
            guard !seen.contains(theme.id),
                  let clean = ThemeStore.sanitized(theme)
            else { return nil }
            seen.insert(theme.id)
            return clean
        }
        let themeIDs = Set(bundle.themes.map(\.id))
        if let masterThemeID, !themeIDs.contains(masterThemeID) {
            bundle.masterThemeID = nil
        }
        var assignments: [String: String] = [:]
        for (host, themeID) in siteThemes.prefix(100)
        where themeIDs.contains(themeID) {
            guard let key = ThemeStore.hostKey(
                for: "https://\(host)/") else { continue }
            assignments[key] = themeID
        }
        bundle.siteThemes = assignments
        var seenConfigs: Set<String> = []
        bundle.siteConfigs = siteConfigs.prefix(50).filter {
            seenConfigs.insert($0.id).inserted
        }
        // Drop themes nothing references.
        let referenced = Set(assignments.values)
            .union(bundle.masterThemeID.map { [$0] } ?? [])
        bundle.themes = bundle.themes.filter {
            referenced.contains($0.id)
        }
        return bundle.isEmpty ? nil : bundle
    }

    var exportJSON: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    /// Parse bundle JSON. Nil when the text is not a
    /// bundle (theme / site config JSON included).
    static func parseJSON(_ text: String) -> CommuseBundle? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              trimmed.contains("\"commuse-bundle\""),
              let data = trimmed.data(using: .utf8),
              let bundle = try? JSONDecoder()
                .decode(CommuseBundle.self, from: data),
              bundle.kind == "commuse-bundle"
        else { return nil }
        return bundle.sanitized()
    }
}

/// commuse://bundle?data=<payload> sharing. Same payload
/// scheme as theme links (z. prefix = zlib, plain =
/// base64url JSON), with a larger cap since a bundle can
/// carry several themes and configs. Script configs are
/// refused on this channel, like commuse://import.
enum BundleDeepLink {
    static let maxPayloadBytes = 128 * 1024
    private static let compressedPrefix = "z."

    static func makeURL(for bundle: CommuseBundle) -> URL? {
        guard !bundle.hasScriptConfig else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(bundle),
              data.count <= maxPayloadBytes else { return nil }
        if let compressed = ThemeDeepLink.zlib(
                data, operation: COMPRESSION_STREAM_ENCODE,
                cap: maxPayloadBytes),
           compressed.count + compressedPrefix.count < data.count {
            return URL(string: "commuse://bundle?data="
                + compressedPrefix
                + ThemeDeepLink.base64URL(compressed))
        }
        return URL(string: "commuse://bundle?data="
            + ThemeDeepLink.base64URL(data))
    }

    /// Why a bundle has no link form, for the export sheet.
    static func linkUnavailableReason(
        for bundle: CommuseBundle) -> String? {
        if bundle.hasScriptConfig {
            return String(localized:
                "스크립트(v2) 사이트 설정이 포함되어 링크로는 공유할 수 없습니다. 파일로 공유해 주세요.")
        }
        if makeURL(for: bundle) == nil {
            return String(localized:
                "번들이 커서 링크로는 공유할 수 없습니다. 파일로 공유해 주세요.")
        }
        return nil
    }

    static func parse(_ text: String) -> CommuseBundle? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let bundle = CommuseBundle.parseJSON(trimmed) {
            return bundle
        }
        guard let range = trimmed.range(of: "data=")
        else { return nil }
        var payload = String(trimmed[range.upperBound...])
        if let end = payload.firstIndex(
            where: { $0 == "&" || $0.isWhitespace }) {
            payload = String(payload[..<end])
        }
        guard !payload.isEmpty,
              payload.count <= maxPayloadBytes * 2
        else { return nil }
        let isCompressed = payload.hasPrefix(compressedPrefix)
        if isCompressed {
            payload = String(
                payload.dropFirst(compressedPrefix.count))
        }
        var base64 = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let decoded = Data(base64Encoded: base64),
              decoded.count <= maxPayloadBytes else { return nil }
        let data: Data
        if isCompressed {
            guard let inflated = ThemeDeepLink.zlib(
                decoded, operation: COMPRESSION_STREAM_DECODE,
                cap: maxPayloadBytes) else { return nil }
            data = inflated
        } else {
            data = decoded
        }
        guard data.count <= maxPayloadBytes,
              let json = String(data: data, encoding: .utf8),
              let bundle = CommuseBundle.parseJSON(json),
              // A link must not smuggle executable code past
              // the file channel.
              !bundle.hasScriptConfig
        else { return nil }
        return bundle
    }

    static func looksImportable(_ text: String) -> Bool {
        text.range(
            of: "commuse://bundle\\?data=(z\\.)?[A-Za-z0-9_-]{20,}",
            options: .regularExpression) != nil
            || text.contains("\"commuse-bundle\"")
    }
}

extension Notification.Name {
    static let bundlePreviewBegan =
        Notification.Name("bundle.previewBegan")
}

extension ThemeStore {
    /// Switch the running app into bundle preview mode:
    /// the bundle's master theme applies everywhere and
    /// its per-site themes win on their sites, exactly as
    /// they would after applying. Ending the preview (the
    /// floating 미리보기 종료 button) presents the bundle
    /// import summary; nothing saves before that.
    static func beginBundlePreview(_ bundle: CommuseBundle) {
        previewSiteThemes = Dictionary(
            uniqueKeysWithValues: bundle.siteThemeEntries
                .map { ($0.host, $0.theme) })
        previewOverride = bundle.masterTheme
        previewActive = true
        NotificationCenter.default.post(
            name: .bundlePreviewBegan, object: bundle)
    }
}

/// A bundle as a shareable `이름.commuse-bundle.json` file.
struct BundleFile: Transferable {
    let bundle: CommuseBundle

    var fileName: String {
        let cleaned = bundle.name
            .components(separatedBy: CharacterSet(
                charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? "bundle" : cleaned)"
            + ".commuse-bundle.json"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(file.fileName)
            try Data(file.bundle.exportJSON.utf8)
                .write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// Bundle export: pick what goes in — master theme,
/// per-site themes, and any subset of the site configs —
/// then share as a file or a link.
struct BundleExportView: View {
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @State private var name = String(localized: "내 번들")
    @State private var includeMaster = true
    @State private var includeSiteThemes = true
    @State private var includeConfigs = true
    /// Community urls whose config is included; nil = all.
    @State private var selectedConfigURLs: Set<String>? = nil

    private var masterTheme: AppTheme {
        ThemeStore.all(customJSON: customJSON)
            .first { $0.id == selectedID }
            ?? ThemeStore.builtIns[0]
    }

    private var siteAssignments: [(host: String, theme: AppTheme)] {
        let themes = ThemeStore.all(customJSON: customJSON)
        return ThemeStore.overrides(from: overridesJSON)
            .keys.sorted().compactMap { host in
                guard let themeID = ThemeStore
                        .overrides(from: overridesJSON)[host],
                      let theme = themes.first(
                        where: { $0.id == themeID })
                else { return nil }
                return (host, theme)
            }
    }

    private var configCommunities: [Community] {
        store.communities.filter { $0.siteConfig != nil }
    }

    private func configIncluded(_ community: Community) -> Bool {
        selectedConfigURLs?.contains(community.url) ?? true
    }

    private var bundle: CommuseBundle {
        var themes: [AppTheme] = []
        func addTheme(_ theme: AppTheme) {
            var theme = theme
            theme.globalTextStyles = nil
            theme.globalTextElementOrder = nil
            theme.themeSpecifiedListStyleFields = []
            if !themes.contains(where: { $0.id == theme.id }) {
                themes.append(theme)
            }
        }
        var bundle = CommuseBundle()
        bundle.name = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if includeMaster {
            addTheme(masterTheme)
            bundle.masterThemeID = masterTheme.id
        }
        if includeSiteThemes {
            for entry in siteAssignments {
                addTheme(entry.theme)
                bundle.siteThemes[entry.host] = entry.theme.id
            }
        }
        bundle.themes = themes
        if includeConfigs {
            bundle.siteConfigs = configCommunities
                .filter(configIncluded)
                .compactMap(\.siteConfig)
        }
        return bundle
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("번들 이름") {
                    TextField("번들 이름", text: $name)
                }
                Section("포함할 항목") {
                    Toggle(isOn: $includeMaster) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("마스터 테마")
                            Text(LocalizedStringKey(masterTheme.name))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $includeSiteThemes) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("사이트별 테마")
                            Text(siteAssignments.isEmpty
                                 ? LocalizedStringKey("지정된 사이트 테마 없음")
                                 : LocalizedStringKey(
                                    "\(siteAssignments.count)개 사이트"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(siteAssignments.isEmpty)
                    Toggle(isOn: $includeConfigs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("사이트 설정")
                            Text(configCommunities.isEmpty
                                 ? LocalizedStringKey("저장된 사이트 설정 없음")
                                 : LocalizedStringKey(
                                    "\(configCommunities.count)개 사이트"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(configCommunities.isEmpty)
                }
                if includeSiteThemes, !siteAssignments.isEmpty {
                    Section("사이트별 테마") {
                        ForEach(siteAssignments, id: \.host) { entry in
                            HStack {
                                Text(entry.host)
                                Spacer()
                                Text(LocalizedStringKey(entry.theme.name))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if includeConfigs, !configCommunities.isEmpty {
                    Section("사이트 설정 선택") {
                        ForEach(configCommunities) { community in
                            Toggle(isOn: Binding(
                                get: { configIncluded(community) },
                                set: { isOn in
                                    var selected = selectedConfigURLs
                                        ?? Set(configCommunities
                                            .map(\.url))
                                    if isOn {
                                        selected.insert(community.url)
                                    } else {
                                        selected.remove(community.url)
                                    }
                                    selectedConfigURLs = selected
                                })) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(community.name)
                                    if community.siteConfig?
                                        .hasScript == true {
                                        Text("스크립트 포함 (v2)")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                    }
                }
                Section("공유") {
                    ShareLink(item: BundleFile(bundle: bundle),
                              preview: SharePreview(
                                BundleFile(bundle: bundle)
                                    .fileName)) {
                        Label("번들 파일 내보내기 (.commuse-bundle.json)",
                              systemImage: "square.and.arrow.up")
                    }
                    .disabled(bundle.isEmpty)
                    if let link = BundleDeepLink.makeURL(for: bundle) {
                        ShareLink(item: link.absoluteString) {
                            Label("번들 링크 공유 (\(link.absoluteString.count)자)",
                                  systemImage: "link")
                        }
                    } else if !bundle.isEmpty,
                              let reason = BundleDeepLink
                                .linkUnavailableReason(for: bundle) {
                        Text(LocalizedStringKey(reason))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("번들 내보내기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }
}

/// Import summary for a bundle, presented when the bundle
/// preview mode ends. Each part can be left out; site
/// configs dry-run against the live site first and only
/// apply when the preview finds boards, same gate as a
/// single-config import.
struct BundleImportView: View {
    let bundle: CommuseBundle
    /// Re-enter bundle preview mode with this bundle.
    var onPreview: () -> Void = {}
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @State private var includeMaster = true
    @State private var excludedSiteHosts: Set<String> = []
    @State private var excludedConfigIDs: Set<String> = []
    @State private var previews: [String: SiteConfigPreview] = [:]
    @State private var previewsDone = false

    private var selectedSiteEntries:
        [(host: String, theme: AppTheme)] {
        bundle.siteThemeEntries.filter {
            !excludedSiteHosts.contains($0.host)
        }
    }

    private var selectedConfigs: [SiteConfig] {
        bundle.siteConfigs.filter {
            !excludedConfigIDs.contains($0.id)
                && (previews[$0.id]?.boardCount ?? 0) > 0
        }
    }

    private var canApply: Bool {
        (includeMaster && bundle.masterTheme != nil)
            || !selectedSiteEntries.isEmpty
            || !selectedConfigs.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section("번들 가져오기") {
                    Text(bundle.name).bold()
                    Text(bundleSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let master = bundle.masterTheme {
                    Section("마스터 테마") {
                        Toggle(isOn: $includeMaster) {
                            themeRow(master)
                        }
                    }
                }
                if !bundle.siteThemeEntries.isEmpty {
                    Section("사이트별 테마") {
                        ForEach(bundle.siteThemeEntries,
                                id: \.host) { entry in
                            Toggle(isOn: Binding(
                                get: {
                                    !excludedSiteHosts
                                        .contains(entry.host)
                                },
                                set: { isOn in
                                    if isOn {
                                        excludedSiteHosts
                                            .remove(entry.host)
                                    } else {
                                        excludedSiteHosts
                                            .insert(entry.host)
                                    }
                                })) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(entry.host)
                                    Text(LocalizedStringKey(
                                        entry.theme.name))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if !bundle.siteConfigs.isEmpty {
                    Section("사이트 설정") {
                        ForEach(bundle.siteConfigs) { config in
                            configRow(config)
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
                    Button("선택 항목 적용") { apply() }
                        .disabled(!canApply)
                }
            }
            .navigationTitle("번들 가져오기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
            }
            .task { await runPreviews() }
        }
    }

    private var bundleSummary: String {
        var parts: [String] = []
        if bundle.masterTheme != nil {
            parts.append(String(localized: "마스터 테마"))
        }
        if !bundle.siteThemeEntries.isEmpty {
            parts.append(String(localized:
                "사이트 테마 \(bundle.siteThemeEntries.count)개"))
        }
        if !bundle.siteConfigs.isEmpty {
            parts.append(String(localized:
                "사이트 설정 \(bundle.siteConfigs.count)개"))
        }
        return parts.joined(separator: " · ")
    }

    private func themeRow(_ theme: AppTheme) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach([theme.accent, theme.background,
                         theme.text], id: \.self) { color in
                    RoundedRectangle(
                        cornerRadius: min(theme.cornerRadius, 8))
                        .fill(color
                              ?? Color.secondary.opacity(0.25))
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(
                            cornerRadius: min(theme.cornerRadius, 8))
                            .strokeBorder(
                                Color.primary.opacity(0.12)))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(theme.name))
                    .font(.system(.body, design: theme.design))
                Text(verbatim: "\(theme.fontDesign) · "
                     + "\(theme.density) · \(theme.colorScheme)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func configRow(_ config: SiteConfig) -> some View {
        let preview = previews[config.id]
        let usable = (preview?.boardCount ?? 0) > 0
        Toggle(isOn: Binding(
            get: { !excludedConfigIDs.contains(config.id) },
            set: { isOn in
                if isOn {
                    excludedConfigIDs.remove(config.id)
                } else {
                    excludedConfigIDs.insert(config.id)
                }
            })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(config.name.isEmpty
                     ? config.baseURL : config.name)
                Text(config.baseURL)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if config.hasScript {
                    Label("스크립트 포함 (v2)",
                          systemImage: "scroll")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
                if let problems = Optional(config.validationProblems),
                   !problems.isEmpty {
                    Text(problems.joined(separator: "\n"))
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let preview {
                    if usable {
                        Text("게시판 \(preview.boardCount)개 · 샘플 글 \(preview.samplePosts.count)개")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(preview.error
                             ?? String(localized:
                                "게시판을 찾지 못했습니다"))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    HStack(spacing: 6) {
                        ProgressView()
                        Text("확인 중…")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(previewsDone && !usable)
    }

    private func runPreviews() async {
        for config in bundle.siteConfigs
        where previews[config.id] == nil {
            let host = URL(string: config.baseURL)?.host
            let target = store.communities.first {
                URL(string: $0.url)?.host == host
            } ?? Community(
                name: config.name.isEmpty
                    ? (host ?? "새 사이트") : config.name,
                url: config.baseURL,
                description: host ?? config.baseURL,
                icon: "globe", isCustom: true)
            previews[config.id] = await previewSiteConfig(
                config, community: target)
        }
        previewsDone = true
    }

    private func apply() {
        // Save the themes the selected parts reference,
        // remapping ids that collide with different themes.
        // A theme identical to an existing one (built-in
        // included) is reused instead of duplicated.
        var custom = ThemeStore.customThemes(from: customJSON)
        var idMap: [String: String] = [:]
        func saveTheme(_ theme: AppTheme) -> String {
            if let mapped = idMap[theme.id] { return mapped }
            var normalized = theme
            normalized.isBuiltIn = false
            if let builtIn = ThemeStore.builtIns.first(
                where: { $0.id == theme.id }) {
                var builtInNormalized = builtIn
                builtInNormalized.isBuiltIn = false
                if builtInNormalized == normalized {
                    idMap[theme.id] = builtIn.id
                    return builtIn.id
                }
            }
            if let existing = custom.first(
                where: { $0 == normalized }) {
                idMap[theme.id] = existing.id
                return existing.id
            }
            var imported = normalized
            if ThemeStore.builtIns.contains(
                where: { $0.id == imported.id })
                || custom.contains(
                    where: { $0.id == imported.id }) {
                imported.id = UUID().uuidString
            }
            custom.append(imported)
            idMap[theme.id] = imported.id
            return imported.id
        }
        if includeMaster, let master = bundle.masterTheme {
            selectedID = saveTheme(master)
        }
        if !selectedSiteEntries.isEmpty {
            var overrides = ThemeStore.overrides(
                from: overridesJSON)
            for entry in selectedSiteEntries {
                overrides[entry.host] = saveTheme(entry.theme)
            }
            overridesJSON = ThemeStore.encodeOverrides(overrides)
        }
        customJSON = ThemeStore.encode(custom)
        for config in selectedConfigs {
            let host = URL(string: config.baseURL)?.host
            if !store.communities.contains(
                where: { URL(string: $0.url)?.host == host }) {
                _ = store.addCustom(
                    name: config.name.isEmpty
                        ? (host ?? "새 사이트") : config.name,
                    urlString: config.baseURL)
            }
            if let target = store.communities.first(
                where: { URL(string: $0.url)?.host == host }) {
                store.setSiteConfig(config, for: target)
            }
        }
        ThemeStore.endPreview()
        dismiss()
    }
}
