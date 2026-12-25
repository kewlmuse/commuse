# AI Theme Generation (Theme v6)

[한국어](AI-THEME.ko.md) · User/developer customization guide:
[CUSTOMIZATION.md](CUSTOMIZATION.md) · Worked example:
[examples/AI-테마-예제.commuse-theme.json](examples/AI-테마-예제.commuse-theme.json)

An AI — Muse, a subscription app (ChatGPT / Claude / Gemini), Apple
Intelligence, or an API model — can design a whole Commuse theme from a
short brief ("dark ink on hanji paper", "pastel, rounded, roomy") and
return it as one JSON file. A theme is **data only**: colors, fonts,
layout choices, per-screen / per-component styles, and declarative
modifiers from a fixed whitelist. There is no code in a theme, ever —
no JavaScript, no expressions, no URLs to fetch. (Reader-mode custom
CSS is the one pre-existing exception; see Security.)

This document is the contract: the prompt the app sends, the exact
schema, how import validates it, and how the preview/feedback loop
works. It mirrors the site-config contract in
[AI-SITE-CONFIG.md](AI-SITE-CONFIG.md), with one difference: a theme
needs no site evidence. The AI designs from the brief; the app
validates and previews on the real screens.

## How it works

1. Settings → **테마** (Theme) → **AI로 테마 만들기** (Create theme
   with AI), or long-press an existing theme → **AI로 변형** (Remix
   with AI) to start from it.
2. Describe the theme in one or two lines. Optionally pick the base:
   none, a built-in sample, or one of your themes (its JSON rides
   along so the AI edits instead of starting over).
3. Generate with one of the providers below. The app sends the brief
   plus the full v6 contract inline (this document's schema, prompt,
   and limits), so an AI that cannot browse still has everything.
4. The reply comes back as a `테마명.commuse-theme.json` file
   attachment, a `commuse://theme?data=…` link, or pasted JSON.
5. **Preview**: import switches the running app into theme preview
   mode — the current tabs and navigation wearing the new theme, no
   separate preview hierarchy. Browse communities, forums, posts,
   favorites, history, settings, and sheets; the floating
   미리보기 종료 (End Preview) button ends it and shows the summary
   (`generatedBy`, description, palette, any custom CSS, and anything
   validation dropped or clamped) with **가져오기** (Import) /
   **버리기** (Discard). Nothing saves until you confirm.
6. If validation rejects the theme or the preview looks wrong, the
   summary offers **AI에게 피드백 복사** (Copy feedback for the AI):
   the validation problems, what was dropped/clamped, the failing
   JSON, and the contract version — paste it back into the same AI
   conversation for a corrected file, which goes through the same
   preview gate.

## Providers

Same provider set as AI site config; the payload is a brief instead
of a structure summary, and the reply is a theme file instead of a
site config.

| Provider | How | Notes |
|---|---|---|
| Muse | Share sheet sends brief + contract | Reply as a `.commuse-theme.json` file attachment if possible, else one plain `commuse://theme` link line |
| Subscription apps (ChatGPT, Claude, Gemini…) | Share sheet, copy-and-open for a detected app, or web links | Subscriptions grant no third-party API, so this is not automatic: share the reply file back to Commuse, tap the reply link, or paste the JSON. ChatGPT/Gemini web providers fill the composer and never auto-send |
| Apple Intelligence | On-device FoundationModels, structured generation | Needs iOS/macOS 26+ and device support (not on iPhone 15 non-Pro); availability checked at runtime. Prefer a compact theme — on-device models do better with fewer fields |
| Anthropic / OpenAI API key | Direct call with your own key | JSON parsed into the same preview gate. Key stored only in the Keychain, model editable |

File is preferred, deep link second, pasted JSON last — the same
order as site configs. Unlike script site configs, themes carry no
code, so the link channel is always allowed (32 KB decoded cap; see
Import formats).

## The prompt (contract sent to the AI)

The app sends the brief, the optional base theme JSON, and a prompt
equivalent to the following. External AIs and skills should follow
the same contract; the schema tables below are normative.

