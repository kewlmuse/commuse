# Commuse (커뮤즈) — Community App for iOS & macOS (SwiftUI)

One app for Korean online communities: Damoang, Clien, FM Korea, Ruliweb,
DC Inside, Ppomppu, Theqoo, Inven, Arca Live, and Today Humor — plus any
site you add yourself.

## How it works

Communities → Forums → Posts → Post (WebView)

1. **Communities**: tap a community and the app fetches its main page
   in-app and extracts its boards/forums from the links on that page.
   Forums are grouped the way the site groups them — Damoang shows its
   own menu groups (바로가기, 커뮤, 정보, 소모임, 안내, 기타), with a
   Favorites section pinned at the top; other sites show one "게시판"
   group. The extracted list is cached on-device and refreshed in the
   background, so it appears instantly.
2. **Forums**: tap a board and the app extracts that board's posts and
   shows them as a native list. Each row shows the title, the original
   poster's avatar (the site's avatar image when the row carries one,
   otherwise an initials circle in a color picked from the name), the
   author name, date, view count, like (공감) count, and comment count —
   each only when the site actually shows it. Promo ("홍보") rows are
   excluded, and pinned posts get a "공지" badge. Coming back from a
   post keeps the loaded list (rows, pagination, scroll position) as-is;
   pull to refresh for a manual reload. When signed in to the site,
   a write button (square.and.pencil) in the post-list toolbar opens
   the site's own write page for that board in a plain web view —
   the write link discovered in the board HTML when present, else a
   per-host pattern; aggregate boards (공감글/핫게/베스트) get none.
   Every other post-list toolbar action (view as web, compare with
   the original, list customization) lives behind the … menu.
3. **Post**: tap a post and it opens in the in-app WebView, with
   back / forward, an "Ask AI" button (sparkles: type a
   question or pick a suggested prompt (customizable — edit / add /
   delete / reorder in the sheet or Settings → AI, with reset to
   defaults), choose an AI provider — Muse
   or a subscription app via the share sheet / copy-and-open,
   ChatGPT / Gemini web with the composer filled — and send
   question + post title + URL + the post body text extracted
   from the loaded page, since the AI often cannot open the
   URL itself; a toggle in the sheet drops the body), and a … menu (Ask AI,
   compare with the original web, "Read text in images" — on-device
   Vision OCR (Korean + English) of the post's body images shown as
   selectable text next to each image, for capture-series posts —
   reload, share, "Open in Safari") in the bottom toolbar.
   Links inside a post
   are routed: another post on the same site pushes a new post view
   (back returns; the linked post joins visited/history), another
   site opens in a Safari view controller sheet (default browser on
   macOS), and a same-site non-post page (board list, author page)
   pushes a plain web view. Comment permalinks
   (`/{board}/{id}#c_{commentId}`, `/{board}/{id}/{commentId}`) open
   in the post view and scroll to the comment. Same-page anchors,
   comment pagination, and reaction buttons stay in place.
   Reader mode keeps ads; ad frames keep the site's reserved height so
   a late-loading ad fills its slot instead of pushing the post down,
   and a slot that stays empty collapses with a short animation.

There is no official API for most of these communities, so extraction is
best-effort HTML parsing (URLSession + regex, no external dependencies).
One exception: Damoang's web app calls its own public JSON API
(`damoang.net/api/boards/{board}/posts`), so pages 2+ of a Damoang board
load from that API — page 1 stays HTML, because the HTML list carries the
공지 notice rows, likes, and comment counts the API list does not provide.
Other boards paginate with `?page=` (Clien uses its `po` offset).
Sites change their layout, and some boards need a login — in that case
use "사이트 전체 보기 (웹)" on the forum screen or the globe button on
the post screen, log in on the site itself, and the login stays
signed in.

If a site's main page yields too few boards, the app falls back to a
small curated list of well-known boards for that site and says so on
screen — those are not presented as if they were extracted.
DC Inside's forum list comes from the gallery category index on
gall.dcinside.com (실시간 베스트 pinned first, then the site's own
categories); when that fetch is blocked, a curated grouped list of
popular galleries stands in instead.

## Features
- Editable community list: tap **편집** (Edit) to reorder and delete,
  swipe a row for Edit / Delete, or tap the pencil swipe action any time
  to change a community's name, URL, description, or icon
- Forums are grouped by the site's own menu, cached on-device, and
  editable too: star favorites (pinned to the top), rename, delete, or
  reorder within a group from the forum screen's 편집 button
- Sign in / out from the forum screen's person button: 로그인 opens the
  site's login page, 로그아웃 clears that site's cookies and web data
- Community rows show each site's real favicon (declared icon links,
  then /apple-touch-icon.png, /favicon.ico; cached on-device), falling
  back to the chosen SF Symbol when a site serves none; the same icon
  appears in 즐겨찾기 section headers and 기록 rows
- Search the list, swipe right to star a favorite (pinned to the top)
- Add your own site: tap + and enter a name and address
- Swipe left on a site you added to delete it; reset to the default list from the ••• menu

