import SwiftUI
import Compression
import CoreTransferable
import UniformTypeIdentifiers

/// Packs, presets, and bundles — the shareable packages.
///
/// - **Site pack** (사이트 팩): a package of site configs.
///   `{kind:"commuse-site-pack", version:1, name, configs}`,
///   file `.commuse-sitepack.json`, link
///   `commuse://sitepack?data=z.…`.
/// - **Skin pack** (스킨 팩): a package of skins (themes;
///   the UI keeps calling them 테마).
///   `{kind:"commuse-skin-pack", version:1, name, skins}`,
///   file `.commuse-skinpack.json`, link
///   `commuse://skinpack?data=z.…`.
/// - **Preset** (프리셋): a set of sites (hosts, order kept)
///   with a master skin and per-site skins, referencing
///   skins by id. Stored in the app; also travels inside
///   bundles, where its skin ids reference the bundle's
///   skin pack (or a built-in skin).
/// - **Bundle** (번들) v2: any combination of a site pack,
///   a skin pack, and presets.
///   `{kind:"commuse-bundle", version:2, name, sitePack?,
///   skinPack?, presets}`, file `.commuse-bundle.json`,
///   link `commuse://bundle?data=z.…`.
///
/// Links are zlib + base64url with a `z.` prefix, like theme
/// links (wrapped zlib also decodes). A package containing
/// a script (v2) site config has no link form — scripts
/// travel as files only, same rule as single configs.
///
/// Bundle v1 (`{themes, masterThemeID, siteThemes,
/// siteConfigs}`) still imports: it converts to a site
/// pack + skin pack + one preset (master/site skins, sites
/// = the config and site-theme hosts) and follows the same
/// preview → summary flow. Export is always v2.
///
/// Importing any package switches the running app into
/// preview mode (master skin everywhere, per-site skins on
/// their sites, community list filtered to the preset's
/// sites); ending the preview shows the summary where each
/// item can be left out. Site configs apply only after a
/// live preview finds boards, same gate as a single-config
/// import. Nothing saves before the summary.

// MARK: - Preset

struct Preset: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    /// Included sites, as host keys (www./m. stripped),
    /// in order. Preview filters the community list to
    /// these; applying skips hosts with no community.
    var sites: [String] = []
    /// Master skin (theme) id; nil = leave the master as is.
    var masterSkinID: String? = nil
    /// host -> skin id, for sites in `sites`. A site with
    /// no entry follows the master when the preset applies.
    var siteSkins: [String: String] = [:]

    /// Skin ids this preset references.
    var referencedSkinIDs: Set<String> {
        var ids = Set(siteSkins.values)
        if let masterSkinID { ids.insert(masterSkinID) }
        return ids
    }

    var hasSkins: Bool {
        masterSkinID != nil || !siteSkins.isEmpty
    }

    /// Normalize an imported/stored preset. Hosts become
    /// host keys, duplicates drop, and skin references
    /// outside `validSkinIDs` (when given) drop out.
    func sanitized(validSkinIDs: Set<String>? = nil) -> Preset? {
        var preset = self
        preset.name = String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(60))
        if preset.name.isEmpty {
            preset.name = String(localized: "프리셋")
        }
        var seen: Set<String> = []
        preset.sites = sites.prefix(100).compactMap { host in
            guard let key = ThemeStore.hostKey(
                    for: "https://\(host)/"),
                  seen.insert(key).inserted
            else { return nil }
            return key
        }
        if let masterSkinID, let validSkinIDs,
           !validSkinIDs.contains(masterSkinID) {
            preset.masterSkinID = nil
        }
        var skins: [String: String] = [:]
        for host in preset.sites {
            guard let skinID = siteSkins[host]
                    ?? siteSkins.first(where: {
                        ThemeStore.hostKey(
                            for: "https://\($0.key)/") == host
                    })?.value
            else { continue }
            if let validSkinIDs,
               !validSkinIDs.contains(skinID) { continue }
            skins[host] = skinID
        }
        preset.siteSkins = skins
        if preset.sites.isEmpty && !preset.hasSkins {
            return nil
        }
        return preset
    }
}

enum PresetStore {
    static let key = "presets.v1"

    static func presets(from json: String) -> [Preset] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder()
                .decode([Preset].self, from: data)
        else { return [] }
        return decoded.compactMap { $0.sanitized() }
    }

    static func encode(_ presets: [Preset]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(presets),
              let json = String(data: data, encoding: .utf8)
        else { return "[]" }
        return json
    }

    static func load() -> [Preset] {
        presets(from: UserDefaults.standard
            .string(forKey: key) ?? "[]")
    }

    static func save(_ presets: [Preset]) {
        UserDefaults.standard.set(encode(presets), forKey: key)
    }

    /// Snapshot of the current app state as a preset: the
    /// community list in order, the selected master theme,
    /// and the per-site overrides for those sites.
    static func snapshotCurrent(
        name: String, communities: [Community],
        selectedID: String, overridesJSON: String) -> Preset {
        var seen: Set<String> = []
        let sites = communities.compactMap { community -> String? in
            guard let key = ThemeStore.hostKey(for: community.url),
                  seen.insert(key).inserted
            else { return nil }
            return key
        }
        let overrides = ThemeStore.overrides(from: overridesJSON)
        return Preset(
            name: name, sites: sites,
            masterSkinID: selectedID,
            siteSkins: overrides.filter { sites.contains($0.key) })
    }

    /// Apply a preset's skins: master (when set) plus the
    /// per-site assignments for its sites. A preset site
    /// with no skin follows the master again (its override
    /// is removed). Sites with no community are skipped and
    /// returned so the caller can say so; skin ids are
    /// already resolved by the caller (import remapping).
    static func apply(
        _ preset: Preset, masterSkinID: String?,
        siteSkinIDs: [String: String],
        communityHosts: Set<String>,
        selectedID: inout String,
        overrides: inout [String: String]) -> [String] {
        if let masterSkinID {
            selectedID = masterSkinID
        }
        var skipped: [String] = []
        for host in preset.sites {
            guard communityHosts.contains(host) else {
                skipped.append(host)
                continue
            }
            if let skinID = siteSkinIDs[host] {
                overrides[host] = skinID
            } else {
                overrides.removeValue(forKey: host)
            }
        }
        return skipped
    }
}

// MARK: - Site pack / skin pack

struct SitePack: Codable, Equatable {
    /// Present in a standalone pack file/link; nil when
    /// nested inside a bundle (the bundle carries the kind).
    var kind: String? = "commuse-site-pack"
    var version: Int? = 1
    var name: String = ""
    var configs: [SiteConfig] = []

    var hasScript: Bool { configs.contains { $0.hasScript } }

    func sanitized() -> SitePack? {
        guard (version ?? 1) <= 1 else { return nil }
        var pack = self
        pack.name = String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(60))
        if pack.name.isEmpty {
            pack.name = String(localized: "사이트 팩")
        }
        var seen: Set<String> = []
        pack.configs = configs.prefix(50).filter {
            seen.insert($0.id).inserted
        }
        return pack.configs.isEmpty ? nil : pack
    }

    var exportJSON: String { PackJSON.encode(self) }

    static func parseJSON(_ text: String) -> SitePack? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              trimmed.contains("\"commuse-site-pack\""),
              let data = trimmed.data(using: .utf8),
              let pack = try? JSONDecoder()
                .decode(SitePack.self, from: data),
              pack.kind == "commuse-site-pack"
        else { return nil }
        return pack.sanitized()
    }
}

struct SkinPack: Codable, Equatable {
    var kind: String? = "commuse-skin-pack"
    var version: Int? = 1
    var name: String = ""
    var skins: [AppTheme] = []