> You are designing a theme for Commuse, a Korean community app
> (communities → forums → posts → post view, plus favorites,
> history, settings, search, and sheets). Return **one JSON object
> only** — no prose, no markdown fence if you can attach a file;
> otherwise a single `commuse://theme?data=…` link or one fenced
> JSON block. Save/attach it as `테마명.commuse-theme.json` when the
> surface supports files.
>
> Shape: `{ "kind": "commuse-theme", "version": 6, "theme": { … } }`.
> Every field except `name` is optional; omit what you don't mean to
> change — an omitted field follows the user's global settings or
> the app default, which is usually better than guessing. Prefer a
> coherent small theme (palette + chrome + a few screens/components
> + text styles) over filling every key.
>
> Rules:
> - Colors are `#RRGGBB` hex, or `"$name"` referencing your own
>   `palette`. Define the palette first and reference it; keep text
>   readable (body text vs background contrast ≥ 4.5:1, large/accent
>   text ≥ 3:1). Set `colorScheme` to `light` or `dark` when your
>   palette commits to one.
> - Only the documented keys, enum values, screen/component keys,
>   text element keys, and modifier names exist. Anything else is
>   dropped on import. There is no code: no JavaScript, no CSS
>   except `readerCSS`, no URLs, no image references.
> - `modifiers` entries are `{ "name": …, "number"|"string"|"bool"|
>   "colorHex": … }` from the whitelist, applied in array order.
>   Use them sparingly (a few per component); prefer the named
>   `ThemeComponentStyle` fields when one exists.
> - `customValues` are typed annotations (`string` / `number` /
>   `bool` / `color`). They round-trip with the theme; unknown keys
>   have no guaranteed visual effect, so never rely on them for the
>   design.
> - Set `generatedBy` to your name/model and `themeDescription` to
>   one sentence describing the theme in the user's language.
> - Keep it small: name ≤ 60 chars, palette ≤ 32 colors, ≤ 16
>   modifiers per screen/component, whole file well under 32 KB so
>   it also fits a share link.
> - If a base theme is included, edit it: keep its `id` out (the app
>   assigns a new one on import), change only what the brief asks,
>   and keep unspecified fields as they are.

## Schema

```json
{
  "kind": "commuse-theme",
  "version": 6,
  "theme": { "name": "청자", "generatedBy": "…", "themeDescription": "…",
             "palette": { "ink": "#22302A" }, "accentHex": "$ink", … }
}
```

`kind` must be `commuse-theme`; `version` is 6 for this schema
(older versions import too — see Compatibility). Inside `theme`,
every customization field is optional and unknown keys are ignored.
A bare theme object (no wrapper) with `accentHex`/`fontDesign` also
imports, but generators must emit the wrapper.

### Identity and metadata (new in v6)

| Field | Type | Notes |
|---|---|---|
| `id` | string | Optional; import assigns a fresh id. Generators may omit it or use a slug |
| `name` | string | Required, non-empty after trimming, ≤ 60 chars |
| `generatedBy` | string? | Name/model of the generating AI, self-reported; shown in the import summary and included in AI feedback. ≤ 60 chars |
| `themeDescription` | string? | One-sentence description of the theme (the "description" field; the JSON key is `themeDescription`). Shown in the import summary. ≤ 500 chars |
| `isBuiltIn` | bool | Ignored on import (forced `false`); generators should omit it or send `false` |

### Palette and custom values (new in v6)

| Field | Type | Notes |
|---|---|---|
| `palette` | `{ name: "#RRGGBB" }`? | Named colors. Any `*Hex` field (including `textStyles.*.colorHex`, modifier `colorHex`, and `color` custom values) may hold `"$name"` instead of a literal hex. Names: `[A-Za-z0-9_-]{1,32}`, ≤ 32 entries. A reference to an undefined name drops that field (it does not reject the theme) |
| `customValues` | `{ name: ThemeCustomValue }`? | Typed annotations at theme level; the same shape exists per screen/component (below). ≤ 32 entries per scope, names as palette names |

`ThemeCustomValue`: `{ "kind": "string"|"number"|"bool"|"color",
"stringValue"?: string, "numberValue"?: number, "boolValue"?: bool }`.
Exactly the value field matching `kind` is read (`color` uses
`stringValue`, a hex or `"$palette"` reference); the others are
dropped. String values ≤ 200 chars. Custom values are data only —
kept for round-tripping and future known keys, never executed, and
unknown keys have no guaranteed visual effect.

