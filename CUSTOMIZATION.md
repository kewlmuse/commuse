# List customization and themes

Commuse lets you change how its lists look — what each row shows, the
list and row style, and the text widgets inside a row — either as
global settings edited in place, or as themes you can switch, save,
export, import, and share. This document covers both: the first half
is for users, the second half for developers working on the code or
writing theme files.

한국어 문서: [CUSTOMIZATION.ko.md](CUSTOMIZATION.ko.md) · AI theme
generation contract (theme v6): [AI-THEME.md](AI-THEME.md)

## For users

### The customization half sheet

Every list screen has a customization half sheet that slides up over
the live list, so each change shows on the real rows behind it
immediately. The sheet stays at half height; drag inside it to scroll
its own settings.

- **Community list**: the ••• menu → **목록 커스터마이징** (Customize
  list), or Settings → Community list → **미리보기로 조정** (Adjust
  with preview).
- **Forum list / post list**: the slider button in the toolbar.
- **Favorites / History**: the slider button in the toolbar, or
  Settings → **미리보기로 조정**.
- **Post view**: 더 보기 (•••) → **글 보기 커스터마이징** — reader
  mode, reader font, minimum font size, line spacing, and custom CSS.
  (The post body is web content, so it has no text widgets; the reader
  settings are its customization.)

The list sheets have three tabs, switched by the segmented control at
the top:

#### 👁 Display (eye)

Show/hide toggles for that screen:

| Screen | Toggles |
| --- | --- |
| Community list | Edit button, add button (+), search, non-favorite list, description |
| Forum list | Icon (show/hide and icon style — list / folder / speech bubble / hash / dot; also in Settings → Forum list; a per-forum icon via long-press → Choose icon or Edit forum, including Default/Hidden), favorite star, list chevron (목록 꺾쇠) |
| Post list | Hide notices, avatar, author, date, views, likes, comments, list chevron |
| Favorites | Favorite star, community icon, search, list chevron |
| History | Icon, community · forum · date, search, list chevron |

#### 🎨 Style (paint palette)

Global list-style settings, applied to every list: list style
(automatic / plain / grouped / inset grouped), row style (plain /
card), separators and their color, row background color, section
header style, row padding, widget spacing, and row alignment.
**기본** (Default) means "not set here" — the app default applies.
**목록 스타일 기본값으로** resets the whole tab.

#### Aa Text (text format)

The screen's text widgets, grouped (for example post list: row =
post title, meta = meta / author / date / counts). For each widget
you can:

- **Reorder** it within its group with the ↑/↓ buttons or by
  dragging. The row behind the sheet reorders live (community
  name ↔ description, post meta items, history title ↔ meta).
- **Hide / show** it with the eye button. A hidden widget disappears
  together with its separator.
- **Customize** it by expanding the row: font design, size offset
  (−4…+8 pt), weight, and color (text / secondary / tertiary /
  accent / custom).

Text settings are global: author styled on the post list is the same
author widget everywhere it appears.

### Themes

Settings → **테마** (Theme). Six built-in samples ship with the app —
기본 (Default), 한지, 다크 잉크, 파스텔, 고대비, 숲 — and you can
create, duplicate, edit, and delete your own. A theme can carry:

- Colors (accent / background / text), font design, density, corner
  radius, and appearance (system / light / dark).
- Custom fonts: a system or imported font name for the whole theme,
  per text element, per screen/component, and for reader mode
  (`fontName` / `readerFontName`). Import TTF/OTF/TTC files in
  Settings → Theme → Custom fonts; they stay on the device and can
  be picked wherever a font design can. A theme file export embeds
  referenced imported fonts (≤ 4, ≤ 2 MB each) so the recipient
  gets them; link sharing keeps only the name, and a missing font
  falls back to the font design with a warning in the import
  summary. Only export fonts you may share. In reader mode an
  imported or theme-embedded font's bytes are handed to the page
  through the FontFace API (the web view runs in a separate
  process and cannot see app-registered fonts by name); system
  fonts are referenced by family name. Bold/italic synthesize
  from the one embedded face, and a TTC renders its first face.
  The reader custom font can also be picked in the post view's
  customization sheet.