    func sanitized() -> SkinPack? {
        guard (version ?? 1) <= 1 else { return nil }
        var pack = self
        pack.name = String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(60))
        if pack.name.isEmpty {
            pack.name = String(localized: "스킨 팩")
        }
        var seen: Set<String> = []
        pack.skins = skins.prefix(50).compactMap { skin in
            guard !seen.contains(skin.id),
                  let clean = ThemeStore.sanitized(skin)
            else { return nil }
            seen.insert(skin.id)
            return clean
        }
        return pack.skins.isEmpty ? nil : pack
    }

    var exportJSON: String { PackJSON.encode(self) }

    static func parseJSON(_ text: String) -> SkinPack? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              trimmed.contains("\"commuse-skin-pack\""),
              let data = trimmed.data(using: .utf8),
              let pack = try? JSONDecoder()
                .decode(SkinPack.self, from: data),
              pack.kind == "commuse-skin-pack"
        else { return nil }
        return pack.sanitized()
    }
}

enum PackJSON {
    static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value),
              let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    /// A skin as it travels in a pack: the global display
    /// layer never leaves the app.
    static func exportable(_ theme: AppTheme) -> AppTheme {
        var theme = theme
        theme.globalTextStyles = nil
        theme.globalTextElementOrder = nil
        theme.themeSpecifiedListStyleFields = []
        // Pack/bundle files embed imported fonts the skin
        // references (links then exceed their cap and are
        // not offered; the file carries the font).
        return CustomFontStore.withEmbeddedData(theme)
    }

    static func fileName(_ name: String, fallback: String,
                         suffix: String) -> String {
        let cleaned = name
            .components(separatedBy: CharacterSet(
                charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? fallback : cleaned)\(suffix)"
    }
}

// MARK: - Bundle v2 (+ v1 import)

struct CommuseBundle: Codable, Identifiable {
    var kind: String = "commuse-bundle"
    var version: Int = 2
    var id: String = UUID().uuidString
    var name: String = ""
    var sitePack: SitePack? = nil
    var skinPack: SkinPack? = nil
    var presets: [Preset] = []

    var configs: [SiteConfig] { sitePack?.configs ?? [] }
    var skins: [AppTheme] { skinPack?.skins ?? [] }

    var hasScriptConfig: Bool {
        sitePack?.hasScript ?? false
    }

    var isEmpty: Bool {
        configs.isEmpty && skins.isEmpty && presets.isEmpty
    }

    /// A skin by id: the pack's copy first, then a built-in
    /// (a preset may reference a built-in skin the pack
    /// does not carry).
    func skin(id: String?) -> AppTheme? {
        guard let id else { return nil }
        return skins.first { $0.id == id }
            ?? ThemeStore.builtIns.first { $0.id == id }
    }

    func sanitized() -> CommuseBundle? {
        guard version <= 2 else { return nil }
        var bundle = self
        bundle.version = 2
        bundle.name = String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(60))
        if bundle.name.isEmpty {
            bundle.name = String(localized: "번들")
        }
        bundle.sitePack = sitePack?.sanitized()
        bundle.sitePack?.kind = nil
        bundle.sitePack?.version = nil
        bundle.skinPack = skinPack?.sanitized()
        bundle.skinPack?.kind = nil
        bundle.skinPack?.version = nil
        let validSkinIDs = Set(bundle.skins.map(\.id))
            .union(ThemeStore.builtIns.map(\.id))
        var seen: Set<String> = []
        bundle.presets = presets.prefix(20).compactMap { preset in
            guard !seen.contains(preset.id),
                  let clean = preset.sanitized(
                    validSkinIDs: validSkinIDs)
            else { return nil }
            seen.insert(preset.id)
            return clean
        }
        return bundle.isEmpty ? nil : bundle
    }

    var exportJSON: String { PackJSON.encode(self) }

    /// Parse bundle JSON, v2 or legacy v1. Nil when the
    /// text is not a bundle (pack / theme / config JSON
    /// included).
    static func parseJSON(_ text: String) -> CommuseBundle? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              trimmed.contains("\"commuse-bundle\""),
              let data = trimmed.data(using: .utf8)
        else { return nil }
        struct Peek: Decodable {
            var kind: String
            var version: Int?
        }
        guard let peek = try? JSONDecoder()
                .decode(Peek.self, from: data),
              peek.kind == "commuse-bundle"
        else { return nil }
        if (peek.version ?? 1) <= 1 {
            guard let legacy = try? JSONDecoder()
                    .decode(LegacyBundleV1.self, from: data)
            else { return nil }
            return legacy.converted().sanitized()
        }
        guard peek.version == 2,
              let bundle = try? JSONDecoder()
                .decode(CommuseBundle.self, from: data)
        else { return nil }
        return bundle.sanitized()
    }
}

/// Bundle v1, import-only. Converts to v2: themes become
/// the skin pack, configs the site pack, and the master /
/// per-site assignments become one preset whose sites are
/// the config hosts followed by the site-theme hosts.
private struct LegacyBundleV1: Decodable {
    var kind: String = "commuse-bundle"
    var version: Int = 1
    var id: String = UUID().uuidString
    var name: String = ""
    var themes: [AppTheme] = []
    var masterThemeID: String? = nil
    var siteThemes: [String: String] = [:]
    var siteConfigs: [SiteConfig] = []

    enum CodingKeys: String, CodingKey {
        case kind, version, id, name, themes
        case masterThemeID, siteThemes, siteConfigs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
            ?? "commuse-bundle"
        version = try c.decodeIfPresent(Int.self, forKey: .version)
            ?? 1
        id = try c.decodeIfPresent(String.self, forKey: .id)
            ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? ""
        themes = try c.decodeIfPresent([AppTheme].self,
                                       forKey: .themes) ?? []
        masterThemeID = try c.decodeIfPresent(
            String.self, forKey: .masterThemeID)
        siteThemes = try c.decodeIfPresent(
            [String: String].self, forKey: .siteThemes) ?? [:]
        siteConfigs = try c.decodeIfPresent(
            [SiteConfig].self, forKey: .siteConfigs) ?? []
    }

    func converted() -> CommuseBundle {
        var sites: [String] = []
        for config in siteConfigs {
            if let key = ThemeStore.hostKey(for: config.baseURL),
               !sites.contains(key) {
                sites.append(key)
            }
        }
        for host in siteThemes.keys.sorted() {
            if let key = ThemeStore.hostKey(
                    for: "https://\(host)/"),
               !sites.contains(key) {
                sites.append(key)
            }
        }
        var presets: [Preset] = []
        if masterThemeID != nil || !siteThemes.isEmpty
            || !sites.isEmpty {
            presets = [Preset(
                name: name.isEmpty
                    ? String(localized: "프리셋") : name,
                sites: sites,
                masterSkinID: masterThemeID,
                siteSkins: siteThemes)]
        }
        return CommuseBundle(
            id: id, name: name,
            sitePack: siteConfigs.isEmpty ? nil : SitePack(
                kind: nil, version: nil,
                name: name, configs: siteConfigs),
            skinPack: themes.isEmpty ? nil : SkinPack(
                kind: nil, version: nil,
                name: name, skins: themes),
            presets: presets)
    }
}

// MARK: - Deep links

/// commuse://bundle|sitepack|skinpack?data=<payload>
/// sharing. Same payload scheme as theme links (z. prefix
/// = zlib, plain = base64url JSON), with a larger cap
/// since a package can carry several skins and configs.
/// Script configs are refused on this channel, like
/// commuse://import.
enum PackDeepLink {
    static let maxPayloadBytes = 128 * 1024
    private static let compressedPrefix = "z."

    static func makeURL(host: String, json: String,
                        hasScript: Bool) -> URL? {
        guard !hasScript else { return nil }
        let data = Data(json.utf8)
        guard data.count <= maxPayloadBytes else { return nil }
        if let compressed = ThemeDeepLink.zlib(
                data, operation: COMPRESSION_STREAM_ENCODE,
                cap: maxPayloadBytes),
           compressed.count + compressedPrefix.count < data.count {
            return URL(string: "commuse://\(host)?data="
                + compressedPrefix
                + ThemeDeepLink.base64URL(compressed))
        }
        return URL(string: "commuse://\(host)?data="
            + ThemeDeepLink.base64URL(data))
    }