### Core fields (existing AppTheme)

| Field | Values / range | Default when omitted |
|---|---|---|
| `accentHex`, `backgroundHex`, `textHex` | `#RRGGBB`, `"$palette"`, or `""` | `""` = system default. Invalid literal hex here **rejects** the theme |
| `fontDesign` | `default` / `serif` / `rounded` / `monospaced` | `default` |
| `fontName` | string? | Custom/system font PostScript or family name for the whole theme. Wins over `fontDesign` when available; unavailable names fall back to `fontDesign` with a warning in the import summary. ≤ 100 chars, no quotes/brackets/semicolons |
| `density` | `compact` / `regular` / `roomy` | `regular` |
| `cornerRadius` | number, clamped 0…20 | 8 |
| `colorScheme` | `system` / `light` / `dark` | `system` |

### Display toggles and reader (existing)

All optional booleans; omitted = the user's global half-sheet setting
applies, specified = the theme wins and the half-sheet field shows
테마 지정 (theme-specified).

| Fields | Meaning |
|---|---|
| `showForumIcon`, `showFavoriteStar`, `showListChevron` | Forum list icon / favorite star / list chevron (목록 꺾쇠) |
| `showPostAvatar`, `showPostAuthor`, `showPostDate`, `showPostViews`, `showPostLikes`, `showPostComments`, `hideNotices` | Post-row avatar and meta items; `hideNotices` drops notice rows |
| `showCommunityDescription` | Community row description |
| `readerFont` | `site` / `system` / `serif` / `sans` |
| `readerFontName` | Custom/system font name for reader mode; wins over `readerFont`. Same naming/fallback rules as `fontName` |
| `readerFontSize` | px 12…60, a negative Dynamic Type step (−1…−12), or −100 = follow system; 0 = site default |
| `readerLineHeight` | 0…2.4 (0 = site default) |
| `readerCSS` | Custom CSS appended after the global CSS so it wins; capped at 20,000 chars and shown in the import summary. Prefer typography fields; use CSS only when the brief asks |

### Deep list / row fields (existing)

| Field | Values / clamp |
|---|---|
| `listStyle` | `automatic` / `plain` / `grouped` / `insetGrouped` |
| `rowStyle` | `plain` / `card` |
| `rowSeparator` | `automatic` / `visible` / `hidden` |
| `separatorHex`, `rowBackgroundHex`, `badgeHex` | hex or `"$palette"`; invalid = field dropped |
| `rowVerticalPadding` | 0…32 |
| `rowHorizontalPadding` | 0…40 |
| `rowSpacing` | 0…32 (widget spacing inside a row) |
| `rowAlignment` | `top` / `center` |
| `sectionHeaderStyle` | `automatic` / `accent` / `uppercase` / `small` |
| `titleTextStyle` | `caption` / `subheadline` / `body` / `headline` |
| `metaTextStyle` | `caption2` / `caption` / `footnote` / `subheadline` |
| `titleLineLimit` | integer 1…4 |
| `postLayout` | `standard` / `oneLine` / `metaAbove` / `metaTrailing` |
| `metaSeparator` | `none` / `dot` / `bar` (between meta widgets) |
| `metaIconStyle` | `icon` / `text` / `none` (count widgets) |
| `postMetaOrder` | subset/order of `author`, `memo`, `date`, `views`, `likes`, `comments`; omitted kinds keep default order after |
| `avatarPosition` | `leading` / `trailing` |
| `avatarSize` | 16…64 |
| `avatarShape` | `circle` / `rounded` / `square` |
| `noticeBadgePosition` | `beforeTitle` / `afterTitle` / `trailing` / `hidden` |
| `badgeStyle` | `capsule` / `rounded` / `plain` |
| `forumStarPosition`, `forumIconPosition`, `communityIconPosition` | `leading` / `trailing` |
| `communityIconSize` | 14…64 |
| `communityLayout` | `standard` (description below) / `oneLine` (trailing) |


### Top-level chrome (new in v6)

App-wide chrome colors and styles. A screen/component style (below)
overrides these field by field.