- Forum/post list display (icons, stars, chevrons, avatar, meta
  items, hide notices) and reader typography (font, size, line
  spacing, custom CSS).
- Deep list/row customization: list and row style, separators,
  padding, spacing, alignment, section headers, title/meta sizes and
  line limit, post row layout (standard / one line / meta above /
  meta trailing), meta order, separator and icon style, avatar
  position/size/shape, notice badge position/shape/color, star and
  icon positions, community row layout.
- Per-element text widget styles and text widget order — the same
  widgets as the half sheet's text tab, plus (v6) navigation/tab/
  toolbar/button/settings/empty-state/search/sheet/link/badge/
  footer/caption text and tracking, line spacing, italic,
  underline/strikethrough, text case, opacity, minimum scale, and
  line limit per element.
- (v6) A named color palette other fields can reference (`"$ink"`),
  typed custom values, top-level chrome colors/styles (bars, sheet,
  buttons, links, semantic colors, shadows/borders, symbol and
  control styles), per-screen and per-component styles, and
  declarative modifiers from a fixed whitelist — data only, no
  code. See [AI-THEME.md](AI-THEME.md) for the full schema.

**기본** in the theme editor means the theme does not specify that
item, so your global half-sheet setting applies. When a theme *does*
specify an item, the half sheet shows it disabled with a **테마 지정**
(theme-specified) badge — edit it in the theme instead. This is
field-by-field: a theme that fixes only a widget's size still lets
you change its design, weight, and color in the sheet.

An AI can also design a theme for you: Settings → Theme → **AI로
테마 만들기** (Create theme with AI) sends a short brief plus the
theme v6 contract to Muse, a subscription app, Apple Intelligence,
or your API key, and the returned `.commuse-theme.json` file/link
opens in the same import preview, with copyable feedback for the
same AI when validation drops or clamps something. Contract,
prompt, schema, and limits: [AI-THEME.md](AI-THEME.md); worked
example: `examples/AI-테마-예제.commuse-theme.json`.

Other theme actions:

- **Save current customization as a theme** (현재 커스터마이징을
  테마로 저장): snapshots the selected theme plus every global
  half-sheet value into a new named theme and applies it, so later
  global changes don't move it.
- **Per-site override** (사이트별 테마): give one community its own
  theme for its forum list, post list, and post view; the global
  theme stays everywhere else. www/m hosts of the same site share an
  override.
- **Export / share**: long-press a theme row → export a
  `.commuse-theme.json` file or share a `commuse://theme` link.
- **Import**: Settings → Theme → import from a theme file, or open a
  shared link/file. Import switches the running app into theme
  preview mode — the current tabs and navigation wearing the
  imported theme, no separate preview hierarchy; the floating
  미리보기 종료 (End Preview) button ends it and shows the summary
  (including any custom CSS) with the
  import actions. Nothing saves until you confirm there. Older theme
  files still import, with unspecified items left at 기본.
- **Site packs** (사이트 팩): a package of site configs.
  Settings → Packs · Bundle → Export site pack picks configs
  and shares a `.commuse-sitepack.json` file or a
  `commuse://sitepack` link (file only when a script config
  is included).
- **Skin packs** (스킨 팩): a package of skins (themes; the UI
  keeps calling them 테마). Settings → Packs · Bundle → Export
  skin pack (also under Settings → Theme) picks themes and
  shares a `.commuse-skinpack.json` file or a
  `commuse://skinpack` link.
- **Presets** (프리셋): a set of sites with a master skin and
  per-site skins. Settings → Presets lists saved presets with
  Apply / Preview / Edit / Delete, and can snapshot the
  current community list + master theme + per-site themes
  into a new preset. Applying changes the master and
  per-site skins; sites you don't have are skipped and
  reported. Previewing filters the community list to the
  preset's sites (in preset order) with its skins applied,
  on the running app; the floating End Preview button ends
  it without saving anything.
- **Bundles** (번들): a site pack + a skin pack + presets, in
  any combination. Settings → Packs · Bundle → Bundle editor
  composes one — name, site-pack inclusion with per-config
  picks, skin-pack inclusion with per-theme picks (skins a
  preset references are included automatically), presets
  picked from the saved ones or written new (name, site
  multi-select, master skin picker, per-site skin pickers) —
  and shares it as a `.commuse-bundle.json` file or a
  `commuse://bundle` link (file only when a script config is
  included; the editor says why a link is unavailable). The
  picked site/skin packs can also be shared on their own
  from the editor.
