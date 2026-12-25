import SwiftUI
import CoreText
import UniformTypeIdentifiers

/// One font face the user imported from a file. The file
/// itself lives in Application Support (see
/// CustomFontStore); this record is the metadata the
/// picker and theme export need. `name` is the PostScript
/// name themes reference in `fontName` fields.
struct ImportedFont: Codable, Identifiable, Equatable {
    var name: String
    var familyName: String
    var displayName: String
    var fileName: String
    var id: String { name }
}

/// A font embedded in a theme file. File channel only:
/// deep links strip `dataBase64` (32 KB cap) and keep the
/// reference, so a recipient without the font falls back
/// to the theme's font design with a warning in the
/// import summary. On save the data moves into the font
/// library and the stored theme keeps only the metadata.
struct ThemeEmbeddedFont: Codable, Equatable {
    /// PostScript name referenced by fontName fields.
    var name: String
    var familyName: String?
    var displayName: String?
    /// Original file name (extension decides the format).
    var fileName: String
    var dataBase64: String?
}

/// Custom font support: system font names plus user
/// imported font files (.ttf/.otf/.ttc), registered for
/// this process with Core Text and persisted in
/// Application Support so they survive relaunch. Themes
/// reference fonts by PostScript (or family) name; a name
/// that is not available falls back to the theme's font
/// design instead of failing.
enum CustomFontStore {
    static let maxImportBytes = 8 * 1024 * 1024
    static let maxEmbeddedBytes = 2 * 1024 * 1024
    static let maxEmbeddedTotalBytes = 4 * 1024 * 1024
    static let maxEmbeddedCount = 4
    static let supportedExtensions: Set<String> = [
        "ttf", "otf", "ttc",
    ]
    static var contentTypes: [UTType] {
        [.font]
    }