| Field | Values / clamp |
|---|---|
| `secondaryBackgroundHex`, `surfaceHex` | Grouped/secondary background, card/sheet surface |
| `navigationBarHex`, `tabBarHex`, `toolbarHex`, `sheetHex` | Bar and sheet backgrounds |
| `buttonHex`, `buttonTextHex` | Primary (filled) button background / label. Omitted label, or one unreadable on the background (contrast < 3:1), is corrected to black or white automatically |
| `linkHex`, `destructiveHex`, `successHex`, `warningHex` | Semantic colors |
| `shadowHex`, `borderHex` | Default shadow / border color |
| `borderWidth` | 0…8 |
| `shadowRadius` | 0…40 |
| `shadowOpacity` | 0…1 |
| `navigationTitleDisplayMode` | `automatic` / `inline` / `large` |
| `tabBarVisibility`, `toolbarVisibility` | `automatic` / `visible` / `hidden` |
| `buttonStyle` | `automatic` / `plain` / `bordered` / `borderedProminent` / `borderless` |
| `controlSize` | `mini` / `small` / `regular` / `large` / `extraLarge` |
| `symbolVariant` | `none` / `fill` / `circle` / `square` / `slash` |
| `symbolRenderingMode` | `monochrome` / `hierarchical` / `palette` / `multicolor` |
| `imageScale` | `small` / `medium` / `large` |
| `dynamicTypeSize` | `xSmall` / `small` / `medium` / `large` / `xLarge` / `xxLarge` / `xxxLarge` / `accessibility1`…`accessibility5`; omitted = system. This is a cap/floor the theme requests, not a way to shrink text below the user's setting — accessibility sizes win |
| `scrollIndicators` | `automatic` / `visible` / `hidden` |
| `globalTracking` | −2…10 (letter spacing, pt) |
| `globalLineSpacing` | 0…20 (pt) |

All `*Hex` chrome fields accept `"$palette"` references; an invalid
hex or undefined reference drops just that field.

### Screens and components (new in v6)

`screens` and `components` map a fixed key to a
`ThemeComponentStyle`. Unknown keys are dropped.

Screen keys (9): `community`, `forum`, `postList`, `postView`,
`favorites`, `history`, `settings`, `search`, `sheets`.

Component keys (22): `navigationBar`, `tabBar`, `toolbar`,
`bottomBar`, `primaryButton`, `secondaryButton`, `toggle`,
`searchField`, `sheet`, `card`, `badge`, `avatar`, `divider`,
`emptyState`, `progress`, `link`, `menu`, `listRow`,
`sectionHeader`, `textField`, `picker`, `slider`.

`ThemeComponentStyle` — every field optional:

| Field | Type / clamp |
|---|---|
| `backgroundHex`, `foregroundHex`, `accentHex`, `tintHex`, `borderHex` | hex or `"$palette"` |
| `borderWidth` | 0…8 |
| `cornerRadius` | 0…40 (999-style pill values clamp to 40) |
| `opacity` | 0…1 |
| `fontDesign` | `default` / `serif` / `rounded` / `monospaced` |
| `fontName` | Custom/system font name; wins over `fontDesign` when available |
| `fontSizeOffset` | −6…12 pt (editor range −4…+8) |
| `fontWeight` | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `padding` | 0…40 |
| `horizontalPadding`, `verticalPadding` | 0…40 each; override `padding` per axis |
| `shadowRadius` | 0…40 |
| `shadowOpacity` | 0…1 |
| `shadowOffsetY` | −20…20 |
| `hidden` | bool; hides the component where hiding is meaningful (never hides navigation needed to leave the screen — back/close affordances stay) |
| `modifiers` | `[ThemeModifierSpec]`, ≤ 16, whitelist below |
| `customValues` | `{ name: ThemeCustomValue }`, ≤ 32, as above |

Resolution, field by field, highest first: **component style >
screen style > top-level chrome / core theme fields > global
half-sheet settings > app default**. So `components.tabBar.tintHex`
beats `tabBarHex`, which beats the system tab bar. Fields a style
does not specify fall through; an empty style changes nothing and is
dropped on import.

### Declarative modifiers (new in v6)