- **Pack / bundle import**: open a shared link or file, share
  it to Commuse, tap it in a post, copy it and accept the
  clipboard banner, or use Settings → Packs · Bundle →
  Import from pack/bundle file. Import switches the running
  app into preview mode — with presets, the first preset's
  skins apply and the community list filters to its sites
  (switch presets from the floating menu when there are
  several); with only skins, the first skin applies. Ending
  the preview shows a summary where site configs, skins, and
  presets each toggle on or off, one preset can be chosen
  to apply now, and Preview re-enters preview mode. Site
  configs apply only after a live preview finds boards;
  skins a saved/applied preset references are stored with
  it, with ids remapped to the imported copies. Bundle v1
  files/links still import (see below).

## For developers

All of this lives in `CommunityApp/Views/Theme.swift` (model,
resolution, editors, import/export) plus one small sheet struct per
screen (`CommunityListCustomizationSheet`, `ForumListCustomizationSheet`,
`PostListCustomizationSheet`, `FavoritesCustomizationSheet`,
`HistoryCustomizationSheet`, `PostViewCustomizationSheet`).

### Layering model

Every customizable field resolves through layers, **field by field**,
highest first:

1. **Theme** — the effective theme (per-site override if set, else
   the selected theme). A field the theme specifies wins and disables
   that field in the half sheets.
2. **Global** — values edited in the half sheets, stored in
   UserDefaults as JSON:
   - `listStyle.globalJSON` — `GlobalListStyleSettings`
   - `textStyles.globalJSON` — `[String: ThemeTextStyle]` by element
   - `textStyles.orderJSON` — global text widget order
   - plus plain `@AppStorage` booleans for the eye-tab toggles.
3. **App default** — the built-in behavior.

`ThemeStore.attachingGlobals(...)` attaches the global layers to a
resolved theme for display. The attached values
(`globalTextStyles`, `globalTextElementOrder`,
`themeSpecifiedListStyleFields`) are excluded from `CodingKeys`, so
stored and exported themes never carry them. Half-sheet editors must
observe the global keys with `@AppStorage` so edits re-render the
screen behind the sheet live.

### Text widgets

Element keys: `title`, `meta`, `author`, `date`, `count`,
`communityName`, `communityDescription`, `forumName`,
`sectionHeader`, plus (v6) `navigationTitle`, `tabLabel`,
`toolbarLabel`, `buttonLabel`, `settingsLabel`, `emptyStateTitle`,
`emptyStateMessage`, `searchPrompt`, `sheetTitle`, `linkText`,
`badgeText`, `footer`, `caption` (`AppTheme.textElements`).
Fallbacks when an element/field is unspecified:
author/date/count/communityDescription/emptyStateMessage/
searchPrompt/footer/caption/badgeText → meta,
communityName/forumName/navigationTitle/settingsLabel/
emptyStateTitle/sheetTitle → title,
tabLabel/toolbarLabel/buttonLabel/linkText → meta
(`AppTheme.fallbackElement(for:)`).

`ThemeTextStyle` fields are all optional (`design`, `sizeOffset`
−4…+8 in the editor, clamped −6…+12 on import, `weight`, `color`,
`colorHex` — hex or `"$palette"` reference — `hidden`, and v6
`tracking`, `lineSpacing`, `italic`, `underline`, `strikethrough`,
`textCase`, `opacity`, `minimumScaleFactor`, `lineLimit`); nil =
follow the
layer below. Resolution merges field by field:
theme element > theme fallback > global element > global fallback >
default (`AppTheme.textStyle(for:)`, `themeSpecifiedFields(for:)`).
Rows render through `.themedText(_:base:)` /
`ThemedTextModifier`; hidden widgets must be omitted by the row, not
just made invisible, so separators collapse too.

Order is a single global element order (`AppTheme.textOrder`: theme
`textElementOrder` > global order > default, completed with omitted
elements). Sheets reorder within their groups by rewriting the
group's slots in that order. A theme `postMetaOrder` fixes the post
meta group and disables reordering there.

