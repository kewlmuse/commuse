# List customization and themes

Commuse lets you change how its lists look — what each row shows, the
list and row style, and the text widgets inside a row — either as
global settings edited in place, or as themes you can switch, save,
export, import, and share. This document covers both: the first half
is for users, the second half for developers working on the code or
writing theme files.

한국어 문서: [CUSTOMIZATION.ko.md](CUSTOMIZATION.ko.md)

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
| Forum list | Icon, favorite star, list chevron (목록 꺾쇠) |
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
  widgets as the half sheet's text tab.

**기본** in the theme editor means the theme does not specify that
item, so your global half-sheet setting applies. When a theme *does*
specify an item, the half sheet shows it disabled with a **테마 지정**
(theme-specified) badge — edit it in the theme instead. This is
field-by-field: a theme that fixes only a widget's size still lets
you change its design, weight, and color in the sheet.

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
- **Bundles** (번들): Settings → Bundle exports any combination of
  the master theme, per-site themes, and site configs as a
  `.commuse-bundle.json` file or a `commuse://bundle` link
  (file only when a script config is included). Import switches
  into bundle preview mode — master theme everywhere, site
  themes on their sites — and ending the preview shows a
  summary where each part can be left out. Site configs apply
  only after a live preview finds boards.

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
`sectionHeader`. Fallbacks when an element/field is unspecified:
author/date/count → meta, communityName/forumName → title,
communityDescription → meta.

`ThemeTextStyle` fields are all optional (`design`, `sizeOffset`
−4…+8, `weight`, `color`, `colorHex`, `hidden`); nil = follow the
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
"version": 5, "theme": { …AppTheme… } }`, shared as
`.commuse-theme.json` or a `commuse://theme?data=…` deep link.
Link payloads are zlib-compressed JSON, base64url-encoded with a
`z.` prefix; legacy uncompressed links (plain base64url JSON) still
import. The app emits raw deflate; import also accepts the wrapped
zlib form (0x78 header) external generators produce.
Every customization field on `AppTheme` is optional, so older
versions (v1 colors/fonts through v5 text order/hidden) import with
unspecified items at 기본. Import runs `ThemeStore.sanitized(_:)`:
unknown enum values fall back, numbers are clamped, invalid hex
rejects the theme, CSS is capped at 20,000 characters, and the global
layer is stripped. When adding a field: make it optional, add it to
`CodingKeys`, sanitize it, expose it in `ThemeEditView`, and bump
the export version only if older apps would misread the file.

### Bundle files

Format (`CommuseBundle`, `CommunityApp/Views/Bundle.swift`):
`{ "kind": "commuse-bundle", "version": 1, "name": …,
"themes": […AppTheme…], "masterThemeID": …, "siteThemes":
{host: theme id}, "siteConfigs": […SiteConfig…] }`. Themes are
stored once and referenced by id. Links use the same zlib `z.`
payload as theme links (128 KB cap); a bundle carrying a
script config is refused on the link channel. Preview resolves
through `ThemeStore.previewOverride` (master) and
`previewSiteThemes` (per host).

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