A modifier is one whitelisted SwiftUI-style adjustment, as data:
`{ "name": "cornerRadius", "number": 14 }`,
`{ "name": "textCase", "string": "uppercase" }`,
`{ "name": "underline", "bool": false }`,
`{ "name": "borderColor", "colorHex": "$line" }`. Exactly one
parameter field is read, per the table; extra fields are dropped.
Modifiers live in three places, applied in this order: the screen
style's `modifiers`, then the component style's `modifiers`, then
the top-level `modifiers` map (`{ screenOrComponentKey:
[ThemeModifierSpec] }`, keys from the screen/component lists above)
— each array in order, after that style's named fields. Prefer named
fields; modifiers are for what named fields cannot say (scale,
rotation, blur, symbol variant, …).

Whitelist (36 names; anything else is dropped, never executed):

| Name | Parameter | Range / values |
|---|---|---|
| `opacity` | number | 0…1 |
| `cornerRadius` | number | 0…40 |
| `borderWidth` | number | 0…8 |
| `borderColor` | colorHex | hex or `"$palette"` |
| `shadowRadius` | number | 0…40 |
| `shadowOpacity` | number | 0…1 |
| `shadowOffsetY` | number | −20…20 |
| `padding` | number | 0…40 |
| `horizontalPadding` | number | 0…40 |
| `verticalPadding` | number | 0…40 |
| `scale` | number | 0.5…2 |
| `rotation` | number | −180…180 (degrees) |
| `blur` | number | 0…20 |
| `saturation` | number | 0…3 |
| `contrast` | number | 0…2 |
| `brightness` | number | −1…1 |
| `tracking` | number | −2…10 |
| `lineSpacing` | number | 0…20 |
| `textCase` | string | `automatic` / `uppercase` / `lowercase` |
| `underline` | bool | |
| `strikethrough` | bool | |
| `italic` | bool | |
| `fontWeight` | string | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `fontDesign` | string | `default` / `serif` / `rounded` / `monospaced` |
| `fontName` | string | Custom/system font PostScript or family name |
| `foregroundColor` | colorHex | hex or `"$palette"` |
| `backgroundColor` | colorHex | hex or `"$palette"` |
| `tint` | colorHex | hex or `"$palette"` |
| `hidden` | bool | Same guard as style `hidden` |
| `lineLimit` | number (integer) | 1…10 |
| `minimumScaleFactor` | number | 0.3…1 |
| `symbolVariant` | string | `none` / `fill` / `circle` / `square` / `slash` |
| `symbolRenderingMode` | string | `monochrome` / `hierarchical` / `palette` / `multicolor` |
| `imageScale` | string | `small` / `medium` / `large` |
| `controlSize` | string | `mini` / `small` / `regular` / `large` / `extraLarge` |
| `buttonStyle` | string | `automatic` / `plain` / `bordered` / `borderedProminent` / `borderless` |

Caps: ≤ 24 modifiers per style or top-level key
the whole theme. Numbers outside the range are clamped (and listed
in the import summary), not rejected.

### Text styles (extended in v6)

`textStyles` maps an element key to a `ThemeTextStyle`; every field
optional, merged field by field (theme element > theme fallback >
global element > global fallback > app default).

Element keys (22). The first nine are the original row widgets; the
rest are new in v6:

`title`, `meta`, `author`, `date`, `count`, `communityName`,
`communityDescription`, `forumName`, `sectionHeader`,
`navigationTitle`, `tabLabel`, `toolbarLabel`, `buttonLabel`,
`settingsLabel`, `emptyStateTitle`, `emptyStateMessage`,
`searchPrompt`, `sheetTitle`, `linkText`, `badgeText`, `footer`,
`caption`.

Fallbacks when an element/field is unspecified: `author`, `date`,
`count`, `communityDescription`, `emptyStateMessage`,
`searchPrompt`, `footer`, `caption`, `badgeText` → `meta`;
`communityName`, `forumName`, `navigationTitle`, `settingsLabel`,
`emptyStateTitle`, `sheetTitle` → `title`; `tabLabel`,
`toolbarLabel`, `buttonLabel`, `linkText` → `meta`.

`ThemeTextStyle` fields:

| Field | Values / clamp |
|---|---|
| `design` | `default` / `serif` / `rounded` / `monospaced` |
| `fontName` | Custom/system font name; wins over `design` and the theme `fontName` when available |
| `sizeOffset` | −6…12 pt from the element's base size (editor −4…+8) |
| `weight` | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `color` | `text` / `secondary` / `tertiary` / `accent` / `custom` |
| `colorHex` | hex or `"$palette"`, used when `color` is `custom` |
| `hidden` | bool; the widget is omitted entirely (separators collapse too) |
| `tracking` *(v6)* | −2…10 |
| `lineSpacing` *(v6)* | 0…20 |
| `italic` *(v6)* | bool |
| `underline` *(v6)* | bool |
| `strikethrough` *(v6)* | bool |
| `textCase` *(v6)* | `automatic` / `uppercase` / `lowercase` |
| `opacity` *(v6)* | 0…1 |
| `minimumScaleFactor` *(v6)* | 0.3…1 |
| `lineLimit` *(v6)* | integer 1…10 |

`textElementOrder` (existing) orders the row widgets: an array of
element keys; omitted elements are completed in default order,
unknown/duplicate keys dropped. `postMetaOrder` (above) still fixes
the post meta group specifically.


### Custom fonts

`fontName` (theme, text element, screen/component style, and the
`fontName` modifier) and `readerFontName` reference a font by
PostScript or family name — a system font (e.g. `AppleSDGothicNeo-Regular`,
`AppleSDGothicNeo-Regular`, `Georgia`, `Menlo`) or a font the user
imported in Settings → Theme → Custom fonts (TTF/OTF/TTC files,
registered on-device and kept in Application Support). Resolution:
element/component `fontName` > theme `fontName` > `fontDesign`.
A name that is not available on the device never rejects the theme:
it falls back to the font design and the import summary names the
missing fonts. Generators must only name real system fonts, must
pick fonts with Korean glyphs for Korean text, and must omit
`fontName` when unsure. **Generators never embed font files.**

Embedded fonts are a user file feature, not an AI feature: exporting
a theme/skin-pack/bundle **file** embeds imported fonts the theme
references as `fonts: [{name, familyName, displayName, fileName,
dataBase64}]` (≤ 4 fonts, ≤ 2 MB each, ≤ 4 MB total, TTF/OTF/TTC
magic checked). Import preview registers them for the preview;
saving installs them into the device font library and strips the
data from the stored theme. Deep links and AI prompts strip
`dataBase64` (32 KB cap), keeping only the name reference. Only
export fonts you have the right to share.

Reader mode applies `readerFontName` inside the web view: system
fonts resolve to their CSS family name, while imported or
theme-embedded font bytes are handed to the page through the
FontFace API because the WebContent process cannot see fonts
registered in the app process. One face at normal weight/style is embedded, so
bold/italic synthesize and a TTC renders its first face.

## Validation on import

Import runs `ThemeStore.sanitized(_:)` before preview. The contract
for generators — what survives, what is adjusted, what rejects:

- **Rejects the theme**: not a JSON object / wrong `kind`; empty or
  > 60-char `name`; invalid literal hex in `accentHex`,
  `backgroundHex`, or `textHex` (an undefined `"$palette"` reference
  there drops the field instead).
- **Dropped silently** (listed in the summary): unknown keys at
  every level; unknown screen/component/element/modifier names;
  unknown enum values (the field falls back); invalid hex or
  undefined palette reference outside the three core fields; empty
  styles; custom values whose `kind` is unknown or whose matching
  value field is missing; the global layer (never part of a theme);
  `isBuiltIn` (forced `false`).
- **Clamped** (listed in the summary): every number to its table
  range; `readerCSS` to 20,000 chars; `generatedBy` to 60 chars,
  `themeDescription` to 500, custom-value strings to 200.
- **Count caps**: palette ≤ 32, custom values ≤ 64 per scope,
  modifiers ≤ 24 per style/key. Excess entries are
  dropped (dictionary order is not guaranteed — stay under the cap
  rather than relying on which entries survive).
- Palette references resolve at import for validation and are kept
  as references in the stored theme, so editing the palette in the
  theme editor recolors everything that references it.

A theme that sanitizes to something usable always previews; only
the reject list above blocks preview. That is deliberate: the
preview is the validator for taste, sanitizing is the validator for
safety and shape.

## Preview and feedback loop