## Build it on your Mac
1. Open `CommunityApp.xcodeproj` in Xcode.
2. Select an iPhone Simulator or your iPhone as the run destination.
3. Press **Run (▶)**. For the Simulator, no Apple ID / signing is needed.

## macOS
The same project also builds a Mac app — same sources, same flow
(Communities → Forums → Posts → Post in the in-app WebView):

1. Open `CommunityApp.xcodeproj` in Xcode.
2. In the scheme/target picker at the top, choose the
   **CommunityAppMac** target (bundle ID
   `com.example.CommunityApp.mac`, macOS 14.0 or later).
3. Set the run destination to **My Mac** and press **Run (▶)**.
   No Apple ID / signing is needed for a local run.

Notes:
- The Mac app is a native macOS SwiftUI app (WKWebView via
  `NSViewRepresentable`); the iOS app is unchanged.
- The community list is stored in UserDefaults separately on each
  platform, so edits on the Mac and on iOS do not sync with each other.
- Logins are kept per platform too (each uses its own shared web data
  store), so you may need to log in again on the Mac the first time.

## Notes
- This app is not affiliated with any of the communities it opens.
- Some sites may ask you to log in to read or write posts — that is the site's own rule.
- Extraction is best-effort: if a board or post list comes up empty,
  the app shows an error with a Retry button and a link to view the
  site in the WebView instead.

Sites can also be configured by AI: in a community's edit sheet,
"AI로 분석" summarizes the site's link structure and asks Muse
(via the share sheet — a v1 reply comes back as a
`사이트명.commuse.json` file attachment or a tappable
`commuse://import` deep link; a v2 script config as a file only,
never a link), your own AI subscription app
(ChatGPT/Claude/Gemini via share sheet or copy-and-open —
subscriptions offer no third-party API, so sharing the reply
file back or one tap on the reply link is needed), Apple Intelligence on-device
(iOS/macOS 26+, v1 regex configs only), or Anthropic/OpenAI with your own API key
(Keychain-stored) to generate extraction metadata (board/post
link patterns, field patterns, pagination, reader-mode hide
selectors — or, for SPA/JSON-API sites, a v2 script config).
The AI never has to fetch the site — many AIs can't (no browsing, or
datacenter IPs the site blocks with 403s). Instead the app fetches the
homepage and one sample board itself, from the user's device, and sends
a structure summary: link path shapes, headings, class names,
embedded-data hints with sanitized sample objects (field names/types,
values placeholdered), and observed pagination/API URL shapes. The
generated config is previewed against live pages — board list and sample posts — before it is applied,
and can also be imported from a `.json` file or the clipboard.
A failed preview produces feedback text (counts, error, the failing
config, structure hints) to send back to the same AI for a corrected
config, still without the AI touching the site.
Configs export as `사이트명.commuse.json` files for sharing.
See [AI-SITE-CONFIG.md](AI-SITE-CONFIG.md) (English) /
[AI-SITE-CONFIG.ko.md](AI-SITE-CONFIG.ko.md) (한국어) for the full feature
documentation (providers, schema, limits, import/export formats).

List customization (half sheets, text widgets), themes, site/skin packs, presets, and bundles are documented in [CUSTOMIZATION.md](CUSTOMIZATION.md) (English) / [CUSTOMIZATION.ko.md](CUSTOMIZATION.ko.md) (한국어), for users and developers.

Themes can also be designed by AI (theme v6): Settings → Theme → "AI로 테마 만들기" sends a short brief plus the v6 contract to Muse, a subscription app (ChatGPT/Claude/Gemini), Apple Intelligence, or your own API key, and the returned `테마명.commuse-theme.json` file or `commuse://theme` link opens in the in-app theme preview before anything saves, with copyable feedback for the same AI when validation drops or clamps something. A v6 theme is data only — a named color palette other fields reference as `"$name"`, typed custom values, top-level chrome colors/styles, per-screen (community/forum/post list/post view/favorites/history/settings/search/sheets) and per-component (navigation/tab/tool/bottom bars, buttons, toggle, search field, sheet, card, badge, avatar, divider, empty state, progress, link, menu, list row, section header, text field, picker, slider) styles, declarative modifiers from a 36-name whitelist, custom fonts by name (system or imported TTF/OTF/TTC, embedded in theme file exports, name-only in links with fallback) (no code), and extended text styles (tracking, line spacing, italic, underline/strikethrough, text case, opacity, minimum scale, line limit, plus navigation/tab/toolbar/button/settings/empty-state/search/sheet/link/badge/footer/caption elements) — on top of the existing colors, fonts, density, display toggles, reader typography, and deep list/row fields. Older theme files (v1–v5) still import, and v6 themes degrade to their core fields in older builds. See [AI-THEME.md](AI-THEME.md) (English) / [AI-THEME.ko.md](AI-THEME.ko.md) (한국어) for the prompt, schema, validation caps, preview/feedback flow, and security model, and [examples/AI-테마-예제.commuse-theme.json](examples/AI-테마-예제.commuse-theme.json) for a complete worked example.

## Repository

Canonical repository: https://github.com/kewlmuse/commuse
Related: [commuse-config-skill](https://github.com/kewlmuse/commuse-config-skill)
— AI skill for generating site configs.