### Half-sheet scaffold

`ListCustomizationSheetScaffold` provides the eye/style/text
segmented control; each screen passes its eye-tab toggles and its
`TextWidgetGroup`s. Sheets use `.customizationHalfSheet()` — medium
detent only (they must not grow), background interaction allowed.
Theme-specified fields render disabled with the 테마 지정 badge;
globally customized widgets show 사용자 지정.

### Theme files

Export format (`ThemeExport`): `{ "kind": "commuse-theme",
"version": 6, "theme": { …AppTheme… } }`, shared as
`.commuse-theme.json` or a `commuse://theme?data=…` deep link.
Link payloads are zlib-compressed JSON, base64url-encoded with a
`z.` prefix; legacy uncompressed links (plain base64url JSON) still
import. The app emits raw deflate; import also accepts the wrapped
zlib form (0x78 header) external generators produce.
Every customization field on `AppTheme` is optional, so older
versions (v1 colors/fonts through v5 text order/hidden) import with
unspecified items at 기본; v6 adds `generatedBy`,
`themeDescription`, `palette`, `customValues`, top-level chrome,
`screens`/`components`, and `modifiers` (next section). A v6 file
in an older app still applies its core fields — unknown keys are
ignored and unresolved `"$palette"` references drop. Import runs
`ThemeStore.sanitized(_:)`: unknown enum values fall back, numbers
are clamped, invalid literal hex in the core colors rejects the
theme, CSS is capped at 20,000 characters, and the global layer is
stripped. When adding a field: make it optional, add it to
`CodingKeys`, sanitize it, expose it in `ThemeEditView`, and bump
the export version only if older apps would misread the file. The
generator-facing contract (prompt, full field tables, caps) is
[AI-THEME.md](AI-THEME.md).

### Screens, components, modifiers, palette (v6)

`AppTheme` v6 fields, all optional: `generatedBy` /
`themeDescription` (self-reported AI name and one-sentence
description, shown in the import summary); `palette`
(`{name: "#RRGGBB"}`, ≤ 32) referenced as `"$name"` from any `*Hex`
field, text `colorHex`, modifier `colorHex`, and `color` custom
values — references are stored as references, so editing the
palette recolors referrers, and an undefined reference drops just
that field; `customValues` (`{name: ThemeCustomValue}`,
`kind` string/number/bool/color with the matching
`stringValue`/`numberValue`/`boolValue`, ≤ 64 per scope) — typed
annotations kept for round-tripping, never executed, unknown keys
without guaranteed visual effect; top-level chrome colors
(`secondaryBackgroundHex`, `surfaceHex`, `navigationBarHex`,
`tabBarHex`, `toolbarHex`, `sheetHex`, `buttonHex`,
`buttonTextHex`, `linkHex`, `destructiveHex`, `successHex`,
`warningHex`, `shadowHex`, `borderHex`) and styles (`borderWidth`,
`shadowRadius`, `shadowOpacity`, `navigationTitleDisplayMode`,
`tabBarVisibility`, `toolbarVisibility`, `buttonStyle`,
`controlSize`, `symbolVariant`, `symbolRenderingMode`,
`imageScale`, `dynamicTypeSize`, `scrollIndicators`,
`globalTracking`, `globalLineSpacing`).

`screens` (community, forum, postList, postView, favorites,
history, settings, search, sheets) and `components`
(navigationBar, tabBar, toolbar, bottomBar, primaryButton,
secondaryButton, toggle, searchField, sheet, card, badge, avatar,
divider, emptyState, progress, link, menu, listRow, sectionHeader,
textField, picker, slider) map each key to a
`ThemeComponentStyle` — optional `backgroundHex`/`foregroundHex`/
`accentHex`/`tintHex`/`borderHex`, `borderWidth`, `cornerRadius`,
`opacity`, `fontDesign`/`fontSizeOffset`/`fontWeight`, `padding`/
`horizontalPadding`/`verticalPadding`, `shadowRadius`/
`shadowOpacity`/`shadowOffsetY`, `hidden`, `modifiers`,
`customValues`. Resolution is field by field: component style >
screen style > top-level chrome/core fields > global > app
default. `hidden` never hides back/close or preview-exit
affordances.