Preview is the real app wearing the theme (see How it works), so
every screen and component can be checked in place, including
dark/light appearance, sheets, and the post view's reader typography.
Ending the preview shows the summary: name, `generatedBy`,
description, palette swatches, which screens/components/text
elements are styled, custom CSS if present, and the
dropped/clamped list from validation.

Feedback text (**AI에게 피드백 복사**) contains: the contract
version (theme v6), the validation problems and dropped/clamped
items, `generatedBy`, and the full JSON as received. It contains no
user data — themes have none to leak. Paste it into the same AI
conversation; the corrected file re-enters the same preview gate.
In-app API/on-device providers can regenerate directly from the
feedback; web providers get it filled into the composer, never
auto-sent.

Common generator mistakes the feedback names explicitly: inventing
keys or modifier names, enum values outside the tables, palette
references without a palette entry, filling every field (which
overrides the user's global settings everywhere — omit instead),
low-contrast text/background pairs, and `hidden` on navigation
chrome.

## Import formats

- **File**: `테마명.commuse-theme.json` — share it to Commuse, open
  it, or Settings → Theme → import from file. Preferred channel.
- **Deep link**: `commuse://theme?data=…` — zlib-compressed JSON,
  base64url, `z.` prefix (legacy uncompressed base64url JSON still
  imports; wrapped zlib from external generators also decodes).
  Decoded payload cap 32 KB. Themes carry no code, so links are
  always allowed — unlike script site configs, which are file-only.
- **Clipboard / paste**: copy the JSON (or link) and accept the
  clipboard banner, or paste in Settings → Theme → import.
- **Packs and bundles**: v6 themes travel inside skin packs and
  bundles unchanged (`skins: […AppTheme…]`); see CUSTOMIZATION.md.
  A pack/bundle link keeps its own 128 KB cap.

Export is always v6 from a v6-capable build: long-press a theme →
export file or share link. The exported JSON includes palette,
custom values, screens/components, and modifiers as stored.

## Compatibility

- **Older themes into a v6 app**: v1 (colors/fonts) through v5
  (text order/hidden) import unchanged; every v6 field is optional
  and unspecified items stay at 기본 (global/default). Skin packs
  and bundle v1/v2 carrying older themes follow the same rule.
- **v6 themes into an older app**: unknown keys are ignored by the
  lenient decoder, so the core theme (colors, fonts, list/row,
  reader, original text widgets) still applies; palette references
  in core fields will not resolve there and those fields drop, and
  screens/components/modifiers/new text elements are ignored.
  Generators targeting older builds should put literal hex in
  `accentHex`/`backgroundHex`/`textHex` and treat v6 fields as
  progressive enhancement.
- The export `version` is informational for importers (the decoder
  is field-optional); it exists so tools and feedback can name the
  contract revision.

## Security

- **No code.** A theme is colors, enums, numbers, booleans, and
  short strings. Modifiers are a 36-name whitelist with scalar
  parameters — no expressions, no selectors, no URLs, no file or
  network access, no access to cookies, accounts, or site content.
- **Whitelist + caps.** Unknown names/keys drop; every number
  clamps; counts cap (palette, custom values, modifiers, string
  lengths, 32 KB link payload). A hostile theme can at worst look
  bad in preview — and preview requires the user's explicit import
  to save anything.
- **Reader CSS** is the one carried-over exception: `readerCSS`
  styles post-body web content only, is capped at 20,000 chars,
  and is shown verbatim in the import summary before confirming.
  Generators should omit it unless the brief asks for reader
  restyling.
- **No personal data.** Themes contain no account, site, or reading
  data; `generatedBy`/`themeDescription` are self-reported labels.
  Feedback text contains only the theme JSON and validation results.
- `hidden` cannot remove the way out: back/close and preview-exit
  affordances ignore theme hiding.

## Example

[examples/AI-테마-예제.commuse-theme.json](examples/AI-테마-예제.commuse-theme.json)
is a complete v6 theme ("AI 예제 — 청자", celadon + ink + vermilion)
exercising the palette and references, custom values, top-level
chrome, all 9 screens, all 22 components, whitelisted modifiers, and
all 22 text elements with the v6 text fields. It imports through the
same preview flow; use it as the shape reference, not as a checklist
— most good themes specify far less.