    private static var directory: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(
            "Commuse/Fonts", isDirectory: true)
    }
    private static var metadataURL: URL {
        directory.appendingPathComponent("fonts.json")
    }

    private static var cachedAvailable: [ImportedFont]?
    private static var cachedAvailableNames: Set<String>?
    private static var registeredFiles: Set<String> = []
    private static var isEnumerating = false

    // MARK: Library

    static func importedFonts() -> [ImportedFont] {
        guard let data = try? Data(contentsOf: metadataURL),
              let fonts = try? JSONDecoder().decode(
                  [ImportedFont].self, from: data)
        else { return [] }
        return fonts.sorted {
            $0.displayName.localizedStandardCompare(
                $1.displayName) == .orderedAscending
        }
    }

    private static func saveMetadata(
        _ fonts: [ImportedFont]) {
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(fonts) {
            try? data.write(to: metadataURL, options: .atomic)
        }
        cachedAvailable = nil
        cachedAvailableNames = nil
    }

    /// Register every imported font file. Called at launch
    /// and after imports; already-registered files are
    /// skipped (Core Text errors on duplicates).
    static func registerAll() {
        for font in importedFonts() {
            register(fileName: font.fileName)
        }
    }

    @discardableResult
    private static func register(fileName: String) -> Bool {
        guard !registeredFiles.contains(fileName) else {
            return true
        }
        let url = directory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(
            atPath: url.path) else { return false }
        var error: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterFontsForURL(
            url as CFURL, .process, &error)
        // 105 = already registered in this process (e.g.
        // first seen as a theme preview's embedded font).
        let alreadyRegistered = error.map {
            CFErrorGetCode($0.takeUnretainedValue()) == 105
        } ?? false
        if ok || alreadyRegistered {
            registeredFiles.insert(fileName)
            cachedAvailable = nil
            cachedAvailableNames = nil
            return true
        }
        return false
    }


    /// Import a user-picked font file: copy it into the
    /// library, register it, and record every face it
    /// contains. Throws a localized message on failure.
    @discardableResult
    static func importFont(from url: URL) throws
        -> [ImportedFont] {
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            throw FontImportError.unsupported
        }
        let data = try Data(contentsOf: url)
        return try install(data: data,
                           fileName: url.lastPathComponent)
    }

    /// Install font data (file import or a theme's
    /// embedded font) into the library.
    @discardableResult
    static func install(data: Data, fileName: String) throws
        -> [ImportedFont] {
        let ext = (fileName as NSString)
            .pathExtension.lowercased()
        guard supportedExtensions.contains(ext),
              hasFontMagic(data) else {
            throw FontImportError.unsupported
        }
        guard data.count <= maxImportBytes else {
            throw FontImportError.tooLarge
        }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        // Validate from a temporary file first, then move
        // into a content-addressed name. A corrupt re-import
        // can never overwrite the library font it replaces.
        let safeName = sanitizedFileName(fileName)
        let stem = (safeName as NSString)
            .deletingPathExtension
        var hash: UInt64 = 14695981039346656037
        for byte in data {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        let storedName = "\(stem)-\(data.count)-"
            + String(hash, radix: 16) + ".\(ext)"
        let destination = directory
            .appendingPathComponent(storedName)
        let temporary = directory.appendingPathComponent(
            ".import-\(UUID().uuidString).\(ext)")
        defer {
            try? FileManager.default.removeItem(
                at: temporary)
        }
        try data.write(to: temporary, options: .atomic)
        let faces = faces(in: temporary,
                          fileName: storedName)
        guard !faces.isEmpty else {
            throw FontImportError.unreadable
        }
        let alreadyStored = FileManager.default.fileExists(
            atPath: destination.path)
        if !alreadyStored {
            try FileManager.default.moveItem(
                at: temporary, to: destination)
        }
        guard register(fileName: storedName) else {
            if !alreadyStored,
               !importedFonts().contains(where: {
                   $0.fileName == storedName
               }) {
                try? FileManager.default.removeItem(
                    at: destination)
            }
            throw FontImportError.registrationFailed
        }
        var fonts = importedFonts()
        let replacedFiles = Set(fonts.filter { old in
            faces.contains { $0.name == old.name }
        }.map(\.fileName))
        for face in faces {
            fonts.removeAll { $0.name == face.name }
            fonts.append(face)
        }
        saveMetadata(fonts)
        // Clean files no face references after replacement.
        for file in replacedFiles
        where !fonts.contains(where: {
            $0.fileName == file
        }) {
            try? FileManager.default.removeItem(
                at: directory.appendingPathComponent(file))
            registeredFiles.remove(file)
        }
        return faces
    }

    static func remove(_ font: ImportedFont) {
        var fonts = importedFonts()
        fonts.removeAll { $0.name == font.name }
        saveMetadata(fonts)
        // The file goes only when no other face uses it.
        // A face registered in this process stays usable
        // until relaunch; that is harmless.
        if !fonts.contains(where: {
            $0.fileName == font.fileName
        }) {
            try? FileManager.default.removeItem(
                at: directory.appendingPathComponent(
                    font.fileName))
            registeredFiles.remove(font.fileName)
        }
    }

    /// Faces inside a font file, from its descriptors.
    private static func faces(in url: URL,
                              fileName: String)
        -> [ImportedFont] {
        guard let descriptors =
            CTFontManagerCreateFontDescriptorsFromURL(
                url as CFURL) as? [CTFontDescriptor]
        else { return [] }
        var seen: Set<String> = []
        return descriptors.compactMap { descriptor in
            guard let name = CTFontDescriptorCopyAttribute(
                    descriptor, kCTFontNameAttribute)
                    as? String,
                  seen.insert(name).inserted
            else { return nil }
            let family = CTFontDescriptorCopyAttribute(
                descriptor, kCTFontFamilyNameAttribute)
                as? String ?? name
            let display = CTFontDescriptorCopyAttribute(
                descriptor, kCTFontDisplayNameAttribute)
                as? String ?? name
            return ImportedFont(name: name,
                                familyName: family,
                                displayName: display,
                                fileName: fileName)
        }
    }

    private static func sanitizedFileName(
        _ fileName: String) -> String {
        let cleaned = fileName.components(
            separatedBy: CharacterSet(
                charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "font.ttf" : cleaned
    }

    /// TTF (00 01 00 00 / true), OTF (OTTO), TTC (ttcf).
    static func hasFontMagic(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let head = [UInt8](data.prefix(4))
        return head == [0x00, 0x01, 0x00, 0x00]
            || head == Array("OTTO".utf8)
            || head == Array("ttcf".utf8)
            || head == Array("true".utf8)
    }

    // MARK: Availability and resolution

    /// Every usable face: imported first, then system
    /// families (one representative face per family).
    static func availableFonts() -> [ImportedFont] {
        if let cachedAvailable { return cachedAvailable }
        guard !isEnumerating else { return importedFonts() }
        isEnumerating = true
        defer { isEnumerating = false }
        registerAll()
        var result = importedFonts()
        var seen = Set(result.map(\.name))
        var seenFamilies = Set(result.map(\.familyName))
        let collection =
            CTFontCollectionCreateFromAvailableFonts(nil)
        let descriptors = CTFontCollectionCreateMatchingFontDescriptors(
            collection) as? [CTFontDescriptor] ?? []
        for descriptor in descriptors {
            guard let name = CTFontDescriptorCopyAttribute(
                    descriptor, kCTFontNameAttribute)
                    as? String,
                  let family = CTFontDescriptorCopyAttribute(
                    descriptor, kCTFontFamilyNameAttribute)
                    as? String,
                  !seen.contains(name),
                  !seenFamilies.contains(family)
            else { continue }
            seen.insert(name)
            seenFamilies.insert(family)
            result.append(ImportedFont(
                name: name, familyName: family,
                displayName: family, fileName: ""))
        }
        result.sort {
            $0.displayName.localizedStandardCompare(
                $1.displayName) == .orderedAscending
        }
        cachedAvailable = result
        cachedAvailableNames = nil
        return result
    }

    private static var availableNames: Set<String> {
        if let cachedAvailableNames {
            return cachedAvailableNames
        }
        let names = Set(availableFonts().flatMap {
            [$0.name.lowercased(),
             $0.familyName.lowercased()]
        })
        cachedAvailableNames = names
        return names
    }

    /// A theme fontName is usable when it names an
    /// imported or system face/family. Comparison is
    /// case-insensitive; the stored spelling is kept.
    static func isAvailable(_ name: String?) -> Bool {
        guard let name = cleanedName(name) else { return false }
        return availableNames.contains(name.lowercased())
    }

    static func cleanedName(_ name: String?) -> String? {
        guard let name else { return nil }
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 100,
              trimmed.rangeOfCharacter(
                  from: CharacterSet(charactersIn: "<>\"'\\;{}"))
                  == nil
        else { return nil }
        return trimmed
    }

    /// SwiftUI font for a theme fontName at a text style,
    /// scaled with Dynamic Type. Nil when the name is
    /// missing/unavailable, so callers fall back to the
    /// theme's font design.
    static func font(name: String?,
                     textStyle: Font.TextStyle,
                     sizeOffset: Double? = nil,
                     weight: Font.Weight = .regular)
        -> Font? {
        guard let name = cleanedName(name),
              isAvailable(name) else { return nil }
        let base = AppTheme.baseSize(textStyle)
        let size = max(8, base + CGFloat(sizeOffset ?? 0))
        return .custom(name, size: size,
                       relativeTo: textStyle)
            .weight(weight)
    }

    /// CSS for the reader web view: a font-family stack
    /// plus, for imported/embedded fonts, the font data
    /// itself. The data is required, not an optimization:
    /// WKWebView renders in a separate WebContent process,
    /// so a font registered with Core Text in the app
    /// process (imported files, theme preview fonts) is
    /// invisible to the page by name alone. The web view
    /// hands the bytes to the FontFace API, which needs
    /// no MIME/format negotiation and is not a network
    /// fetch a page CSP can block. System fonts need no
    /// data — WebContent sees them — but CSS matches
    /// family names, so a PostScript name
    /// (HanjiBrushMuse-Regular, AppleSDGothicNeo-Bold) is
    /// resolved to its family and both spellings go in
    /// the stack.
    struct ReaderFontCSS {
        var family: String
        /// Family the face registers under, and its data
        /// as base64 for the FontFace script. Nil for
        /// system/missing fonts.
        var faceFamily: String?
        var faceDataBase64: String?
    }

    private static var readerFaceCache: [String: String] = [:]

    private static func matches(_ candidate: String?,
                                _ name: String) -> Bool {
        candidate?.caseInsensitiveCompare(name)
            == .orderedSame
    }

    private static func familyStack(family: String,
                                    name: String) -> String {
        var parts = ["\"\(family)\""]
        if family.caseInsensitiveCompare(name)
            != .orderedSame {
            parts.append("\"\(name)\"")
        }
        parts += ["-apple-system",
                  "\"Apple SD Gothic Neo\"", "sans-serif"]
        return parts.joined(separator: ",")
    }

    /// Base64 font data for the FontFace script, cached
    /// so defaults-change reapplies do not re-encode
    /// megabytes. One face at normal weight/style:
    /// bold/italic in the page synthesize from it. A TTC
    /// travels whole; the FontFace API cannot pick a
    /// face inside a collection, so the first face
    /// renders.
    private static func faceDataBase64(
        data: Data, cacheKey: String) -> String {
        if let cached = readerFaceCache[cacheKey] {
            return cached
        }
        let base64 = data.base64EncodedString()
        if readerFaceCache.count >= 4 {
            readerFaceCache.removeAll()
        }
        readerFaceCache[cacheKey] = base64
        return base64
    }

    /// Family name for a system face, or nil when the
    /// name matches no installed face/family (Core Text
    /// silently substitutes a fallback, so compare).
    private static func systemFamily(
        for name: String) -> String? {
        let font = CTFontCreateWithName(
            name as CFString, 12, nil)
        let postScript = CTFontCopyPostScriptName(font)
            as String
        let family = CTFontCopyFamilyName(font) as String
        guard matches(postScript, name)
                || matches(family, name)
        else { return nil }
        return cleanedName(family)
    }

    static func readerCSS(
        name: String?,
        embedded: [ThemeEmbeddedFont]? = nil)
        -> ReaderFontCSS? {
        guard let name = cleanedName(name) else {
            return nil
        }
        // Theme preview: the font travels in the theme
        // file and is not in the library yet.
        if let font = embedded?.first(where: {
                matches($0.name, name)
                    || matches($0.familyName, name)
            }),
           let base64 = font.dataBase64,
           let data = Data(base64Encoded: base64),
           data.count <= maxEmbeddedBytes,
           hasFontMagic(data) {
            let family = cleanedName(font.familyName)
                ?? cleanedName(font.name) ?? name
            return ReaderFontCSS(
                family: familyStack(family: family,
                                    name: name),
                faceFamily: family,
                faceDataBase64: faceDataBase64(
                    data: data,
                    cacheKey: "embedded:\(font.name):"
                        + "\(data.count):\(data.hashValue)"))
        }
        // Imported library font.
        if let font = importedFonts().first(where: {
                matches($0.name, name)
                    || matches($0.familyName, name)
            }) {
            let url = directory.appendingPathComponent(
                font.fileName)
            if let data = try? Data(contentsOf: url),
               data.count <= maxImportBytes,
               hasFontMagic(data) {
                let family = cleanedName(font.familyName)
                    ?? name
                let modified = (try? FileManager.default
                    .attributesOfItem(atPath: url.path)[
                        .modificationDate] as? Date)?
                    .timeIntervalSince1970 ?? 0
                return ReaderFontCSS(
                    family: familyStack(family: family,
                                        name: name),
                    faceFamily: family,
                    faceDataBase64: faceDataBase64(
                        data: data,
                        cacheKey: "library:\(font.fileName):"
                            + "\(data.count):\(modified)"))
            }
        }
        // System font, or a name this device lacks: the
        // stack falls back and the page stays readable.
        let family = systemFamily(for: name) ?? name
        return ReaderFontCSS(
            family: familyStack(family: family, name: name),
            faceFamily: nil, faceDataBase64: nil)
    }

    // MARK: Embedded theme fonts

    /// Register a theme's embedded fonts for preview
    /// without persisting them. Saving the theme installs
    /// them into the library (see ThemeStore.encode).
    static func registerEmbedded(
        _ fonts: [ThemeEmbeddedFont]?) {
        guard let fonts else { return }
        for font in fonts {
            guard let base64 = font.dataBase64,
                  let data = Data(base64Encoded: base64),
                  data.count <= maxEmbeddedBytes,
                  hasFontMagic(data) else { continue }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "commuse-preview-"
                    + sanitizedFileName(font.fileName))
            try? data.write(to: url, options: .atomic)
            var error: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(
                url as CFURL, .process, &error)
            cachedAvailable = nil
            cachedAvailableNames = nil
        }
    }

    /// Move embedded font data into the library and return
    /// metadata-only copies for storage.
    static func installEmbedded(
        _ fonts: [ThemeEmbeddedFont]?)
        -> [ThemeEmbeddedFont]? {
        guard let fonts, !fonts.isEmpty else { return fonts }
        return fonts.map { font in
            var font = font
            if let base64 = font.dataBase64,
               let data = Data(base64Encoded: base64) {
                _ = try? install(data: data,
                                 fileName: font.fileName)
                font.dataBase64 = nil
            }
            return font
        }
    }

    /// Re-embed library fonts a theme references, for
    /// file export. Fonts that are system faces or over
    /// the embedded caps stay references only.
    static func withEmbeddedData(
        _ theme: AppTheme) -> AppTheme {
        var theme = theme
        let referenced = theme.referencedFontNames
        guard !referenced.isEmpty else { return theme }
        var embedded = theme.fonts ?? []
        var total = embedded.reduce(0) { sum, font in
            let count = font.dataBase64.flatMap {
                Data(base64Encoded: $0)?.count
            } ?? 0
            return sum + count
        }
        for font in importedFonts()
        where referenced.contains(where: {
            $0.caseInsensitiveCompare(font.name)
                == .orderedSame
                || $0.caseInsensitiveCompare(font.familyName)
                    == .orderedSame
        }) {
            if embedded.contains(where: {
                $0.name.caseInsensitiveCompare(font.name)
                    == .orderedSame
                    && $0.dataBase64 != nil
            }) { continue }
            let url = directory.appendingPathComponent(
                font.fileName)
            guard let data = try? Data(contentsOf: url),
                  data.count <= maxEmbeddedBytes,
                  total + data.count
                      <= maxEmbeddedTotalBytes,
                  embedded.count < maxEmbeddedCount
            else { continue }
            total += data.count
            embedded.removeAll {
                $0.name.caseInsensitiveCompare(font.name)
                    == .orderedSame
            }
            embedded.append(ThemeEmbeddedFont(
                name: font.name,
                familyName: font.familyName,
                displayName: font.displayName,
                fileName: font.fileName,
                dataBase64: data.base64EncodedString()))
        }
        theme.fonts = embedded.isEmpty ? nil : embedded
        return theme
    }

    /// Theme with embedded data stripped (deep links,
    /// AI prompts, storage).
    static func strippingEmbeddedData(
        _ theme: AppTheme) -> AppTheme {
        var theme = theme
        theme.fonts = theme.fonts?.map { font in
            var font = font
            font.dataBase64 = nil
            return font
        }
        return theme
    }

    enum FontImportError: LocalizedError {
        case unsupported
        case tooLarge
        case unreadable
        case registrationFailed
        var errorDescription: String? {
            switch self {
            case .unsupported:
                return String(localized:
                    "지원하지 않는 폰트 파일입니다. TTF, OTF, TTC 파일만 가져올 수 있습니다.")
            case .tooLarge:
                return String(localized:
                    "폰트 파일이 너무 큽니다. 최대 8MB까지 가져올 수 있습니다.")
            case .unreadable:
                return String(localized:
                    "폰트 파일을 읽을 수 없습니다.")
            case .registrationFailed:
                return String(localized:
                    "폰트를 등록하지 못했습니다. 기존 폰트는 그대로 유지됩니다.")
            }
        }
    }
}

/// Font name picker row: 기본 (nil) or a named custom /
/// system font, chosen from a searchable sheet that also
/// imports font files. Used by the theme editor, text
/// widget editors, component editors, and reader settings.
struct CustomFontPicker: View {
    let label: String
    @Binding var selection: String?
    @State private var showSheet = false

    var body: some View {
        Button {
            showSheet = true
        } label: {
            HStack {
                Text(LocalizedStringKey(label))
                    .foregroundStyle(Color.primary)
                Spacer()
                Text(selection ?? String(localized: "기본"))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let selection,
                   !CustomFontStore.isAvailable(selection) {
                    Image(systemName:
                            "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(
                            "이 기기에 없는 폰트")
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showSheet) {
            CustomFontPickerSheet(selection: $selection)
        }
    }
}

private struct CustomFontPickerSheet: View {
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var showImporter = false
    @State private var importError: String?
    @State private var importMessage: String?
    @State private var refreshTick = 0

    private var imported: [ImportedFont] {
        _ = refreshTick
        return CustomFontStore.importedFonts().filter {
            matches($0)
        }
    }
    private var system: [ImportedFont] {
        _ = refreshTick
        let importedNames = Set(
            CustomFontStore.importedFonts().map(\.name))
        return CustomFontStore.availableFonts().filter {
            !importedNames.contains($0.name) && matches($0)
        }
    }
    private func matches(_ font: ImportedFont) -> Bool {
        query.isEmpty
            || font.displayName.localizedCaseInsensitiveContains(query)
            || font.familyName.localizedCaseInsensitiveContains(query)
            || font.name.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section {
                        row(name: nil,
                            title: String(localized: "기본"))
                    }
                }
                if !query.isEmpty, imported.isEmpty,
                   system.isEmpty {
                    Section {
                        Text("검색 결과가 없습니다.")
                            .foregroundStyle(.secondary)
                    }
                }
                if !imported.isEmpty {
                    Section("가져온 폰트") {
                        ForEach(imported) { font in
                            row(name: font.name,
                                title: font.displayName)
                        }
                    }
                }
                Section("시스템 폰트") {
                    ForEach(system) { font in
                        row(name: font.name,
                            title: font.displayName)
                    }
                }
            }
            .searchable(text: $query,
                        prompt: "폰트 이름 검색")
            .navigationTitle("커스텀 폰트")
            .inlineTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("폰트 파일 가져오기",
                              systemImage: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes:
                    CustomFontStore.contentTypes,
                allowsMultipleSelection: true) { result in
                handleImport(result)
            }
            .alert("폰트를 가져오지 못했습니다",
                   isPresented: Binding(
                       get: { importError != nil },
                       set: { if !$0 { importError = nil } })) {
                Button("확인", role: .cancel) {
                    importError = nil
                }
            } message: {
                Text(LocalizedStringKey(importError ?? ""))
            }
            .alert("폰트 가져오기",
                   isPresented: Binding(
                       get: { importMessage != nil },
                       set: { if !$0 {
                           importMessage = nil
                       } })) {
                Button("확인", role: .cancel) {
                    importMessage = nil
                }
            } message: {
                Text(LocalizedStringKey(
                    importMessage ?? ""))
            }
        }
    }

    private func row(name: String?, title: String)
        -> some View {
        Button {
            selection = name
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(name.map {
                            Font.custom($0, size: 17)
                        } ?? .body)
                        .foregroundStyle(Color.primary)
                    if let name, name != title {
                        Text(name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("다람쥐 헌 쳇바퀴에 타고파 123")
                        .font(name.map {
                            Font.custom($0, size: 15)
                        } ?? .body)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if selection == name {
                    Image(systemName: "checkmark")
                        .fontWeight(.bold)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func handleImport(
        _ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var first: ImportedFont?
            var importedCount = 0
            var errors: [String] = []
            for url in urls {
                let scoped = url
                    .startAccessingSecurityScopedResource()
                defer {
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                do {
                    let faces = try CustomFontStore
                        .importFont(from: url)
                    importedCount += faces.count
                    if first == nil { first = faces.first }
                } catch {
                    errors.append(
                        error.localizedDescription)
                }
            }
            refreshTick += 1
            if let first {
                selection = first.name
            }
            if !errors.isEmpty {
                importError = errors.joined(
                    separator: "\n")
            } else if importedCount > 0 {
                importMessage = String(localized:
                    "폰트 \(importedCount)개를 가져왔습니다.")
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }
}

/// Imported-font management, shown in Theme settings:
/// import files, see what is installed, delete faces.
/// Deleting a font a theme references makes that theme
/// fall back to its font design (with a warning in the
/// editor), it does not break the theme.
struct CustomFontLibraryView: View {
    @State private var showImporter = false
    @State private var importError: String?
    @State private var importMessage: String?
    @State private var pendingDelete: ImportedFont?
    @State private var refreshTick = 0

    private var fonts: [ImportedFont] {
        _ = refreshTick
        return CustomFontStore.importedFonts()
    }

    var body: some View {
        List {
            Section {
                ForEach(fonts) { font in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(font.displayName)
                            .font(.custom(font.name, size: 17))
                        Text(font.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    // Confirm first: themes may reference
                    // this font by name.
                    pendingDelete = offsets.first
                        .map { fonts[$0] }
                }
                if fonts.isEmpty {
                    Text("가져온 폰트가 없습니다. TTF, OTF, TTC 파일을 가져오면 테마와 리더 모드에서 쓸 수 있습니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("삭제한 폰트는 앱을 다시 시작하면 완전히 사라집니다. 폰트 파일은 이 기기에만 저장됩니다. 테마 파일을 내보내면 참조하는 가져온 폰트가 파일에 포함될 수 있으니, 공유 권한이 있는 폰트만 내보내세요. 링크 공유에는 폰트 파일이 포함되지 않습니다.")
            }
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("폰트 파일 가져오기",
                          systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("커스텀 폰트")
        .inlineTitleDisplayMode()
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: CustomFontStore.contentTypes,
            allowsMultipleSelection: true) { result in
            switch result {
                case .success(let urls):
                var importedCount = 0
                var errors: [String] = []
                for url in urls {
                    let scoped = url
                        .startAccessingSecurityScopedResource()
                    defer {
                        if scoped {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    do {
                        importedCount += try CustomFontStore
                            .importFont(from: url).count
                    } catch {
                        errors.append(
                            error.localizedDescription)
                    }
                }
                refreshTick += 1
                if !errors.isEmpty {
                    importError = errors.joined(
                        separator: "\n")
                } else if importedCount > 0 {
                    importMessage = String(localized:
                        "폰트 \(importedCount)개를 가져왔습니다.")
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
        .alert("폰트를 가져오지 못했습니다",
               isPresented: Binding(
                   get: { importError != nil },
                   set: { if !$0 { importError = nil } })) {
            Button("확인", role: .cancel) {
                importError = nil
            }
        } message: {
            Text(LocalizedStringKey(importError ?? ""))
        }
        .alert("폰트 가져오기",
               isPresented: Binding(
                   get: { importMessage != nil },
                   set: { if !$0 {
                       importMessage = nil
                   } })) {
            Button("확인", role: .cancel) {
                importMessage = nil
            }
        } message: {
            Text(LocalizedStringKey(importMessage ?? ""))
        }
        .confirmationDialog(
            "폰트를 삭제할까요?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete) { font in
            Button("삭제", role: .destructive) {
                CustomFontStore.remove(font)
                pendingDelete = nil
                refreshTick += 1
            }
            Button("취소", role: .cancel) {
                pendingDelete = nil
            }
        } message: { font in
            Text("\(font.displayName) 폰트를 삭제합니다. 이 폰트를 쓰는 테마는 기본 글꼴로 표시됩니다.")
        }
    }
}