    /// Why a package has no link form, for export screens.
    static func linkUnavailableReason(
        hasScript: Bool, url: URL?) -> String? {
        if hasScript {
            return String(localized:
                "스크립트(v2) 사이트 설정이 포함되어 링크로는 공유할 수 없습니다. 파일로 공유해 주세요.")
        }
        if url == nil {
            return String(localized:
                "내용이 커서 링크로는 공유할 수 없습니다. 파일로 공유해 주세요.")
        }
        return nil
    }

    /// Decode the `data=` payload of a pack/bundle link to
    /// its JSON text. Nil for anything malformed or over
    /// the cap.
    static func decodePayload(_ text: String) -> String? {
        guard let range = text.range(of: "data=")
        else { return nil }
        var payload = String(text[range.upperBound...])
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
        guard data.count <= maxPayloadBytes else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func looksImportable(_ text: String) -> Bool {
        text.range(
            of: "commuse://(bundle|sitepack|skinpack)\\?data=(z\\.)?[A-Za-z0-9_-]{20,}",
            options: .regularExpression) != nil
            || text.contains("\"commuse-bundle\"")
            || text.contains("\"commuse-site-pack\"")
            || text.contains("\"commuse-skin-pack\"")
    }
}

// MARK: - Import package

/// Any importable package, normalized to a bundle plus
/// what it arrived as (for titles). A standalone site/skin
/// pack becomes a bundle holding just that pack; a saved
/// preset being previewed becomes a bundle holding its
/// skins and itself, with no summary at the end.
struct ImportPackage: Identifiable {
    enum Kind {
        case bundle, sitePack, skinPack, savedPreset
    }

    var kind: Kind
    var bundle: CommuseBundle
    var showsSummary: Bool = true

    var id: String { "\(kind)-\(bundle.id)" }

    var title: String {
        switch kind {
        case .bundle: return String(localized: "번들 가져오기")
        case .sitePack:
            return String(localized: "사이트 팩 가져오기")
        case .skinPack:
            return String(localized: "스킨 팩 가져오기")
        case .savedPreset:
            return String(localized: "프리셋 미리보기")
        }
    }

    /// What the preview can show: one option per preset
    /// (its master/site skins + site filter), else one per
    /// skin (that skin as master), else a single bare
    /// option (site pack: the list as is).
    struct PreviewOption {
        var label: String
        var master: AppTheme?
        var siteThemes: [String: AppTheme]
        /// Ordered hosts the community list filters to;
        /// nil = no filtering.
        var filterHosts: [String]?
    }

    var previewOptions: [PreviewOption] {
        if !bundle.presets.isEmpty {
            return bundle.presets.map { preset in
                var siteThemes: [String: AppTheme] = [:]
                for (host, skinID) in preset.siteSkins {
                    if let skin = bundle.skin(id: skinID) {
                        siteThemes[host] = skin
                    }
                }
                return PreviewOption(
                    label: preset.name,
                    master: bundle.skin(id: preset.masterSkinID),
                    siteThemes: siteThemes,
                    filterHosts: preset.sites.isEmpty
                        ? nil : preset.sites)
            }
        }
        if !bundle.skins.isEmpty {
            return bundle.skins.map { skin in
                PreviewOption(label: skin.name, master: skin,
                              siteThemes: [:],
                              filterHosts: nil)
            }
        }
        return [PreviewOption(label: bundle.name, master: nil,
                              siteThemes: [:], filterHosts: nil)]
    }

    /// A saved preset as a preview package: its referenced
    /// skins resolved from the app's themes.
    static func savedPreset(_ preset: Preset,
                            themes: [AppTheme]) -> ImportPackage {
        let skins = preset.referencedSkinIDs.compactMap { id in
            themes.first { $0.id == id }
        }
        let bundle = CommuseBundle(
            name: preset.name,
            skinPack: skins.isEmpty ? nil : SkinPack(
                kind: nil, version: nil,
                name: preset.name,
                skins: skins.map(PackJSON.exportable)),
            presets: [preset])
        return ImportPackage(kind: .savedPreset, bundle: bundle,
                             showsSummary: false)
    }
}

enum PackImport {
    /// Parse any package from link or JSON text. Link
    /// payloads must not carry script configs; JSON text
    /// (file, clipboard, share extension) may, like the
    /// old bundle import.
    static func parseAny(_ text: String) -> ImportPackage? {
        let trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("commuse://bundle?")
            || trimmed.contains("commuse://sitepack?")
            || trimmed.contains("commuse://skinpack?") {
            guard let json = PackDeepLink.decodePayload(trimmed),
                  let package = parseJSON(json),
                  // A link must not smuggle executable code
                  // past the file channel.
                  !package.bundle.hasScriptConfig
            else { return nil }
            return package
        }
        return parseJSON(trimmed)
    }

    static func parseJSON(_ text: String) -> ImportPackage? {
        if let bundle = CommuseBundle.parseJSON(text) {
            return ImportPackage(kind: .bundle, bundle: bundle)
        }
        if let pack = SitePack.parseJSON(text) {
            var nested = pack
            nested.kind = nil
            nested.version = nil
            return ImportPackage(
                kind: .sitePack,
                bundle: CommuseBundle(name: pack.name,
                                      sitePack: nested))
        }
        if let pack = SkinPack.parseJSON(text) {
            var nested = pack
            nested.kind = nil
            nested.version = nil
            return ImportPackage(
                kind: .skinPack,
                bundle: CommuseBundle(name: pack.name,
                                      skinPack: nested))
        }
        return nil
    }
}

extension Notification.Name {
    static let packPreviewBegan =
        Notification.Name("pack.previewBegan")
}

extension ThemeStore {
    /// Switch the running app into package preview mode
    /// with one of its preview options: master skin
    /// everywhere, per-site skins on their sites, and the
    /// community list filtered to the preset's sites.
    /// Ending the preview (the floating 미리보기 종료
    /// button) presents the import summary; nothing saves
    /// before that.
    static func beginPackPreview(_ package: ImportPackage,
                                 optionIndex: Int = 0) {
        setPreviewOption(package, optionIndex: optionIndex)
        previewActive = true
        NotificationCenter.default.post(
            name: .packPreviewBegan, object: package,
            userInfo: ["optionIndex": optionIndex])
    }

    /// Restore a package preview kept after declining a
    /// replacement import (no new notification).
    static func restorePackPreview(_ package: ImportPackage,
                                   optionIndex: Int) {
        setPreviewOption(package, optionIndex: optionIndex)
        previewActive = true
    }