`ThemeModifierSpec` (`{name, number?/string?/bool?/colorHex?}`) is
one declarative adjustment from the 35-name whitelist in
`ThemeModifierSpec.allowedNames` (opacity, cornerRadius,
borderWidth/Color, shadow*, padding*, scale, rotation, blur,
saturation, contrast, brightness, tracking, lineSpacing, textCase,
underline, strikethrough, italic, fontWeight, fontDesign,
foregroundColor, backgroundColor, tint, hidden, lineLimit,
minimumScaleFactor, symbolVariant, symbolRenderingMode,
imageScale, controlSize, buttonStyle). No code, expressions, or
URLs; unknown names drop, numbers clamp to the AI-THEME.md ranges,
≤ 24 modifiers per style/key. Order: screen
style modifiers, then component style modifiers, then the
top-level `modifiers` map by screen/component key, each array in
order after the named fields.

### Pack, preset, and bundle files

All in `CommunityApp/Views/Bundle.swift`:

- Site pack (`SitePack`): `{ "kind": "commuse-site-pack",
  "version": 1, "name": …, "configs": […SiteConfig…] }`,
  `.commuse-sitepack.json` / `commuse://sitepack?data=…`.
- Skin pack (`SkinPack`): `{ "kind": "commuse-skin-pack",
  "version": 1, "name": …, "skins": […AppTheme…] }`,
  `.commuse-skinpack.json` / `commuse://skinpack?data=…`.
- Preset (`Preset`): `{ "id": …, "name": …, "sites":
  […host keys, ordered…], "masterSkinID": …?, "siteSkins":
  {host: skin id} }`. Saved presets live in UserDefaults
  (`presets.v1` JSON) and reference app themes by id; inside
  a bundle the ids reference the bundle's skin pack (or a
  built-in skin), and import remaps them to the saved copies.
- Bundle v2 (`CommuseBundle`): `{ "kind": "commuse-bundle",
  "version": 2, "name": …, "sitePack": {"name": …,
  "configs": […]}?, "skinPack": {"name": …, "skins": […]}?,
  "presets": […Preset…] }` — every part optional, nested
  packs carry no kind/version of their own.
  `.commuse-bundle.json` / `commuse://bundle?data=…`.
- Bundle v1 import compatibility: `{ "version": 1, "themes":
  […], "masterThemeID": …, "siteThemes": {host: theme id},
  "siteConfigs": […] }` converts internally to a site pack +
  skin pack + one preset (master/site skins; sites = config
  hosts, then site-theme hosts) and follows the same
  preview → summary flow. Export is always v2.

Links use the same zlib `z.` payload as theme links (128 KB
cap, wrapped zlib also decodes); any package carrying a
script config is refused on the link channel — scripts
travel as files only. Import normalizes every package to an
`ImportPackage` (bundle + arrival kind) and previews through
`ThemeStore.previewOverride` (master skin),
`previewSiteThemes` (per host), and `previewSiteFilter`
(ordered hosts the community list filters to, with
`previewLabel` for the banner). Sanitizing caps counts
(50 configs/skins, 20 presets, 100 sites), normalizes hosts
to host keys, drops skin references that resolve to neither
the pack nor a built-in, and keeps config validation
problems for the summary instead of dropping the config.

### Adding a customizable field or widget

1. Add the optional field to `AppTheme` (and to
   `GlobalListStyleSettings` / the eye-tab keys if it should also be
   a global setting).
2. Resolve it in `attachingGlobals` / the row modifiers
   (`ThemedListModifier`, `ThemedRowModifier`, `themedText`) so
   theme > global > default holds, and record theme-specified fields
   for disabling.
3. Add editors: theme editor section and, if global, the matching
   half-sheet tab. Label the unspecified option **기본** and the
   disabled state **테마 지정**; add English strings to
   `Localizable.xcstrings`.
4. Include it in the save-current-as-theme snapshot
   (`ThemeStore.snapshotCurrent`) so saved themes reproduce the screen.
5. Verify in the simulator with the sheet open over the real list:
   the background must update live, theme-specified fields must be
   disabled, and resetting to 기본 must restore the default.