    /// Switch the running preview to another option
    /// (another preset / skin) without restarting it.
    static func setPreviewOption(_ package: ImportPackage,
                                 optionIndex: Int) {
        let options = package.previewOptions
        let option = options[min(max(optionIndex, 0),
                                 options.count - 1)]
        CustomFontStore.registerEmbedded(
            option.master?.fonts)
        for theme in option.siteThemes.values {
            CustomFontStore.registerEmbedded(theme.fonts)
        }
        previewSiteThemes = option.siteThemes
        previewOverride = option.master
        previewSiteFilter = option.filterHosts
        previewLabel = option.label
    }
}

/// A package as a shareable file.
struct PackFile: Transferable {
    let fileName: String
    let json: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(file.fileName)
            try Data(file.json.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// Share rows shared by the export screens: file, link,
/// or why there is no link.
struct PackShareSection: View {
    let file: PackFile
    let fileLabel: LocalizedStringKey
    let linkLabel: LocalizedStringKey
    let link: URL?
    let hasScript: Bool
    var disabled: Bool = false

    var body: some View {
        Section("공유") {
            ShareLink(item: file,
                      preview: SharePreview(file.fileName)) {
                Label(fileLabel,
                      systemImage: "square.and.arrow.up")
            }
            .disabled(disabled)
            if let link {
                ShareLink(item: link.absoluteString) {
                    Label(linkLabel, systemImage: "link")
                }
                .disabled(disabled)
            } else if !disabled,
                      let reason = PackDeepLink
                        .linkUnavailableReason(
                            hasScript: hasScript, url: link) {
                Text(LocalizedStringKey(reason))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Skin row with color swatches, shared by the summary
/// and the export pickers.
struct SkinRowLabel: View {
    let skin: AppTheme

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach([skin.accent, skin.background, skin.text],
                        id: \.self) { color in
                    RoundedRectangle(
                        cornerRadius: min(skin.cornerRadius, 8))
                        .fill(color
                              ?? Color.secondary.opacity(0.25))
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(
                            cornerRadius: min(skin.cornerRadius, 8))
                            .strokeBorder(
                                Color.primary.opacity(0.12)))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(skin.name))
                    .font(.system(.body, design: skin.design))
                Text(verbatim: "\(skin.fontDesign) · "
                     + "\(skin.density) · \(skin.colorScheme)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Site pack / skin pack export

/// Site pack export: pick site configs, share as a file
/// or a link (file only when a script config is picked).
struct SitePackExportView: View {
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = String(localized: "내 사이트 팩")
    /// Community urls included; nil = all.
    @State private var selectedURLs: Set<String>? = nil

    private var configCommunities: [Community] {
        store.communities.filter { $0.siteConfig != nil }
    }

    private func included(_ community: Community) -> Bool {
        selectedURLs?.contains(community.url) ?? true
    }

    private var pack: SitePack {
        SitePack(
            name: name.trimmingCharacters(
                in: .whitespacesAndNewlines),
            configs: configCommunities
                .filter(included)
                .compactMap(\.siteConfig))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("사이트 팩 이름") {
                    TextField("사이트 팩 이름", text: $name)
                }
                Section("사이트 설정 선택") {
                    if configCommunities.isEmpty {
                        Text("저장된 사이트 설정 없음")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(configCommunities) { community in
                        Toggle(isOn: Binding(
                            get: { included(community) },
                            set: { isOn in
                                var selected = selectedURLs
                                    ?? Set(configCommunities
                                        .map(\.url))
                                if isOn {
                                    selected.insert(community.url)
                                } else {
                                    selected.remove(community.url)
                                }
                                selectedURLs = selected
                            })) {
                            VStack(alignment: .leading, spacing: 2) {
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
                PackShareSection(
                    file: PackFile(
                        fileName: PackJSON.fileName(
                            pack.name, fallback: "site-pack",
                            suffix: ".commuse-sitepack.json"),
                        json: pack.exportJSON),
                    fileLabel: "사이트 팩 파일 내보내기 (.commuse-sitepack.json)",
                    linkLabel: "사이트 팩 링크 공유",
                    link: PackDeepLink.makeURL(
                        host: "sitepack", json: pack.exportJSON,
                        hasScript: pack.hasScript),
                    hasScript: pack.hasScript,
                    disabled: pack.configs.isEmpty)
            }
            .navigationTitle("사이트 팩 내보내기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }
}

/// Skin pack export: pick skins (themes), share as a file
/// or a link.
struct SkinPackExportView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @State private var name = String(localized: "내 스킨 팩")
    /// Skin ids included; nil = just the selected theme.
    @State private var selectedIDs: Set<String>? = nil

    private var themes: [AppTheme] {
        ThemeStore.all(customJSON: customJSON)
    }

    private func included(_ theme: AppTheme) -> Bool {
        selectedIDs?.contains(theme.id)
            ?? (theme.id == selectedID)
    }

    private var pack: SkinPack {
        SkinPack(
            name: name.trimmingCharacters(
                in: .whitespacesAndNewlines),
            skins: themes.filter(included)
                .map(PackJSON.exportable))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("스킨 팩 이름") {
                    TextField("스킨 팩 이름", text: $name)
                }
                Section("스킨(테마) 선택") {
                    ForEach(themes) { theme in
                        Toggle(isOn: Binding(
                            get: { included(theme) },
                            set: { isOn in
                                var selected = selectedIDs
                                    ?? [selectedID]
                                if isOn {
                                    selected.insert(theme.id)
                                } else {
                                    selected.remove(theme.id)
                                }
                                selectedIDs = selected
                            })) {
                            SkinRowLabel(skin: theme)
                        }
                    }
                }
                PackShareSection(
                    file: PackFile(
                        fileName: PackJSON.fileName(
                            pack.name, fallback: "skin-pack",
                            suffix: ".commuse-skinpack.json"),
                        json: pack.exportJSON),
                    fileLabel: "스킨 팩 파일 내보내기 (.commuse-skinpack.json)",
                    linkLabel: "스킨 팩 링크 공유",
                    link: PackDeepLink.makeURL(
                        host: "skinpack", json: pack.exportJSON,
                        hasScript: false),
                    hasScript: false,
                    disabled: pack.skins.isEmpty)
            }
            .navigationTitle("스킨 팩 내보내기")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Preset editor

/// Create or edit a preset: name, site set, master skin,
/// per-site skins. Skins come from the app's themes; the
/// caller decides where the result is stored (preset list
/// or a bundle draft).
struct PresetEditorView: View {
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @State private var preset: Preset
    var onSave: (Preset) -> Void

    init(preset: Preset, onSave: @escaping (Preset) -> Void) {
        _preset = State(initialValue: preset)
        self.onSave = onSave
    }

    private var themes: [AppTheme] {
        ThemeStore.all(customJSON: customJSON)
    }

    /// Community hosts in list order, plus any preset site
    /// with no community here (kept, shown by host).
    private var siteRows: [(host: String, label: String)] {
        var rows: [(String, String)] = []
        var seen: Set<String> = []
        for community in store.communities {
            guard let host = ThemeStore.hostKey(
                    for: community.url),
                  seen.insert(host).inserted
            else { continue }
            rows.append((host, community.name))
        }
        for host in preset.sites where !seen.contains(host) {
            rows.append((host, host))
        }
        return rows
    }

    private var canSave: Bool {
        !preset.name.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty
            && !preset.sites.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("프리셋 이름") {
                    TextField("프리셋 이름", text: $preset.name)
                }
                Section("사이트 선택") {
                    ForEach(siteRows, id: \.host) { row in
                        Toggle(isOn: Binding(
                            get: { preset.sites.contains(row.host) },
                            set: { isOn in
                                if isOn {
                                    if !preset.sites
                                        .contains(row.host) {
                                        preset.sites.append(row.host)
                                    }
                                } else {
                                    preset.sites.removeAll {
                                        $0 == row.host
                                    }
                                    preset.siteSkins
                                        .removeValue(forKey: row.host)
                                }
                            })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.label)
                                if row.label != row.host {
                                    Text(row.host)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section("마스터 스킨(테마)") {
                    Picker("마스터 스킨(테마)", selection: Binding(
                        get: { preset.masterSkinID ?? "" },
                        set: {
                            preset.masterSkinID =
                                $0.isEmpty ? nil : $0
                        })) {
                        Text("바꾸지 않음").tag("")
                        ForEach(themes) { theme in
                            Text(LocalizedStringKey(theme.name))
                                .tag(theme.id)
                        }
                    }
                    .themedPickerStyle()
                }
                if !preset.sites.isEmpty {
                    Section("사이트별 스킨(테마)") {
                        ForEach(preset.sites, id: \.self) { host in
                            Picker(host, selection: Binding(
                                get: { preset.siteSkins[host] ?? "" },
                                set: { skinID in
                                    if skinID.isEmpty {
                                        preset.siteSkins
                                            .removeValue(forKey: host)
                                    } else {
                                        preset.siteSkins[host] = skinID
                                    }
                                })) {
                                Text("기본").tag("")
                                ForEach(themes) { theme in
                                    Text(LocalizedStringKey(
                                        theme.name))
                                        .tag(theme.id)
                                }
                            }
                            .themedPickerStyle()
                        }
                    }
                }
            }
            .navigationTitle("프리셋 편집")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        if let clean = preset.sanitized() {
                            onSave(clean)
                        }
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Preset list

/// 설정 → 프리셋: saved presets with apply / preview /
/// edit / delete, plus snapshot-current creation.
struct PresetListView: View {
    @EnvironmentObject private var store: CommunityStore
    @AppStorage(PresetStore.key)
    private var presetsJSON = "[]"
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @State private var editing: Preset?
    @State private var showSnapshot = false
    @State private var snapshotName = ""
    @State private var resultMessage: String?
    @State private var pendingDeletePreset: Preset?
    private var isPreviewing: Bool { ThemeStore.isPreviewing }

    private var presets: [Preset] {
        PresetStore.presets(from: presetsJSON)
    }

    private var themes: [AppTheme] {
        ThemeStore.all(customJSON: customJSON)
    }

    var body: some View {
        List {
            if isPreviewing {
                Section {
                    Label("미리보기 중에는 프리셋 변경이 잠겨 있습니다. 미리보기를 종료한 뒤 변경하세요.",
                          systemImage: "eye")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("프리셋") {
                if presets.isEmpty {
                    Text("저장된 프리셋이 없습니다. 현재 상태로 만들거나 번들에서 가져올 수 있습니다.")
                        .foregroundStyle(.secondary)
                }
                ForEach(presets) { preset in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(preset.name).bold()
                        Text(presetSummary(preset))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 16) {
                            Button("적용") { apply(preset) }
                                .disabled(isPreviewing)
                            Button("미리보기") {
                                ThemeStore.beginPackPreview(
                                    .savedPreset(preset,
                                                 themes: themes))
                            }
                            Button("편집") { editing = preset }
                                .disabled(isPreviewing)
                        }
                        .buttonStyle(.borderless)
                    }
                    .swipeActions(edge: .trailing,
                                  allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDeletePreset = preset
                        } label: {
                            Label("삭제", systemImage: "trash")
                        }
                        .disabled(isPreviewing)
                    }
                }
            }
            Section {
                Button {
                    snapshotName = String(localized: "내 프리셋")
                    showSnapshot = true
                } label: {
                    Label("현재 상태로 프리셋 만들기",
                          systemImage: "camera.on.rectangle")
                }
                .disabled(isPreviewing)
            } footer: {
                Text("현재 커뮤니티 목록과 마스터 테마, 사이트별 테마를 프리셋으로 저장합니다. 적용하면 마스터·사이트별 스킨이 바뀌고, 없는 사이트는 건너뜁니다.")
            }
        }
        .themedList()
        .navigationTitle("프리셋")
        .inlineTitleDisplayMode()
        .sheet(item: $editing) { preset in
            PresetEditorView(preset: preset) { saved in
                var list = presets
                if let index = list.firstIndex(
                    where: { $0.id == saved.id }) {
                    list[index] = saved
                } else {
                    list.append(saved)
                }
                save(list)
            }
        }
        .alert("현재 상태로 프리셋 만들기",
               isPresented: $showSnapshot) {
            TextField("프리셋 이름", text: $snapshotName)
            Button("저장") {
                let name = snapshotName.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                save(presets + [PresetStore.snapshotCurrent(
                    name: name.isEmpty
                        ? String(localized: "내 프리셋") : name,
                    communities: store.communities,
                    selectedID: selectedID,
                    overridesJSON: overridesJSON)])
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("현재 커뮤니티 목록과 마스터 테마, 사이트별 테마를 저장합니다.")
        }
        .alert("프리셋 적용", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("확인", role: .cancel) { resultMessage = nil }
        } message: {
            Text(LocalizedStringKey(resultMessage ?? ""))
        }
        .confirmationDialog(
            "프리셋을 삭제할까요?",
            isPresented: Binding(
                get: { pendingDeletePreset != nil },
                set: { if !$0 { pendingDeletePreset = nil } }),
            titleVisibility: .visible) {
            if let preset = pendingDeletePreset {
                Button("삭제", role: .destructive) {
                    save(presets.filter { $0.id != preset.id })
                    pendingDeletePreset = nil
                }
            }
            Button("취소", role: .cancel) {
                pendingDeletePreset = nil
            }
        } message: {
            if let preset = pendingDeletePreset {
                Text("\(preset.name) 프리셋을 삭제합니다. 테마와 사이트 설정은 삭제되지 않습니다.")
            }
        }
    }

    private func presetSummary(_ preset: Preset) -> String {
        var parts = [String(localized:
            "사이트 \(preset.sites.count)개")]
        if let masterID = preset.masterSkinID,
           let master = themes.first(where: { $0.id == masterID }) {
            parts.append(String(localized:
                "마스터 \(String(localized: String.LocalizationValue(master.name)))"))
        }
        if !preset.siteSkins.isEmpty {
            parts.append(String(localized:
                "사이트 스킨 \(preset.siteSkins.count)개"))
        }
        return parts.joined(separator: " · ")
    }

    private func save(_ list: [Preset]) {
        presetsJSON = PresetStore.encode(list)
    }

    private func apply(_ preset: Preset) {
        let themeIDs = Set(themes.map(\.id))
        let masterID = preset.masterSkinID.flatMap {
            themeIDs.contains($0) ? $0 : nil
        }
        let siteSkinIDs = preset.siteSkins.filter {
            themeIDs.contains($0.value)
        }
        let communityHosts = Set(store.communities.compactMap {
            ThemeStore.hostKey(for: $0.url)
        })
        var overrides = ThemeStore.overrides(from: overridesJSON)
        let skipped = PresetStore.apply(
            preset, masterSkinID: masterID,
            siteSkinIDs: siteSkinIDs,
            communityHosts: communityHosts,
            selectedID: &selectedID, overrides: &overrides)
        overridesJSON = ThemeStore.encodeOverrides(overrides)
        var message = String(localized:
            "프리셋을 적용했습니다: \(preset.name)")
        if !skipped.isEmpty {
            message += "\n" + String(localized:
                "없는 사이트는 건너뛰었습니다: \(skipped.joined(separator: ", "))")
        }
        let missingSkins = preset.referencedSkinIDs
            .subtracting(themeIDs)
        if !missingSkins.isEmpty {
            message += "\n" + String(localized:
                "없는 스킨 \(missingSkins.count)개는 적용하지 못했습니다.")
        }
        resultMessage = message
    }
}

// MARK: - Bundle editor

/// 설정 → 팩 · 번들 → 번들 에디터: compose a bundle v2
/// from a site pack, a skin pack, and presets (saved ones
/// and new drafts), then share it as a file or a link.
/// The picked packs can also be shared on their own.
struct BundleEditorView: View {
    @EnvironmentObject private var store: CommunityStore
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @AppStorage(PresetStore.key)
    private var presetsJSON = "[]"
    @State private var name = String(localized: "내 번들")
    @State private var includeSitePack = true
    @State private var includeSkinPack = true
    /// Community urls whose config is included; nil = all.
    @State private var selectedConfigURLs: Set<String>? = nil
    /// Skin ids picked by hand; nil = master + site skins.
    @State private var selectedSkinIDs: Set<String>? = nil
    @State private var includedPresetIDs: Set<String> = []
    @State private var draftPresets: [Preset] = []
    @State private var editingDraft: Preset?
    @State private var showNewPreset = false

    private var themes: [AppTheme] {
        ThemeStore.all(customJSON: customJSON)
    }

    private var configCommunities: [Community] {
        store.communities.filter { $0.siteConfig != nil }
    }

    private var savedPresets: [Preset] {
        PresetStore.presets(from: presetsJSON)
    }

    private var includedPresets: [Preset] {
        savedPresets.filter { includedPresetIDs.contains($0.id) }
            + draftPresets
    }

    private var defaultSkinIDs: Set<String> {
        var ids: Set<String> = [selectedID]
        ids.formUnion(ThemeStore.overrides(
            from: overridesJSON).values)
        return ids
    }

    private func skinPicked(_ theme: AppTheme) -> Bool {
        selectedSkinIDs?.contains(theme.id)
            ?? defaultSkinIDs.contains(theme.id)
    }

    /// Picked skins plus every skin an included preset
    /// references, so a preset never travels without its
    /// skins.
    private var effectiveSkinIDs: Set<String> {
        var ids = Set(themes.filter(skinPicked).map(\.id))
        for preset in includedPresets {
            ids.formUnion(preset.referencedSkinIDs)
        }
        return ids
    }

    private var sitePack: SitePack? {
        guard includeSitePack else { return nil }
        let configs = configCommunities
            .filter { selectedConfigURLs?.contains($0.url) ?? true }
            .compactMap(\.siteConfig)
        guard !configs.isEmpty else { return nil }
        return SitePack(kind: nil, version: nil,
                        name: name, configs: configs)
    }

    private var skinPack: SkinPack? {
        guard includeSkinPack || !includedPresets.isEmpty
        else { return nil }
        let skins = themes
            .filter { effectiveSkinIDs.contains($0.id) }
            .map(PackJSON.exportable)
        guard !skins.isEmpty else { return nil }
        return SkinPack(kind: nil, version: nil,
                        name: name, skins: skins)
    }

    private var bundle: CommuseBundle {
        CommuseBundle(
            name: name.trimmingCharacters(
                in: .whitespacesAndNewlines),
            sitePack: sitePack, skinPack: skinPack,
            presets: includedPresets)
    }

    var body: some View {
        Form {
            Section("번들 이름") {
                TextField("번들 이름", text: $name)
            }
            Section("사이트 팩") {
                Toggle("사이트 팩 포함", isOn: $includeSitePack)
                if includeSitePack {
                    if configCommunities.isEmpty {
                        Text("저장된 사이트 설정 없음")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(configCommunities) { community in
                        Toggle(isOn: Binding(
                            get: {
                                selectedConfigURLs?
                                    .contains(community.url) ?? true
                            },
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
                            VStack(alignment: .leading, spacing: 2) {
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
            Section {
                Toggle("스킨 팩 포함", isOn: $includeSkinPack)
                if includeSkinPack {
                    ForEach(themes) { theme in
                        Toggle(isOn: Binding(
                            get: { skinPicked(theme) },
                            set: { isOn in
                                var selected = selectedSkinIDs
                                    ?? defaultSkinIDs
                                if isOn {
                                    selected.insert(theme.id)
                                } else {
                                    selected.remove(theme.id)
                                }
                                selectedSkinIDs = selected
                            })) {
                            SkinRowLabel(skin: theme)
                        }
                    }
                }
            } header: {
                Text("스킨 팩")
            } footer: {
                Text("프리셋이 참조하는 스킨은 자동으로 포함됩니다.")
            }
            Section("프리셋") {
                ForEach(savedPresets) { preset in
                    Toggle(isOn: Binding(
                        get: {
                            includedPresetIDs.contains(preset.id)
                        },
                        set: { isOn in
                            if isOn {
                                includedPresetIDs.insert(preset.id)
                            } else {
                                includedPresetIDs.remove(preset.id)
                            }
                        })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name)
                            Text("사이트 \(preset.sites.count)개")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(draftPresets) { preset in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name)
                            Text("새 프리셋 · 사이트 \(preset.sites.count)개")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("편집") { editingDraft = preset }
                            .buttonStyle(.borderless)
                        Button(role: .destructive) {
                            draftPresets.removeAll {
                                $0.id == preset.id
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button {
                    showNewPreset = true
                } label: {
                    Label("새 프리셋 작성",
                          systemImage: "plus.circle")
                }
            }
            PackShareSection(
                file: PackFile(
                    fileName: PackJSON.fileName(
                        bundle.name, fallback: "bundle",
                        suffix: ".commuse-bundle.json"),
                    json: bundle.exportJSON),
                fileLabel: "번들 파일 내보내기 (.commuse-bundle.json)",
                linkLabel: "번들 링크 공유",
                link: PackDeepLink.makeURL(
                    host: "bundle", json: bundle.exportJSON,
                    hasScript: bundle.hasScriptConfig),
                hasScript: bundle.hasScriptConfig,
                disabled: bundle.isEmpty)
            if let pack = sitePack {
                Section("사이트 팩만 공유") {
                    let standalone = SitePack(
                        name: pack.name, configs: pack.configs)
                    ShareLink(item: PackFile(
                        fileName: PackJSON.fileName(
                            pack.name, fallback: "site-pack",
                            suffix: ".commuse-sitepack.json"),
                        json: standalone.exportJSON),
                        preview: SharePreview(PackJSON.fileName(
                            pack.name, fallback: "site-pack",
                            suffix: ".commuse-sitepack.json"))) {
                        Label("사이트 팩 파일 내보내기 (.commuse-sitepack.json)",
                              systemImage: "square.and.arrow.up")
                    }
                    if let link = PackDeepLink.makeURL(
                        host: "sitepack",
                        json: standalone.exportJSON,
                        hasScript: standalone.hasScript) {
                        ShareLink(item: link.absoluteString) {
                            Label("사이트 팩 링크 공유",
                                  systemImage: "link")
                        }
                    }
                }
            }
            if let pack = skinPack {
                Section("스킨 팩만 공유") {
                    let standalone = SkinPack(
                        name: pack.name, skins: pack.skins)
                    ShareLink(item: PackFile(
                        fileName: PackJSON.fileName(
                            pack.name, fallback: "skin-pack",
                            suffix: ".commuse-skinpack.json"),
                        json: standalone.exportJSON),
                        preview: SharePreview(PackJSON.fileName(
                            pack.name, fallback: "skin-pack",
                            suffix: ".commuse-skinpack.json"))) {
                        Label("스킨 팩 파일 내보내기 (.commuse-skinpack.json)",
                              systemImage: "square.and.arrow.up")
                    }
                    if let link = PackDeepLink.makeURL(
                        host: "skinpack",
                        json: standalone.exportJSON,
                        hasScript: false) {
                        ShareLink(item: link.absoluteString) {
                            Label("스킨 팩 링크 공유",
                                  systemImage: "link")
                        }
                    }
                }
            }
        }
        .navigationTitle("번들 에디터")
        .inlineTitleDisplayMode()
        .sheet(isPresented: $showNewPreset) {
            PresetEditorView(
                preset: Preset(name: String(localized: "새 프리셋"))
            ) { draft in
                draftPresets.append(draft)
            }
        }
        .sheet(item: $editingDraft) { preset in
            PresetEditorView(preset: preset) { saved in
                if let index = draftPresets.firstIndex(
                    where: { $0.id == saved.id }) {
                    draftPresets[index] = saved
                }
            }
        }
    }
}

// MARK: - Import summary

/// Import summary for a package, presented when the
/// preview mode ends. Each part can be left out; site
/// configs dry-run against the live site first and only
/// apply when the preview finds boards, same gate as a
/// single-config import. Skins a saved/applied preset
/// references are stored with it even when their own
/// toggle is off.
struct PackImportView: View {
    let package: ImportPackage
    /// Re-enter preview mode with an option index.
    var onPreview: (Int) -> Void = { _ in }
    @EnvironmentObject private var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeStore.selectedKey)
    private var selectedID = "system"
    @AppStorage(ThemeStore.customKey)
    private var customJSON = "[]"
    @AppStorage(ThemeStore.siteOverridesKey)
    private var overridesJSON = "{}"
    @AppStorage(PresetStore.key)
    private var presetsJSON = "[]"
    @State private var excludedSkinIDs: Set<String> = []
    @State private var excludedConfigIDs: Set<String> = []
    @State private var savePresetIDs: Set<String>
    /// Preset id to apply now; "" = none. Defaults to the
    /// first preset that carries skins (a v1 bundle's
    /// master/site themes keep applying as before).
    @State private var applyPresetID: String
    /// Skin id to make master when there are no presets;
    /// "" = none. Defaults to the first skin.
    @State private var applyMasterSkinID: String
    @State private var previewOptionIndex: Int
    @State private var previews: [String: SiteConfigPreview] = [:]
    @State private var previewsDone = false
    @State private var resultMessage: String?

    init(package: ImportPackage,
         previewOptionIndex: Int? = nil,
         onPreview: @escaping (Int) -> Void = { _ in }) {
        self.package = package
        self.onPreview = onPreview
        let optionCount = package.previewOptions.count
        let initialOption = previewOptionIndex.map {
            min(max($0, 0), max(optionCount - 1, 0))
        }
        _previewOptionIndex = State(
            initialValue: initialOption ?? 0)
        _savePresetIDs = State(
            initialValue: Set(package.bundle.presets.map(\.id)))
        // Preselect exactly what was previewed; with no
        // preview context, apply nothing by default rather
        // than silently applying the first preset/skin.
        _applyPresetID = State(initialValue: {
            guard let initialOption,
                  package.bundle.presets.indices
                      .contains(initialOption)
            else { return "" }
            return package.bundle.presets[initialOption].id
        }())
        _applyMasterSkinID = State(initialValue: {
            guard package.bundle.presets.isEmpty,
                  let initialOption,
                  package.bundle.skins.indices
                      .contains(initialOption)
            else { return "" }
            return package.bundle.skins[initialOption].id
        }())
    }

    private var bundle: CommuseBundle { package.bundle }

    private var selectedConfigs: [SiteConfig] {
        bundle.configs.filter {
            !excludedConfigIDs.contains($0.id)
                && (previews[$0.id]?.boardCount ?? 0) > 0
        }
    }

    private var keptSkins: [AppTheme] {
        bundle.skins.filter { !excludedSkinIDs.contains($0.id) }
    }

    private var canApply: Bool {
        (bundle.configs.isEmpty || previewsDone)
            && (!selectedConfigs.isEmpty || !keptSkins.isEmpty
                || !savePresetIDs.isEmpty
                || !applyPresetID.isEmpty
                || !applyMasterSkinID.isEmpty)
    }

    /// Skins a saved/applied preset references: stored
    /// with the preset even when their toggle is off.
    private var forcedSkinIDs: Set<String> {
        var ids: Set<String> = []
        for preset in bundle.presets
        where savePresetIDs.contains(preset.id)
            || preset.id == applyPresetID {
            ids.formUnion(preset.referencedSkinIDs)
        }
        return ids
    }

    private var replacementNotes: [String] {
        var notes: [String] = []
        let replacing = bundle.configs.filter { config in
            !excludedConfigIDs.contains(config.id)
                && store.communities.contains {
                    URL(string: $0.url)?.host
                        == URL(string: config.baseURL)?.host
                        && $0.siteConfig != nil
                }
        }
        if !replacing.isEmpty {
            notes.append(String(localized:
                "기존 사이트 설정 \(replacing.count)개를 교체합니다."))
        }
        if !applyMasterSkinID.isEmpty {
            notes.append(String(localized:
                "현재 마스터 테마를 교체합니다."))
        }
        if let preset = bundle.presets.first(
            where: { $0.id == applyPresetID }) {
            if preset.masterSkinID != nil {
                notes.append(String(localized:
                    "현재 마스터 테마를 교체합니다."))
            }
            let overrides = ThemeStore.overrides(
                from: overridesJSON)
            let cleared = preset.sites.filter {
                preset.siteSkins[$0] == nil
                    && overrides[$0] != nil
            }.count
            if cleared > 0 {
                notes.append(String(localized:
                    "사이트별 테마 지정 \(cleared)개를 해제합니다."))
            }
        }
        return notes
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(bundle.name).bold()
                    Text(packageSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(replacementNotes, id: \.self) { note in
                        Label(note,
                              systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if !bundle.configs.isEmpty && !previewsDone {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("사이트 설정 확인 중… 확인이 끝나면 적용할 수 있습니다.")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(LocalizedStringKey(package.title))
                }
                if !bundle.configs.isEmpty {
                    Section {
                        ForEach(bundle.configs) { config in
                            configRow(config)
                        }
                    } header: {
                        Text("사이트 설정")
                    } footer: {
                        Text("실제 사이트 미리보기에서 게시판을 찾은 설정만 적용됩니다.")
                    }
                }
                if !bundle.skins.isEmpty {
                    Section {
                        ForEach(bundle.skins) { skin in
                            Toggle(isOn: Binding(
                                get: {
                                    !excludedSkinIDs
                                        .contains(skin.id)
                                },
                                set: { isOn in
                                    if isOn {
                                        excludedSkinIDs
                                            .remove(skin.id)
                                    } else {
                                        excludedSkinIDs
                                            .insert(skin.id)
                                    }
                                })) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    SkinRowLabel(skin: skin)
                                    if excludedSkinIDs
                                        .contains(skin.id),
                                       forcedSkinIDs
                                        .contains(skin.id) {
                                        Text("프리셋 때문에 함께 저장됩니다.")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                        if bundle.presets.isEmpty {
                            Picker("마스터로 적용",
                                   selection: $applyMasterSkinID) {
                                Text("적용 안 함").tag("")
                                ForEach(keptSkins) { skin in
                                    Text(LocalizedStringKey(
                                        skin.name))
                                        .tag(skin.id)
                                }
                            }
                            .themedPickerStyle()
                        }
                    } header: {
                        Text("스킨(테마)")
                    } footer: {
                        Text("켜진 스킨을 보관합니다.")
                    }
                }
                if !bundle.presets.isEmpty {
                    Section {
                        ForEach(bundle.presets) { preset in
                            Toggle(isOn: Binding(
                                get: {
                                    savePresetIDs
                                        .contains(preset.id)
                                },
                                set: { isOn in
                                    if isOn {
                                        savePresetIDs
                                            .insert(preset.id)
                                    } else {
                                        savePresetIDs
                                            .remove(preset.id)
                                    }
                                })) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(preset.name)
                                    Text(presetSummary(preset))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Picker("지금 적용할 프리셋",
                               selection: $applyPresetID) {
                            Text("적용 안 함").tag("")
                            ForEach(bundle.presets.filter {
                                savePresetIDs.contains($0.id)
                            }) { preset in
                                Text(preset.name).tag(preset.id)
                            }
                        }
                        .themedPickerStyle()
                    } header: {
                        Text("프리셋")
                    } footer: {
                        Text("켜진 프리셋을 저장합니다. 프리셋이 참조하는 스킨은 함께 저장되고, 없는 사이트는 적용에서 건너뜁니다.")
                    }
                }
                Section {
                    if package.previewOptions.count > 1 {
                        Picker(bundle.presets.isEmpty
                               ? LocalizedStringKey("미리보기 스킨")
                               : LocalizedStringKey("미리보기 프리셋"),
                               selection: $previewOptionIndex) {
                            ForEach(Array(package.previewOptions
                                .enumerated()), id: \.offset) {
                                index, option in
                                Text(LocalizedStringKey(
                                    option.label)).tag(index)
                            }
                        }
                        .themedPickerStyle()
                    }
                    Button {
                        dismiss()
                        onPreview(previewOptionIndex)
                    } label: {
                        Label("미리보기", systemImage: "eye")
                    }
                    Button { apply() } label: {
                        Text("선택 항목 적용")
                            .frame(maxWidth: .infinity)
                    }
                    .themedProminentButtonStyle()
                    .controlSize(.large)
                    .disabled(!canApply)
                }
            }
            .navigationTitle(LocalizedStringKey(package.title))
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
            }
            .task { await runPreviews() }
            .onChange(of: excludedSkinIDs) { _, excluded in
                if excluded.contains(applyMasterSkinID) {
                    applyMasterSkinID = ""
                }
            }
            .onChange(of: savePresetIDs) { _, saved in
                if !applyPresetID.isEmpty,
                   !saved.contains(applyPresetID) {
                    applyPresetID = ""
                }
            }
            .alert("가져오기 완료", isPresented: Binding(
                get: { resultMessage != nil },
                set: { if !$0 { resultMessage = nil } }
            )) {
                Button("확인", role: .cancel) {
                    resultMessage = nil
                    dismiss()
                }
            } message: {
                Text(LocalizedStringKey(resultMessage ?? ""))
            }
        }
    }

    private var packageSummary: String {
        var parts: [String] = []
        if !bundle.configs.isEmpty {
            parts.append(String(localized:
                "사이트 설정 \(bundle.configs.count)개"))
        }
        if !bundle.skins.isEmpty {
            parts.append(String(localized:
                "스킨 \(bundle.skins.count)개"))
        }
        if !bundle.presets.isEmpty {
            parts.append(String(localized:
                "프리셋 \(bundle.presets.count)개"))
        }
        return parts.joined(separator: " · ")
    }

    private func presetSummary(_ preset: Preset) -> String {
        var parts = [String(localized:
            "사이트 \(preset.sites.count)개")]
        if let master = bundle.skin(id: preset.masterSkinID) {
            parts.append(String(localized:
                "마스터 \(String(localized: String.LocalizationValue(master.name)))"))
        }
        if !preset.siteSkins.isEmpty {
            parts.append(String(localized:
                "사이트 스킨 \(preset.siteSkins.count)개"))
        }
        return parts.joined(separator: " · ")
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
                Text(LocalizedStringKey(configTargetNote(config)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if config.hasScript {
                    Label("스크립트 포함 (v2)",
                          systemImage: "scroll")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
                if !config.validationProblems.isEmpty {
                    Text(config.validationProblems
                        .joined(separator: "\n"))
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let preview {
                    if usable {
                        Text("게시판 \(preview.boardCount)개 · 샘플 글 \(preview.samplePosts.count)개")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(LocalizedStringKey(preview.error
                             ?? String(localized:
                                "게시판을 찾지 못했습니다")))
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

    private func configTargetNote(_ config: SiteConfig) -> String {
        let host = URL(string: config.baseURL)?.host
        if let existing = store.communities.first(where: {
            URL(string: $0.url)?.host == host
        }) {
            return existing.siteConfig == nil
                ? String(localized: "기존 사이트에 적용됩니다.")
                : String(localized: "기존 설정을 교체합니다.")
        }
        return String(localized: "새 사이트로 추가됩니다.")
    }

    private func runPreviews() async {
        for config in bundle.configs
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
        let appliedConfigCount = selectedConfigs.count
        let excludedConfigCount = bundle.configs.count
            - appliedConfigCount
        let excludedSkinCount = bundle.skins.filter {
            excludedSkinIDs.contains($0.id)
                && !forcedSkinIDs.contains($0.id)
        }.count
        let excludedPresetCount = bundle.presets.count
            - savePresetIDs.count
        // Configs first: applying one can add its community,
        // which a preset site then matches instead of being
        // skipped.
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

        // Save skins, remapping ids that collide with
        // different themes. A skin identical to an existing
        // one (built-in included) is reused, not duplicated.
        var custom = ThemeStore.customThemes(from: customJSON)
        var idMap: [String: String] = [:]
        func saveSkin(_ skin: AppTheme) -> String {
            if let mapped = idMap[skin.id] { return mapped }
            var normalized = skin
            normalized.isBuiltIn = false
            if let builtIn = ThemeStore.builtIns.first(
                where: { $0.id == skin.id }) {
                var builtInNormalized = builtIn
                builtInNormalized.isBuiltIn = false
                if builtInNormalized == normalized {
                    idMap[skin.id] = builtIn.id
                    return builtIn.id
                }
            }
            if let existing = custom.first(
                where: { $0 == normalized }) {
                idMap[skin.id] = existing.id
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
            idMap[skin.id] = imported.id
            return imported.id
        }
        /// Resolve a preset skin reference to a saved id:
        /// pack skins are saved (even if their toggle was
        /// off), built-ins keep their id.
        func resolveSkinID(_ id: String?) -> String? {
            guard let id else { return nil }
            if let skin = bundle.skins.first(
                where: { $0.id == id }) {
                return saveSkin(skin)
            }
            return ThemeStore.builtIns.contains { $0.id == id }
                ? id : nil
        }
        for skin in keptSkins {
            _ = saveSkin(skin)
        }
        if bundle.presets.isEmpty,
           let masterID = resolveSkinID(
               applyMasterSkinID.isEmpty
                   ? nil : applyMasterSkinID) {
            selectedID = masterID
        }

        // Save presets with remapped skin ids; an identical
        // saved preset is not duplicated.
        var savedPresets = PresetStore.presets(from: presetsJSON)
        for preset in bundle.presets
        where savePresetIDs.contains(preset.id) {
            var remapped = preset
            remapped.masterSkinID = resolveSkinID(
                preset.masterSkinID)
            remapped.siteSkins = preset.siteSkins.compactMapValues {
                resolveSkinID($0)
            }
            if savedPresets.contains(where: {
                $0.name == remapped.name
                    && $0.sites == remapped.sites
                    && $0.masterSkinID == remapped.masterSkinID
                    && $0.siteSkins == remapped.siteSkins
            }) {
                continue
            }
            if savedPresets.contains(
                where: { $0.id == remapped.id }) {
                remapped.id = UUID().uuidString
            }
            savedPresets.append(remapped)
        }
        presetsJSON = PresetStore.encode(savedPresets)

        // Apply the chosen preset, skipping sites with no
        // community (reported below).
        var skipped: [String] = []
        if let preset = bundle.presets.first(
            where: { $0.id == applyPresetID }) {
            let communityHosts = Set(store.communities
                .compactMap { ThemeStore.hostKey(for: $0.url) })
            var overrides = ThemeStore.overrides(
                from: overridesJSON)
            skipped = PresetStore.apply(
                preset,
                masterSkinID: resolveSkinID(preset.masterSkinID),
                siteSkinIDs: preset.siteSkins
                    .compactMapValues { resolveSkinID($0) },
                communityHosts: communityHosts,
                selectedID: &selectedID,
                overrides: &overrides)
            overridesJSON = ThemeStore.encodeOverrides(overrides)
        }
        customJSON = ThemeStore.encode(custom)
        ThemeStore.endPreview()
        var lines = [String(localized:
            "사이트 설정 \(appliedConfigCount)개 적용 · 스킨 \(idMap.count)개 저장 · 프리셋 \(savePresetIDs.count)개 저장")]
        if !applyPresetID.isEmpty {
            lines.append(String(localized:
                "선택한 프리셋을 지금 적용했습니다."))
        } else if !applyMasterSkinID.isEmpty {
            lines.append(String(localized:
                "선택한 스킨을 지금 적용했습니다."))
        }
        let excluded = excludedConfigCount + excludedSkinCount
            + excludedPresetCount
        if excluded > 0 {
            lines.append(String(localized:
                "제외한 항목 \(excluded)개는 가져오지 않았습니다."))
        }
        if !skipped.isEmpty {
            lines.append(String(localized:
                "없는 사이트는 건너뛰었습니다: \(skipped.joined(separator: ", "))"))
        }
        resultMessage = lines.joined(separator: "\n")
    }
}
